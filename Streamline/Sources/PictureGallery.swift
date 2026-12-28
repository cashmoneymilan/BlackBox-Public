import SwiftUI
import CryptoKit

// No viewer or account details are included in the gallery feed.
struct PictureCatalogue: Decodable {
    struct Art: Decodable {
        let file: String?
        let url: URL?
        let frame: [CGFloat]
        let label: String
        var valid: Bool {
            frame.count == 4 && frame.allSatisfy { abs($0) <= 4 } &&
                frame[0] <= 0 && frame[1] <= 0 && frame[0]+frame[2] >= 0.999 && frame[1]+frame[3] >= 0.999
        }
    }
    struct Character: Decodable, Identifiable {
        let name: String
        var looks: [String]
        var id: String { looks.first ?? name }
    }
    struct Title: Decodable, Identifiable {
        let id: String
        let title: String
        let cover: String?
        let image: URL?
        var cast: [Character]
    }
    var art: [String:Art]
    var collections: [Title]
    var feed: URL?
    var access: String?
    var syncToken: String?

    static func allowed(_ url: URL?) -> Bool {
        url?.absoluteString.hasPrefix("https://static.tvmaze.com/uploads/images/") == true
    }

    mutating func extend(with update: Self) {
        guard update.art.count <= 512 else { return }
        for incoming in update.collections where Self.allowed(incoming.image) && incoming.cover == nil {
            let position = collections.firstIndex { $0.id == incoming.id }
            var title = position.map { collections[$0] } ?? incoming
            if position == nil { title.cast = [] }
            for actor in incoming.cast {
                let keys = actor.looks.filter { key in
                    guard art[key] == nil, let photo = update.art[key], photo.valid,
                          photo.file == nil, Self.allowed(photo.url) else { return false }
                    art[key] = photo
                    return true
                }
                guard !keys.isEmpty else { continue }
                if let existing = title.cast.firstIndex(where: { $0.name == actor.name }) {
                    title.cast[existing].looks += keys
                } else {
                    title.cast.append(Character(name: actor.name, looks: keys))
                }
            }
            if let position { collections[position] = title }
            else if !title.cast.isEmpty { collections.append(title) }
        }
    }

    func picks(current: String, watched: [String]) -> [Character] {
        let titles = collections.sorted { a,b in
            (watched.firstIndex(of:a.id) ?? watched.count) < (watched.firstIndex(of:b.id) ?? watched.count)
        }
        let selected = titles.flatMap(\.cast).first { $0.looks.contains(current) }
        var result = selected.map { [$0] } ?? []
        for title in titles where !title.cast.contains(where: { $0.looks.contains(current) }) {
            if let first = title.cast.first { result.append(first) }
        }
        return Array(result.prefix(7))
    }
}

struct PictureVersion: Codable, Equatable {
    let revision: Int
    let picture: String
}

// Serialise writes per viewer. An offline edit only applies to the version it was based on.
@MainActor final class PictureSync {
    private let defaults: UserDefaults
    private let session: URLSession
    private var inFlight = Set<String>()

    init(defaults: UserDefaults = .standard, session: URLSession = .shared) {
        self.defaults = defaults
        self.session = session
    }

    static func identifier(_ id: String, secret: String) -> String {
        SHA256.hash(data:Data(("picture/v1|" + secret + "|" + id).utf8))
            .map { String(format:"%02x",$0) }.joined()
    }

    func queue(local: String, choice: String) {
        defaults.set(choice,forKey:local)
        defaults.set(choice.isEmpty ? "initial" : choice,forKey:local+".edit")
    }

    func reconcile(local: String, viewer: String, catalogue: PictureCatalogue) async {
        guard let secret = catalogue.syncToken, !secret.isEmpty, !viewer.isEmpty,
              let feed = catalogue.feed, feed.scheme == "https", feed.lastPathComponent == "catalogue",
              inFlight.insert(local).inserted else { return }
        defer { inFlight.remove(local) }
        let endpoint = feed.deletingLastPathComponent().appendingPathComponent("pictures")
        let id = Self.identifier(viewer,secret:secret)
        let revisionKey = local + ".revision." + id
        while true {
            let sent = defaults.string(forKey:local+".edit")
            let revision = defaults.integer(forKey:revisionKey)
            var body: [String:Any] = ["viewer":id]
            if let sent { body["picture"] = sent; body["base"] = revision }
            var request = URLRequest(url:endpoint,timeoutInterval:8)
            request.httpMethod = "POST"
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.setValue("Bearer " + secret,forHTTPHeaderField:"Authorization")
            request.httpBody = try? JSONSerialization.data(withJSONObject:body)
            guard let (data,response) = try? await session.data(for:request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let result = try? JSONDecoder().decode(PictureVersion.self,from:data),
                  result.revision >= revision else { return }
            if sent != defaults.string(forKey:local+".edit") {
                // A newer selection was made while the previous request was running.
                defaults.set(result.revision,forKey:revisionKey)
                continue
            }
            guard result.revision > 0 else { return }
            let reset = ["initial","tone0","tone1","tone2"].contains(result.picture)
            guard reset || catalogue.art[result.picture] != nil else { return }
            let choice = reset ? "" : result.picture
            if defaults.string(forKey:local) != choice {
                defaults.set(choice,forKey:local)
                #if os(tvOS)
                print("BlackBox applied a new profile picture revision")
                #endif
            }
            defaults.set(result.revision,forKey:revisionKey)
            defaults.removeObject(forKey:local+".edit")
            return
        }
    }
}

@MainActor final class ProfilePictures: ObservableObject {
    static let shared = ProfilePictures()
    @Published private(set) var catalogue = PictureCatalogue(art: [:], collections: [])
    var available: Bool { !catalogue.collections.isEmpty }
    private let sync = PictureSync()
    private var accountViewers = [String:String]()
    var syncEnabled: Bool { catalogue.syncToken != nil && catalogue.feed?.scheme == "https" }

    func link(account: String, viewer: String) {
        guard !account.isEmpty, !viewer.isEmpty else { return }
        accountViewers[Self.key(account)] = viewer
        refresh(account)
    }

    func unlink(account: String) { accountViewers.removeValue(forKey:Self.key(account)) }

    func refresh(_ account: String) {
        guard syncEnabled else { return }
        let local = Self.key(account)
        #if os(tvOS)
        guard account != "Home", !account.isEmpty else { return }
        let viewer = account
        #else
        guard let viewer = accountViewers[local] else { return }
        #endif
        Task { await sync.reconcile(local:local,viewer:viewer,catalogue:catalogue) }
    }

    func choose(_ choice: String, for account: String) {
        let local = Self.key(account)
        if !syncEnabled || account.isEmpty {
            UserDefaults.standard.set(choice,forKey:local)
            return
        }
        sync.queue(local:local,choice:choice)
        refresh(account)
    }
    static func key(_ id: String) -> String {
        "blackbox.portrait." + SHA256.hash(data: Data(id.lowercased().utf8)).map { String(format:"%02x",$0) }.joined()
    }
    static func local(_ name: String?) -> URL? {
        guard let name, !name.contains("/") else { return nil }
        return Bundle.main.url(forResource: name, withExtension: nil, subdirectory: "portraits")
    }
    private init() {
        guard let file = Self.local("index.json"), let data = try? Data(contentsOf: file),
              let pack = try? JSONDecoder().decode(PictureCatalogue.self, from: data) else { return }
        catalogue = pack
        guard let feed = pack.feed, feed.scheme == "https", let reader = pack.access else { return }
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Self.key(feed.absoluteString) + ".json")
        if let cache, let saved = try? Data(contentsOf: cache),
           let prior = try? JSONDecoder().decode(PictureCatalogue.self,from:saved) {
            catalogue.extend(with: prior)
        }
        Task {
            var request = URLRequest(url:feed, timeoutInterval:8)
            request.setValue("Bearer " + reader, forHTTPHeaderField:"Authorization")
            guard let (bytes,response) = try? await URLSession.shared.data(for:request),
                  (response as? HTTPURLResponse)?.statusCode == 200, bytes.count < 1_000_000,
                  let update = try? JSONDecoder().decode(PictureCatalogue.self,from:bytes) else { return }
            catalogue.extend(with:update)
            if let cache { try? bytes.write(to:cache,options:.atomic) }
        }
    }
}

struct PortraitImage: View {
    let art: PictureCatalogue.Art
    let size: CGFloat
    var body: some View {
        let f = art.frame
        if art.valid {
            ZStack(alignment:.topLeading) {
                Color.clear.frame(width:size,height:size)
                AsyncImage(url: ProfilePictures.local(art.file) ?? art.url) { image in
                    image.resizable().frame(width:size*f[2],height:size*f[3])
                        .offset(x:size*f[0],y:size*f[1])
                } placeholder: { EmptyView() }
            }.frame(width:size,height:size,alignment:.topLeading).clipShape(Circle())
        }
    }
}

struct ProfilePortrait: View {
    @ObservedObject private var pictures = ProfilePictures.shared
    @AppStorage private var selected: String
    @Environment(\.scenePhase) private var phase
    private let viewer: String
    let size: CGFloat
    init(_ viewer: String, size: CGFloat) {
        self.viewer = viewer
        self.size = size
        _selected = AppStorage(wrappedValue:"",ProfilePictures.key(viewer))
    }
    var body: some View {
        Color.clear.frame(width:size,height:size)
            .overlay {
                if let art = pictures.catalogue.art[selected] {
                    PortraitImage(art:art,size:size)
                }
            }
            .accessibilityHidden(true).allowsHitTesting(false)
            .task(id:viewer) {
                guard pictures.syncEnabled else { return }
                while !Task.isCancelled {
                    if phase != .background { pictures.refresh(viewer) }
                    do { try await Task.sleep(for:.seconds(30)) } catch { return }
                }
            }
            .onChange(of:phase) { if phase == .active { pictures.refresh(viewer) } }
    }
}

struct PictureGallery: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var pictures = ProfilePictures.shared
    @AppStorage private var selected: String
    @State private var title: PictureCatalogue.Title?
    @State private var actor: PictureCatalogue.Character?
    private let viewer: String
    private let watched: [String]
    #if os(tvOS)
    @FocusState private var focus: String?
    private let size: CGFloat = 220
    private let gap: CGFloat = 32
    #else
    private let size: CGFloat = 96
    private let gap: CGFloat = 16
    #endif
    init(viewer: String, history: [WatchEntry]) {
        self.viewer = viewer
        _selected = AppStorage(wrappedValue:"",ProfilePictures.key(viewer))
        watched = history.filter { $0.seconds >= 60 }.sorted { $0.updated > $1.updated }.map { $0.item.id }
    }
    private func back() {
        if actor != nil { actor = nil }
        else if title != nil { title = nil }
        else { dismiss() }
    }
    private func row<Content:View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal,showsIndicators:false) {
            LazyHStack(alignment:.top,spacing:gap) { content() }
                .padding(.horizontal,gap).padding(.vertical,gap/2)
        }
    }
    private func face(_ key: String, name: String, action: @escaping () -> Void) -> some View {
        VStack(spacing:gap/2) {
            Button(action:action) {
                if let art = pictures.catalogue.art[key] {
                    PortraitImage(art:art,size:size)
                        .overlay(Circle().strokeBorder(.primary,lineWidth:selected == key ? 4 : 0))
                }
            }.buttonStyle(.plain).accessibilityLabel(name)
            #if os(tvOS)
            .focusEffectDisabled().clipShape(Circle())
            .focused($focus,equals:key)
            .overlay(Circle().strokeBorder(.white,lineWidth:focus == key ? 6 : 0).padding(-12))
            #endif
            Text(name).font(.callout.bold()).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
        }.frame(width:size)
    }
    private func characters(_ cast:[PictureCatalogue.Character]) -> some View {
        row {
            ForEach(cast) { person in
                face(person.looks.contains(selected) ? selected : person.id, name:person.name) { actor = person }
            }
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:gap/2) {
                HStack {
                    Text(actor?.name ?? title?.title ?? "Choose a picture").font(.title.bold())
                    Spacer()
                    #if !os(tvOS)
                    Button(actor == nil && title == nil ? "Cancel" : "Back",action:back)
                    #endif
                }.padding(gap)
                if let actor {
                    row {
                        ForEach(actor.looks,id:\.self) { key in
                            face(key,name:pictures.catalogue.art[key]?.label ?? actor.name) {
                                pictures.choose(key,for:viewer)
                                dismiss()
                            }
                        }
                    }
                } else if let title {
                    characters(title.cast)
                } else {
                    Text("For you").font(.headline).padding(.horizontal,gap)
                    characters(pictures.catalogue.picks(current:selected,watched:watched))
                    HStack {
                        Text("Browse by title").font(.headline)
                        Spacer()
                        #if os(tvOS)
                        Text(pictures.catalogue.collections.first { $0.id == focus }?.title ?? "").foregroundStyle(.secondary)
                        #endif
                    }.padding(.horizontal,gap)
                    row {
                        ForEach(pictures.catalogue.collections) { show in
                            Button { title = show } label: {
                                VStack {
                                    AsyncImage(url:ProfilePictures.local(show.cover) ?? show.image) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: { ProgressView() }
                                    .frame(width:size,height:size*1.4).clipShape(RoundedRectangle(cornerRadius:gap/2))
                                    #if !os(tvOS)
                                    Text(show.title).font(.caption).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.75)
                                    #endif
                                }.frame(width:size)
                            }.buttonStyle(.plain).accessibilityLabel(show.title)
                            #if os(tvOS)
                            .focusEffectDisabled().clipShape(RoundedRectangle(cornerRadius:gap/2))
                            .focused($focus,equals:show.id)
                            .overlay(RoundedRectangle(cornerRadius:gap/2).strokeBorder(.white,lineWidth:focus == show.id ? 6 : 0).padding(-12))
                            #endif
                        }
                    }
                    if !selected.isEmpty {
                        Button("Reset picture") { pictures.choose("",for:viewer); dismiss() }.padding(.horizontal,gap)
                    }
                }
            }
        }
        #if os(tvOS)
        .background(TV.background.ignoresSafeArea()).onExitCommand(perform:back)
        #elseif os(macOS)
        .frame(width:696,height:520).onExitCommand(perform:back)
        #endif
    }
}

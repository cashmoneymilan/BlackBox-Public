import SwiftUI

extension View {
    @ViewBuilder func tvActions() -> some View {
        if #available(tvOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }

    @ViewBuilder func tvNavigation() -> some View {
        if #available(tvOS 18, *) {
            tabViewStyle(.tabBarOnly)
        } else {
            tabViewStyle(.automatic)
        }
    }
}

extension MediaItem {
    var sceneURL: URL? {
        if type == "series", id.hasPrefix("tt"), !fromFeed {
            return TVFeed.source("https://episodes.metahub.space/\(id)/1/1/w1280.jpg")
        }
        return nil
    }
    var backdrop:URL? {
        if let url = background.flatMap(TVFeed.source) { return url }
        if id.hasPrefix("tt"), !fromFeed { return TVFeed.source("https://images.metahub.space/background/medium/\(id)/img") }
        return poster.flatMap(TVFeed.source)
    }
    var titleLogo:URL? {
        if let url = logo.flatMap(TVFeed.source) { return url }
        if id.hasPrefix("tt"), !fromFeed { return TVFeed.source("https://images.metahub.space/logo/medium/\(id)/img") }
        return nil
    }
    var facts:String {
        [releaseInfo,runtime,genres?.prefix(3).joined(separator:" · ")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator:"     ")
    }
}

struct Still: View {
    let request: ArtworkRequest
    var label = ""
    var fill = false
    @State private var loaded: ArtworkRequest?
    @State private var bitmap: UIImage?

    @ViewBuilder private var placeholder: some View {
        if !label.isEmpty {
            Text(label).font(.headline).lineLimit(2)
                .multilineTextAlignment(.center).padding(16)
        }
    }

    private func picture(_ image: Image) -> some View {
        image.resizable().aspectRatio(contentMode: fill ? .fill : .fit)
    }

    var body: some View {
        TV.surface.overlay {
            if loaded == request, let bitmap { picture(Image(uiImage:bitmap)) }
            else { placeholder }
        }
        .clipped().accessibilityHidden(true)
        .task(id:request) {
            guard loaded != request || bitmap == nil else { return }
            guard let url = await MediaArtworkCache.shared.resolve(request),
                  let data = await MediaArtworkCache.shared.data(for:url),
                  !Task.isCancelled, let image = UIImage(data:data) else { return }
            let thumb = await image.byPreparingThumbnail(ofSize:CGSize(width:1400,height:1400))
            guard !Task.isCancelled else { return }
            bitmap = thumb ?? image
            loaded = request
        }
    }
}

struct Feature<Actions: View>: View {
    let item: MediaItem
    var detail = false
    @ViewBuilder let actions: () -> Actions
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 0)
            AsyncImage(url: item.titleLogo) { phase in
                if let logo = phase.image {
                    logo.resizable().scaledToFit()
                        .frame(maxWidth: 478, maxHeight: 148, alignment: .bottomLeading)
                } else {
                    Text(item.name).font(.largeTitle.bold()).lineLimit(2).minimumScaleFactor(0.7)
                }
            }.frame(width: 810, height: 148, alignment: .bottomLeading)
                .accessibilityElement(children: .ignore).accessibilityLabel(item.name)
            Text(item.live ? "Live TV" : (item.facts.isEmpty ? item.type.capitalized : item.facts))
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
            if let text = item.description, !text.isEmpty {
                Text(text).font(.body).lineLimit(detail ? 3 : 2)
                    .frame(width: 856, alignment: .leading)
            }
            HStack(spacing: 24) { actions() }
                .tvActions().padding(.top, 16).focusSection()
        }
        .padding(.horizontal, 96).padding(.bottom, 54)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: detail ? 600 : 696)
        .background {
            GeometryReader { geo in
                // Keep the original top edge. The lower part fades into the first shelf.
                Still(request:ArtworkRequest([item.backdrop?.absoluteString, item.sceneURL?.absoluteString, item.poster],id:item.live ? nil : item.id), fill: !item.live)
                    .frame(width: geo.size.width, height: geo.size.width * 9 / 16)
                    .frame(height: geo.size.height, alignment: .top).clipped()
                    .overlay {
                        LinearGradient(colors: [TV.background.opacity(0.95), TV.background.opacity(opaque ? 0.9 : 0.55), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                    }
                    .overlay {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0.22),
                            .init(color: TV.background.opacity(0.55), location: 0.72),
                            .init(color: TV.background, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
            }
        }
    }
}

struct PosterTile: View {
    let item: MediaItem
    let wide: Bool
    let progress: WatchEntry?
    var body: some View {
        let poster = item.poster.flatMap(TVFeed.source)
        Still(request:ArtworkRequest(item:item,wide:wide),
              label: item.name, fill: !item.live && !item.fromFeed && (!wide || item.backdrop != poster))
            .frame(width: wide ? 404 : 220, height: wide ? 227 : 330)
            .overlay(alignment: .topLeading) {
                if item.live {
                    Text("LIVE").font(.caption2.bold()).padding(.horizontal, 14).padding(.vertical, 6)
                        .background(.black.opacity(0.78), in: Capsule()).padding(14)
                }
            }
            .overlay(alignment: .bottom) {
                if let progress, progress.duration > 0, progress.upNext == nil {
                    ProgressView(value: min(1, max(0, progress.seconds / progress.duration)))
                        .progressViewStyle(.linear).tint(.white).padding(16)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.78)],
                                                   startPoint: .top, endPoint: .bottom))
                }
            }
    }
}

import SwiftUI

extension TV {
    static let active = Color(red:48/255,green:52/255,blue:61/255)
    static let secondary = Color(red:184/255,green:187/255,blue:196/255)
    static func text(_ size:CGFloat)->Font { .custom("BBInterText",fixedSize:size) }
    static func strong(_ size:CGFloat)->Font { .custom("BBInterStrong",fixedSize:size) }
    static func display(_ size:CGFloat)->Font { .custom("BBInterDisplay",fixedSize:size) }
}

struct CapsuleStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused
    @Environment(\.isEnabled) private var enabled
    var active = false
    var bare = false
    var height:CGFloat = 64
    func makeBody(configuration:Configuration) -> some View {
        configuration.label
            .font(TV.strong(23)).lineLimit(1)
            .padding(.horizontal,bare ? 0 : 28)
            .frame(minWidth:height,minHeight:height)
            .foregroundStyle(focused ? TV.background : Color.white)
            .background(focused ? Color.white : (active ? TV.active : (bare ? .clear : TV.surface.opacity(0.90))),in:Capsule())
            .opacity(enabled ? 1 : 0.55)
            .scaleEffect(configuration.isPressed ? 0.97 : (focused ? 1.04 : 1))
            .animation(.easeOut(duration:0.15),value:focused)
    }
}

struct ShelfStyle: ButtonStyle {
    @Environment(\.isFocused) private var focused
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.foregroundStyle(.white)
            .environment(\.retroSelected,focused)
            .scaleEffect(configuration.isPressed ? 1 : (focused ? 1.06 : 1))
            .animation(.easeOut(duration:0.15),value:focused)
    }
}
private struct SelectedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var retroSelected:Bool {
        get { self[SelectedKey.self] }
        set { self[SelectedKey.self] = newValue }
    }
}
struct Cover<Content:View>: View {
    @Environment(\.retroSelected) private var focused
    @ViewBuilder let content:()->Content
    var body:some View {
        content().clipShape(RoundedRectangle(cornerRadius:16))
            .overlay { RoundedRectangle(cornerRadius:22).stroke(.white,lineWidth:4).padding(-7).opacity(focused ? 1 : 0) }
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
    let url:URL?
    var fallback:URL? = nil
    var label = ""
    var body:some View {
        GeometryReader { geo in
            ZStack {
                TV.surface
                if url == nil && fallback == nil && !label.isEmpty {
                    Text(label).font(TV.strong(24)).lineLimit(2).multilineTextAlignment(.center).padding(16)
                }
                AsyncImage(url:url ?? fallback) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else if phase.error != nil, let fallback, fallback != url {
                        AsyncImage(url:fallback) { result in result.image?.resizable().scaledToFit() }
                    } else if phase.error != nil {
                        Text(label).font(TV.strong(22)).padding(16).lineLimit(2)
                    }
                }.frame(width:geo.size.width,height:geo.size.height)
            }.frame(width:geo.size.width,height:geo.size.height).clipped()
        }
    }
}
struct Feature<Actions:View>: View {
    let item:MediaItem
    var detail = false
    @ViewBuilder let actions:()->Actions
    var body:some View {
        ZStack(alignment:.topLeading) {
            Still(url:item.sceneURL,fallback:item.backdrop)
                .frame(width:(detail ? 600 : 696)*16.0/9.0)
                .overlay {
                    LinearGradient(stops:[
                        .init(color:.black.opacity(0.6),location:0),
                        .init(color:.clear,location:0.22),
                        .init(color:.clear,location:0.72),
                        .init(color:TV.background,location:1)
                    ],startPoint:.top,endPoint:.bottom)
                }
                .overlay {
                    LinearGradient(stops:[
                        .init(color:TV.background,location:0),
                        .init(color:TV.background.opacity(0.55),location:0.19),
                        .init(color:.clear,location:0.58)
                    ],startPoint:.leading,endPoint:.trailing)
                }
                .frame(maxWidth:.infinity,alignment:.trailing)
            VStack(alignment:.leading,spacing:0) {
                AsyncImage(url:item.titleLogo) { phase in
                    if let logo = phase.image {
                        logo.resizable().scaledToFit().frame(maxWidth:420,maxHeight:148,alignment:.leading)
                    } else {
                        Text(item.name).font(TV.display(62)).lineLimit(2).minimumScaleFactor(0.7)
                    }
                }.frame(width:856,height:160,alignment:.leading)
                Text(item.facts.isEmpty ? item.type.capitalized : item.facts)
                    .font(TV.text(22)).foregroundStyle(TV.secondary).lineLimit(1).padding(.top,16)
                Text(item.description ?? "").font(TV.text(27)).lineLimit(detail ? 3 : 2)
                    .lineSpacing(4).frame(width:810,height:detail ? 110 : 78,alignment:.topLeading).padding(.top,10)
                HStack(spacing:18) { actions() }
                    .buttonStyle(CapsuleStyle(active:true)).padding(.top,24).focusSection()
                if detail,let cast = item.cast,!cast.isEmpty {
                    Text(cast.prefix(4).joined(separator:", ")).font(TV.text(21)).foregroundStyle(TV.secondary)
                        .padding(.top,18).lineLimit(1)
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(.leading,96).padding(.top,detail ? 100 : 206)
        }.frame(maxWidth:.infinity).frame(height:detail ? 600 : 696).clipped()
    }
}
struct PosterTile: View {
    let item:MediaItem
    let wide:Bool
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Cover {
                Still(url:wide ? item.backdrop : item.poster.flatMap(TVFeed.source),fallback:wide ? item.poster.flatMap(TVFeed.source) : item.backdrop,label:item.name)
                    .overlay(alignment:.topLeading) {
                        if item.live {
                            Text("LIVE").font(TV.display(17)).padding(.horizontal,14).padding(.vertical,6)
                                .background(.black.opacity(0.78),in:Capsule()).padding(14)
                        }
                    }.frame(width:wide ? 404 : 220,height:wide ? 227 : 330)
            }
            Text(item.name).font(TV.strong(22)).lineLimit(1)
        }.frame(width:wide ? 404 : 220,alignment:.leading)
    }
}

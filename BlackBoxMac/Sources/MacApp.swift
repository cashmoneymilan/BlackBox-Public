import SwiftUI
import AppKit

// BlackBox Retro (docs/design/brief.md, chosen Oct 12, 2026).
enum Theme {
    static let background=Color(red:0.063,green:0.067,blue:0.078)
    static let surface=Color(red:0.106,green:0.114,blue:0.133)
    static let surface2=Color(red:0.149,green:0.161,blue:0.192)
    static let sidebar=Color(red:0.043,green:0.047,blue:0.059)
    static let accent=Color(red:0.239,green:0.545,blue:1)
    static let accentSoft=Color(red:0.5,green:0.7,blue:1)
    static let ink=Color.white
}
struct MacPrimaryButton:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:14,weight:.semibold)).foregroundStyle(.white)
            .padding(.horizontal,18).frame(height:36)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.78 : 1),in:Capsule()).contentShape(Capsule())
    }
}
struct MacGlassButton:ButtonStyle {
    var icon=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:icon ? 15 : 14,weight:.semibold)).foregroundStyle(.white)
            .padding(.horizontal,icon ? 0 : 16).frame(width:icon ? 36 : nil,height:36)
            .background(.white.opacity(configuration.isPressed ? 0.22 : 0.13),in:Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.16),lineWidth:0.5)).contentShape(Capsule())
    }
}
@MainActor final class DesktopPlayback:ObservableObject {
    static let shared=DesktopPlayback()
    @Published var request:PlaybackRequest?
    @Published var miniPlayerActive=false
    func play(_ value:PlaybackRequest) {miniPlayerActive=false;request=value}
}
@MainActor final class DesktopNavigation:ObservableObject {
    static let shared=DesktopNavigation()
    @Published var settingsPresented=false
    // Menu-bar navigation: a fresh id makes repeated requests for the same page register.
    struct PageRequest:Equatable {let page:MacPage;let id=UUID()}
    @Published var pageRequest:PageRequest?
    @Published var sidebarToggles=0
    // Ignored while the full-window player is up, so a stray shortcut never stops playback.
    func go(_ page:MacPage) {guard DesktopPlayback.shared.request == nil || DesktopPlayback.shared.miniPlayerActive else {return};pageRequest=PageRequest(page:page)}
}
#if DEBUG
/// Debug screenshots: with `--mac-screen=<name>` the app draws that screen in its own window placed
/// behind every other app's windows, without activating, so it can be captured without taking over the screen.
final class ScreenshotDelegate:NSObject,NSApplicationDelegate {
    private var window:NSWindow?
    func applicationDidFinishLaunching(_ notification:Notification) {
        guard !MacScreenRoute.screen.isEmpty else {return}
        MainActor.assumeIsolated {
            let library=MediaLibrary(activate:HomeFeedStore.activate)
            let root=MacRoot().environmentObject(library).environmentObject(DownloadStore.shared).preferredColorScheme(.dark).tint(Theme.accent)
            let window=NSWindow(contentRect:NSRect(x:40,y:40,width:1440,height:900),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
            window.titlebarAppearsTransparent=true;window.titleVisibility = .hidden;window.isReleasedWhenClosed=false
            window.contentView=NSHostingView(rootView:root)
            let height=ProcessInfo.processInfo.arguments.first(where:{$0.hasPrefix("--mac-height=")}).flatMap {Double($0.dropFirst(13))} ?? 900
            window.setContentSize(NSSize(width:1440,height:height))
            if ProcessInfo.processInfo.arguments.contains("--local-grid-check") {window.orderFrontRegardless()}
            else {window.orderBack(nil)}
            self.window=window
        }
    }
}
#endif
@main struct BlackBoxMacApp:App {
    #if DEBUG
    @NSApplicationDelegateAdaptor(ScreenshotDelegate.self) private var screenshots
    #endif
    @StateObject private var library=MediaLibrary(activate:HomeFeedStore.activate)
    @StateObject private var downloads=DownloadStore.shared
    @StateObject private var playback=DesktopPlayback.shared
    @Environment(\.scenePhase) private var phase
    var body:some Scene {
        WindowGroup("BlackBox",id:"main") {
            Group {
                #if BLACKBOX_PLAYER_QA
                MacPlayerQARoot()
                #else
                // Debug screenshot runs draw MacRoot in their own window only (a second, unseen copy
                // doubled live streams, and some sources drop a second connection).
                if MacScreenRoute.screen.isEmpty {MacRoot()}
                #endif
            }.id(library.scope).environmentObject(library).environmentObject(downloads)
                .preferredColorScheme(.dark).tint(Theme.accent)
                .frame(minWidth:900,minHeight:620)
                .onChange(of:library.scope) { _,_ in
                    playback.request=nil
                    playback.miniPlayerActive=false
                    LiveEmbed.shared.close()
                }
                .onChange(of:phase) { _,value in
                    if value == .active && !library.accountEmail.isEmpty { Task { await library.refreshAccount() } }
                    else if value == .background { Task { await library.flushSync() } }
                }
        }.windowStyle(.hiddenTitleBar).defaultSize(width:1320,height:860).windowResizability(.automatic)
            .commands {
                CommandGroup(replacing:.newItem) {}
                CommandGroup(replacing:.appSettings) {Button("Settings…") {if !DesktopPlayback.shared.miniPlayerActive {DesktopPlayback.shared.request=nil};DesktopNavigation.shared.settingsPresented=true}.keyboardShortcut(",")}
                CommandGroup(after:.newItem) {Button("Open Video…") {openFile()}.keyboardShortcut("o")}
                CommandGroup(before:.sidebar) {Button("Toggle Sidebar") {DesktopNavigation.shared.sidebarToggles+=1}.keyboardShortcut("s",modifiers:[.command,.control])}
                CommandMenu("Go") {
                    ForEach(Array([MacPage.search,.home,.forYou,.live,.library,.downloads].enumerated()),id:\.element) {index,page in
                        Button(page.rawValue) {DesktopNavigation.shared.go(page)}.keyboardShortcut(KeyEquivalent(Character(String(index+1))),modifiers:.command)
                    }
                }
            }
    }

    private func openFile() {
        let panel=NSOpenPanel();panel.allowedContentTypes=[.movie,.video];panel.canChooseDirectories=false
        if panel.runModal() == .OK,let url=panel.url {
            let granted=url.startAccessingSecurityScopedResource();defer {if granted {url.stopAccessingSecurityScopedResource()}}
            do {let item=try downloads.importVideo(url);let media=MediaItem(id:"local:"+item.id.uuidString,name:item.title);library.remember(media,videoID:item.videoID,label:item.title);playback.play(PlaybackRequest(title:item.title,videoID:item.videoID,streams:[],localURL:downloads.localURL(item),item:media))} catch {let alert=NSAlert();alert.messageText=error.localizedDescription;alert.runModal()}
        }
    }
}

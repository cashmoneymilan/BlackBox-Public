import SwiftUI
import AppKit

// BlackBox's own controls (Oct 25, Milan: stock SwiftUI menus, pickers, segmented controls and
// disclosure groups looked dated). Modelled on Relay's components: plain hover rows in BlackBox's
// own floating menu, a sliding segmented pill, grouped settings rows. Colours stay BlackBox Retro.
enum BB {
    static let hover=Color.white.opacity(0.07)
    static let hairline=Color.white.opacity(0.08)
    static let faint=Color.white.opacity(0.45)
    static let menuFill=Color(red:0.118,green:0.125,blue:0.149)
    static let rowHeight:CGFloat=30
}

// MARK: Menu

/// One choice in a menu's chip row (Love / Like / Not for me).
struct BBChip:Identifiable {
    let id=UUID()
    var title:String
    var icon:String
    var on=false
    var tint:Color=Theme.accent
    var action:()->Void
}

struct BBMenuItem:Identifiable {
    let id=UUID()
    var title=""
    var icon:String?
    var detail:String?
    var checked=false
    var enabled=true
    var destructive=false
    var action:(()->Void)?
    var isDivider=false
    var isHeader=false
    /// A row of large chips instead of a text row.
    var chips:[BBChip]?
    /// A title card at the top: artwork, name and a grey line.
    var artwork:[String]?
    var isCard=false
    static func button(_ title:String,icon:String?=nil,detail:String?=nil,checked:Bool=false,enabled:Bool=true,destructive:Bool=false,_ action:@escaping ()->Void)->BBMenuItem {
        BBMenuItem(title:title,icon:icon,detail:detail,checked:checked,enabled:enabled,destructive:destructive,action:action)
    }
    static var divider:BBMenuItem {BBMenuItem(isDivider:true)}
    static func header(_ title:String)->BBMenuItem {BBMenuItem(title:title,isHeader:true)}
    static func chips(_ title:String,_ chips:[BBChip])->BBMenuItem {BBMenuItem(title:title,chips:chips)}
    static func card(_ title:String,detail:String?,artwork:[String])->BBMenuItem {BBMenuItem(title:title,detail:detail,artwork:artwork,isCard:true)}
    static func tidy(_ items:[BBMenuItem])->[BBMenuItem] {
        var out:[BBMenuItem]=[]
        for item in items {if item.isDivider,out.last?.isDivider ?? true {continue};out.append(item)}
        while out.last?.isDivider == true {out.removeLast()}
        return out
    }
}

/// Where a menu button sits on screen, so its menu can open right under it.
private struct BBAnchor:NSViewRepresentable {
    let box:BBAnchorBox
    func makeNSView(context:Context)->NSView {let view=NSView();box.view=view;return view}
    func updateNSView(_ view:NSView,context:Context) {box.view=view}
}
final class BBAnchorBox {weak var view:NSView?}

/// BlackBox's own floating menu (Oct 25, Milan: the popover "is still the same modal, just less
/// transparent"). A borderless panel drawn entirely by BlackBox: no arrow, no system frame or
/// blur; a solid rounded card that drops in under its button, closes on a click outside or Esc.
@MainActor final class BBMenuPresenter {
    static let shared=BBMenuPresenter()
    private final class Panel:NSPanel {override var canBecomeKey:Bool {true}}
    private var panel:Panel?
    private var monitors:[Any]=[]
    private var onClose:(()->Void)?
    private var anchorRect:NSRect = .zero
    static let shadowInset:CGFloat=28
    func show<Content:View>(_ content:Content,anchor:NSView,above:Bool=false,close:@escaping ()->Void) {
        dismiss()
        guard let window=anchor.window else {return}
        let rect=window.convertToScreen(anchor.convert(anchor.bounds,to:nil))
        anchorRect=rect
        let inset=Self.shadowInset
        let host=NSHostingView(rootView:BBMenuChrome(above:above) {content}.padding(inset).environment(\.colorScheme,.dark))
        host.layoutSubtreeIfNeeded()
        let size=host.fittingSize
        host.sizingOptions=[]
        let screen=(window.screen ?? NSScreen.main)?.visibleFrame ?? rect
        // Buttons on the left half open their menu from their leading edge, on the right half from the trailing edge.
        var x=rect.midX<window.frame.midX ? rect.minX-inset : rect.maxX-size.width+inset
        x=min(max(x,screen.minX+8-inset),screen.maxX-size.width+inset-8)
        var y=above ? rect.maxY+6-inset : rect.minY-6-size.height+inset
        if !above && y<screen.minY {y=rect.maxY+6-inset}
        let panel=Panel(contentRect:NSRect(x:x,y:y,width:size.width,height:size.height),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=false;panel.level = .popUpMenu
        panel.contentView=host;panel.isReleasedWhenClosed=false;panel.hidesOnDeactivate=true
        window.addChildWindow(panel,ordered:.above)
        panel.makeKeyAndOrderFront(nil)
        self.panel=panel;self.onClose=close
        monitors.append(NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) {[weak self] event in
            guard let self,let panel=self.panel else {return event}
            if event.window === panel {return event}
            // A click on the button that opened it just closes it (the button must not reopen it).
            let point=event.window.map {$0.convertPoint(toScreen:event.locationInWindow)} ?? NSEvent.mouseLocation
            let onAnchor=self.anchorRect.insetBy(dx:-2,dy:-2).contains(point)
            self.dismiss()
            return onAnchor ? nil : event
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching:.keyDown) {[weak self] event in
            if event.keyCode==53 {self?.dismiss();return nil}
            return event
        } as Any)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) {[weak self] _ in self?.dismiss()} as Any)
    }
    func dismiss() {
        for monitor in monitors {NSEvent.removeMonitor(monitor)}
        monitors=[]
        if let panel {panel.parent?.removeChildWindow(panel);panel.orderOut(nil)}
        panel=nil
        let close=onClose;onClose=nil;close?()
    }
}

/// The menu's card: solid surface, hairline edge, a lit top edge, a deep soft shadow, and a short
/// drop-in from the button.
struct BBMenuChrome<Content:View>:View {
    var above:Bool
    @ViewBuilder var content:Content
    @State private var shown=false
    var body:some View {
        let shape=RoundedRectangle(cornerRadius:14,style:.continuous)
        content
            .background(shape.fill(BB.menuFill))
            .overlay(shape.strokeBorder(LinearGradient(colors:[.white.opacity(0.16),.white.opacity(0.05)],startPoint:.top,endPoint:.bottom),lineWidth:0.75))
            .clipShape(shape)
            .shadow(color:.black.opacity(0.55),radius:22,y:12).shadow(color:.black.opacity(0.3),radius:3,y:1)
            .scaleEffect(shown ? 1 : 0.94,anchor:above ? .bottomTrailing : .topTrailing)
            .offset(y:shown ? 0 : (above ? 6 : -6)).opacity(shown ? 1 : 0)
            .onAppear {withAnimation(.spring(response:0.22,dampingFraction:0.82)) {shown=true}}
    }
}

/// A button that opens a BlackBox menu under it.
struct BBMenuButton<Label:View>:View {
    var help=""
    var width:CGFloat=240
    var edge:Edge = .bottom
    var items:()->[BBMenuItem]
    @ViewBuilder var label:(_ open:Bool)->Label
    @State private var open=false
    @State private var box=BBAnchorBox()
    var body:some View {
        Button {
            guard !open,let anchor=box.view else {return}
            open=true
            BBMenuPresenter.shared.show(BBMenuList(items:items(),width:width) {BBMenuPresenter.shared.dismiss()},anchor:anchor,above:edge == .top) {open=false}
        } label: {label(open)}
            .buttonStyle(.plain).help(help)
            .background(BBAnchor(box:box))
            .onDisappear {if open {BBMenuPresenter.shared.dismiss()}}
            #if DEBUG
            .task {
                // `--mac-screen=detail-menu` opens the show page's "…" menu for screenshots.
                guard MacScreenRoute.screen=="detail-menu",help.hasPrefix("More options") else {return}
                try? await Task.sleep(for:.seconds(9))
                guard let anchor=box.view else {return}
                open=true
                BBMenuPresenter.shared.show(BBMenuList(items:items(),width:width) {BBMenuPresenter.shared.dismiss()},anchor:anchor,above:edge == .top) {open=false}
            }
            #endif
    }
}

struct BBMenuList:View {
    var items:[BBMenuItem]
    var width:CGFloat=240
    var dismiss:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:2) {
            ForEach(BBMenuItem.tidy(items)) {item in
                if item.isDivider {Rectangle().fill(BB.hairline).frame(height:0.5).padding(.vertical,5).padding(.horizontal,-6)}
                else if item.isHeader {Text(item.title.uppercased()).font(.system(size:10,weight:.semibold)).tracking(0.6).foregroundStyle(BB.faint).padding(.horizontal,8).padding(.top,6).padding(.bottom,3)}
                else if item.isCard {BBMenuCard(item:item)}
                else if let chips=item.chips {BBChipRow(title:item.title,chips:chips,dismiss:dismiss)}
                else {BBMenuRow(item:item) {dismiss();if let action=item.action {DispatchQueue.main.async {action()}}}}
            }
        }.padding(6).frame(width:width)
    }
}

private struct BBMenuCard:View {
    var item:BBMenuItem
    var body:some View {
        HStack(spacing:12) {
            MacImage(urls:item.artwork ?? []).frame(width:40,height:60).clipShape(RoundedRectangle(cornerRadius:6,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:6,style:.continuous).strokeBorder(.white.opacity(0.08),lineWidth:0.5))
            VStack(alignment:.leading,spacing:3) {
                Text(item.title).font(.system(size:14,weight:.semibold)).lineLimit(2)
                if let detail=item.detail {Text(detail).font(.system(size:12)).foregroundStyle(BB.faint).lineLimit(1)}
            }
            Spacer(minLength:0)
        }.padding(8).padding(.bottom,2)
    }
}

private struct BBChipRow:View {
    var title:String
    var chips:[BBChip]
    var dismiss:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            if !title.isEmpty {Text(title.uppercased()).font(.system(size:10,weight:.semibold)).tracking(0.6).foregroundStyle(BB.faint).padding(.horizontal,8).padding(.top,4)}
            HStack(spacing:6) {ForEach(chips) {chip in BBChipButton(chip:chip) {dismiss();DispatchQueue.main.async {chip.action()}}}}.padding(.horizontal,2)
        }.padding(.bottom,4)
    }
}

private struct BBChipButton:View {
    var chip:BBChip
    var action:()->Void
    @State private var hover=false
    var body:some View {
        Button(action:action) {
            VStack(spacing:6) {
                Image(systemName:chip.icon).font(.system(size:16,weight:.medium)).symbolVariant(chip.on ? .fill : .none)
                Text(chip.title).font(.system(size:11,weight:.medium)).lineLimit(1)
            }.foregroundStyle(chip.on ? chip.tint : .white.opacity(hover ? 1 : 0.75))
            .frame(maxWidth:.infinity).frame(height:58)
            .background(chip.on ? chip.tint.opacity(0.16) : .white.opacity(hover ? 0.1 : 0.05),in:RoundedRectangle(cornerRadius:10,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(chip.on ? chip.tint.opacity(0.5) : .white.opacity(0.06),lineWidth:0.75))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover {hover=$0}.accessibilityLabel(chip.title).accessibilityAddTraits(chip.on ? .isSelected : [])
    }
}

private struct BBMenuRow:View {
    var item:BBMenuItem
    var action:()->Void
    @State private var hover=false
    var body:some View {
        Button(action:action) {
            HStack(spacing:10) {
                if let icon=item.icon {Image(systemName:icon).font(.system(size:13)).foregroundStyle(item.destructive ? AnyShapeStyle(.red) : AnyShapeStyle(hover ? .white : BB.faint)).frame(width:18)}
                Text(item.title).font(.system(size:13,weight:.medium)).lineLimit(1).foregroundStyle(item.destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.white))
                Spacer(minLength:8)
                if let detail=item.detail {Text(detail).font(.system(size:12)).foregroundStyle(BB.faint).lineLimit(1)}
                if item.checked {Image(systemName:"checkmark").font(.system(size:11,weight:.semibold)).foregroundStyle(Theme.accentSoft)}
            }
            .padding(.horizontal,8).frame(height:32)
            .background(hover && item.enabled ? (item.destructive ? Color.red.opacity(0.12) : .white.opacity(0.08)) : .clear,in:RoundedRectangle(cornerRadius:8,style:.continuous))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!item.enabled).opacity(item.enabled ? 1 : 0.45).onHover {hover=$0}
    }
}

/// The round "…" button every page uses for its menu.
struct BBMoreButton:View {
    var help="More"
    var size:CGFloat=36
    var width:CGFloat=240
    var items:()->[BBMenuItem]
    var body:some View {
        BBMenuButton(help:help,width:width,items:items) {open in
            Image(systemName:"ellipsis").font(.system(size:15,weight:.semibold)).foregroundStyle(.white)
                .frame(width:size,height:size)
                .background(.white.opacity(open ? 0.22 : 0.13),in:Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.16),lineWidth:0.5)).contentShape(Circle())
        }.accessibilityLabel(help)
    }
}

/// A value chip that opens a menu of choices ("50 GB ▾", "1× ▾", the ChatGPT model).
struct BBChoiceButton<Value:Hashable>:View {
    var options:[(Value,String)]
    @Binding var selection:Value
    var width:CGFloat=200
    var compact=false
    var body:some View {
        BBMenuButton(width:width,items:{options.map {option in .button(option.1,checked:option.0==selection) {selection=option.0}}}) {open in
            HStack(spacing:6) {
                Text(options.first(where:{$0.0==selection})?.1 ?? "").font(.system(size:13,weight:.medium)).lineLimit(1)
                Image(systemName:"chevron.down").font(.system(size:9,weight:.bold)).foregroundStyle(BB.faint)
            }.foregroundStyle(.white).padding(.horizontal,compact ? 8 : 11).frame(height:compact ? 26 : 30)
            .background(.white.opacity(open ? 0.14 : 0.07),in:RoundedRectangle(cornerRadius:8,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(BB.hairline,lineWidth:0.5))
            .contentShape(Rectangle())
        }
    }
}

// MARK: Segmented and tabs

/// A sliding pill, Relay's segmented control in BlackBox colours.
struct BBSegmented<Value:Hashable>:View {
    var options:[(Value,String)]
    @Binding var selection:Value
    var fill=false
    @Namespace private var ns
    var body:some View {
        HStack(spacing:2) {
            ForEach(options,id:\.0) {option in
                let on=selection==option.0
                Button {withAnimation(.spring(response:0.25,dampingFraction:0.85)) {selection=option.0}} label: {
                    Text(option.1).font(.system(size:13,weight:on ? .semibold : .regular))
                        .foregroundStyle(on ? .white : .white.opacity(0.55)).lineLimit(1).fixedSize()
                        .padding(.horizontal,14).frame(height:28).frame(maxWidth:fill ? .infinity : nil)
                        .background {if on {RoundedRectangle(cornerRadius:8,style:.continuous).fill(.white.opacity(0.14)).matchedGeometryEffect(id:"segment",in:ns)}}
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.padding(2)
        .background(.white.opacity(0.05),in:RoundedRectangle(cornerRadius:10,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(BB.hairline,lineWidth:0.5))
        .fixedSize(horizontal:!fill,vertical:true)
    }
}

/// Season tabs: every season visible as a row of text tabs instead of a dropdown.
struct BBSeasonTabs:View {
    let seasons:[Int]
    @Binding var selection:Int
    @Namespace private var ns
    var body:some View {
        ScrollViewReader {proxy in
            ScrollView(.horizontal) {
                HStack(spacing:4) {
                    ForEach(seasons,id:\.self) {value in
                        let on=selection==value
                        Button {withAnimation(.spring(response:0.25,dampingFraction:0.85)) {selection=value}} label: {
                            Text(value==0 ? "Specials" : "Season \(value)").font(.system(size:14,weight:on ? .semibold : .medium))
                                .foregroundStyle(on ? .white : .white.opacity(0.5))
                                .padding(.horizontal,14).frame(height:32)
                                .background {if on {Capsule().fill(.white.opacity(0.13)).overlay(Capsule().strokeBorder(.white.opacity(0.14),lineWidth:0.5)).matchedGeometryEffect(id:"season",in:ns)}}
                                .contentShape(Capsule())
                        }.buttonStyle(.plain).id(value).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }.scrollIndicators(.hidden)
            .onAppear {proxy.scrollTo(selection,anchor:.center)}
        }
    }
}

// MARK: Switch, settings rows

struct BBSwitchStyle:ToggleStyle {
    func makeBody(configuration:Configuration)->some View {
        Button {withAnimation(.spring(response:0.22,dampingFraction:0.8)) {configuration.isOn.toggle()}} label: {
            HStack(spacing:12) {
                configuration.label
                Spacer(minLength:0)
                Capsule().fill(configuration.isOn ? Theme.accent : .white.opacity(0.14))
                    .overlay(alignment:configuration.isOn ? .trailing : .leading) {Circle().fill(.white).padding(2).shadow(color:.black.opacity(0.25),radius:1.5,y:1)}
                    .frame(width:34,height:20)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

/// A rounded group of rows with hairlines between them and a small heading above.
struct BBGroup<Content:View>:View {
    var title:String?
    var footer:String?
    @ViewBuilder var content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            if let title {Text(title).font(.system(size:12,weight:.semibold)).foregroundStyle(BB.faint).padding(.leading,4)}
            VStack(spacing:0) {
                // Hairlines between rows need macOS 15's subview access; macOS 14 draws the rows plainly.
                if #available(macOS 15,*) {
                    Group(subviews:content) {rows in
                        ForEach(Array(rows.enumerated()),id:\.element.id) {index,row in
                            if index>0 {Rectangle().fill(BB.hairline).frame(height:0.5).padding(.leading,16)}
                            row
                        }
                    }
                } else {content}
            }
            .background(Theme.surface,in:RoundedRectangle(cornerRadius:14,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:14,style:.continuous).strokeBorder(.white.opacity(0.06),lineWidth:0.5))
            if let footer {Text(footer).font(.system(size:12)).foregroundStyle(BB.faint).padding(.horizontal,4).fixedSize(horizontal:false,vertical:true)}
        }
    }
}

/// One settings row: title (and an optional grey line) on the left, its control on the right.
struct BBRow<Trailing:View>:View {
    var title:String
    var detail:String?
    var icon:String?
    @ViewBuilder var trailing:Trailing
    var body:some View {
        HStack(spacing:12) {
            if let icon {Image(systemName:icon).font(.system(size:14)).foregroundStyle(BB.faint).frame(width:20)}
            VStack(alignment:.leading,spacing:2) {
                Text(title).font(.system(size:13,weight:.medium)).lineLimit(2)
                if let detail {Text(detail).font(.system(size:12)).foregroundStyle(BB.faint).fixedSize(horizontal:false,vertical:true)}
            }.frame(maxWidth:.infinity,alignment:.leading)
            trailing
        }.padding(.horizontal,16).padding(.vertical,11).frame(minHeight:46)
    }
}
extension BBRow where Trailing==EmptyView {
    init(title:String,detail:String?=nil,icon:String?=nil) {self.init(title:title,detail:detail,icon:icon) {EmptyView()}}
}

/// A whole-row button inside a group (Sign out, ChatGPT ›).
struct BBRowButton:View {
    var title:String
    var detail:String?
    var icon:String?
    var chevron=false
    var destructive=false
    var action:()->Void
    @State private var hover=false
    var body:some View {
        Button(action:action) {
            BBRow(title:title,detail:detail,icon:icon) {
                if chevron {Image(systemName:"chevron.right").font(.system(size:11,weight:.semibold)).foregroundStyle(.white.opacity(0.3))}
            }.foregroundStyle(destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.white))
            .background(hover ? BB.hover : .clear).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover {hover=$0}
    }
}

/// A small secondary action used inside rows and headers.
struct BBSoftButton:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:13,weight:.medium)).foregroundStyle(.white)
            .padding(.horizontal,12).frame(height:30)
            .background(.white.opacity(configuration.isPressed ? 0.16 : 0.08),in:RoundedRectangle(cornerRadius:8,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:8,style:.continuous).strokeBorder(BB.hairline,lineWidth:0.5))
            .contentShape(Rectangle())
    }
}

/// A selectable list row with a hover fill and a check (player subtitles, audio, streams).
struct BBChoiceRow:View {
    var title:String
    var detail:String?
    var selected:Bool
    var action:()->Void
    @State private var hover=false
    var body:some View {
        Button(action:action) {
            HStack(alignment:detail == nil ? .center : .top,spacing:10) {
                VStack(alignment:.leading,spacing:3) {
                    Text(title).font(.system(size:13,weight:selected ? .semibold : .regular)).lineLimit(2)
                    if let detail {Text(detail).font(.system(size:11)).foregroundStyle(BB.faint).lineLimit(2)}
                }
                Spacer(minLength:8)
                if selected {Image(systemName:"checkmark").font(.system(size:11,weight:.bold)).foregroundStyle(Theme.accentSoft)}
            }.foregroundStyle(.white).padding(.horizontal,10).padding(.vertical,detail == nil ? 0 : 8).frame(minHeight:32)
            .background(selected ? .white.opacity(0.08) : hover ? BB.hover : .clear,in:RoundedRectangle(cornerRadius:8,style:.continuous))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover {hover=$0}.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A disclosure row: a quiet title with a turning chevron, its content below when open.
struct BBDisclosure<Content:View>:View {
    var title:String
    @State var expanded=false
    @ViewBuilder var content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Button {withAnimation(.easeOut(duration:0.18)) {expanded.toggle()}} label: {
                HStack(spacing:6) {
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.bold)).rotationEffect(.degrees(expanded ? 90 : 0))
                    Text(title).font(.system(size:13,weight:.medium))
                }.foregroundStyle(.white.opacity(0.6)).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if expanded {content}
        }
    }
}

/// A thin storage or progress bar.
struct BBMeter:View {
    var fraction:Double
    var tint:Color=Theme.accent
    var height:CGFloat=6
    var body:some View {
        GeometryReader {g in
            Capsule().fill(.white.opacity(0.1)).overlay(alignment:.leading) {Capsule().fill(tint).frame(width:max(fraction>0 ? height : 0,g.size.width*min(1,max(0,fraction))))}
        }.frame(height:height)
    }
}

/// A quiet empty state in BlackBox's style (no stock ContentUnavailableView).
struct BBEmpty:View {
    var icon:String
    var title:String
    var text:String
    var body:some View {
        VStack(spacing:10) {
            Image(systemName:icon).font(.system(size:26,weight:.light)).foregroundStyle(.white.opacity(0.3))
                .frame(width:60,height:60).background(Theme.surface,in:Circle())
            Text(title).font(.system(size:15,weight:.semibold))
            Text(text).font(.system(size:13)).foregroundStyle(BB.faint).multilineTextAlignment(.center).frame(maxWidth:340)
        }.frame(maxWidth:.infinity).padding(.vertical,48)
    }
}

// MARK: Streams sheet

/// Streams & Download: one row per source with its quality, size and audio up front, instead of
/// the provider's raw multi-line description.
struct MacStreamSheet:View {
    let title:String
    let show:String
    let streams:[MediaStream]
    var play:(MediaStream)->Void
    var download:(MediaStream)->Void
    var close:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(alignment:.top) {
                VStack(alignment:.leading,spacing:3) {
                    Text("Streams").font(.system(size:12,weight:.semibold)).foregroundStyle(BB.faint)
                    Text(title).font(.system(size:20,weight:.bold)).lineLimit(1)
                    if show != title {Text(show).font(.system(size:13)).foregroundStyle(BB.faint)}
                }
                Spacer()
                Button(action:close) {Image(systemName:"xmark").font(.system(size:12,weight:.bold)).frame(width:28,height:28).background(.white.opacity(0.08),in:Circle())}
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Close")
            }.padding(20)
            Rectangle().fill(BB.hairline).frame(height:0.5)
            if streams.isEmpty {BBEmpty(icon:"play.slash",title:"No sources",text:"None of your sources has this one right now.")}
            else {
                ScrollView {
                    LazyVStack(spacing:6) {ForEach(Array(streams.enumerated()),id:\.offset) {index,stream in StreamRow(stream:stream,best:index==0,play:{play(stream)},download:{download(stream)})}}.padding(12)
                }
            }
        }.frame(width:680,height:560).background(Theme.background).environment(\.colorScheme,.dark)
    }
}
private struct StreamRow:View {
    let stream:MediaStream
    let best:Bool
    var play:()->Void
    var download:()->Void
    @State private var hover=false
    private var quality:String {
        switch PlaybackEfficiencyPolicy.resolution(stream) {case 2160?:return "4K";case let value?:return "\(value)p";default:return "SD"}
    }
    private var source:String {(stream.name ?? "Stream").components(separatedBy:.newlines).first ?? "Stream"}
    private var file:String {stream.behaviorHints?.filename ?? stream.detail.components(separatedBy:.newlines).first ?? stream.detail}
    private var facts:[String] {
        var values:[String]=[]
        if let bytes=PlaybackEfficiencyPolicy.bytes(stream) {values.append(ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.file))}
        let languages=AudioLanguagePolicy.languages(stream)
        if languages.count>1 {values.append("Dual audio")} else if let language=languages.first {values.append(language)}
        let text=stream.detail.lowercased()
        if text.contains("hdr") {values.append("HDR")}
        if text.contains("x265") || text.contains("hevc") {values.append("HEVC")}
        return values
    }
    var body:some View {
        HStack(spacing:14) {
            Text(quality).font(.system(size:12,weight:.bold)).foregroundStyle(quality=="4K" ? Theme.accentSoft : .white)
                .frame(width:52,height:30).background(quality=="4K" ? Theme.accent.opacity(0.18) : .white.opacity(0.08),in:RoundedRectangle(cornerRadius:7,style:.continuous))
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:6) {
                    Text(file).font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.middle)
                    if best {Text("Best match").font(.system(size:10,weight:.semibold)).foregroundStyle(Theme.accentSoft).padding(.horizontal,6).frame(height:18).background(Theme.accent.opacity(0.15),in:Capsule())}
                }
                Text(([source]+facts).joined(separator:" · ")).font(.system(size:12)).foregroundStyle(BB.faint).lineLimit(1)
            }
            Spacer(minLength:8)
            Button(action:download) {Image(systemName:"arrow.down").font(.system(size:13,weight:.semibold)).frame(width:32,height:30)}
                .buttonStyle(BBSoftButton()).disabled(stream.playableURL==nil).help("Download").accessibilityLabel("Download "+file)
            Button(action:play) {Label("Play",systemImage:"play.fill").font(.system(size:13,weight:.semibold)).foregroundStyle(.white).padding(.horizontal,14).frame(height:30).background(Theme.accent,in:RoundedRectangle(cornerRadius:8,style:.continuous))}
                .buttonStyle(.plain).disabled(stream.playableURL==nil).opacity(stream.playableURL==nil ? 0.4 : 1)
        }.padding(.horizontal,12).padding(.vertical,10)
        .background(hover ? BB.hover : .white.opacity(0.025),in:RoundedRectangle(cornerRadius:12,style:.continuous))
        .onHover {hover=$0}
    }
}

/// The switch on a row's right edge.
struct BBSwitch:View {
    @Binding var isOn:Bool
    var body:some View {Toggle(isOn:$isOn) {EmptyView()}.toggleStyle(BBSwitchStyle()).fixedSize()}
}

/// Debug builds only: `--mac-screen=<name>` opens one screen directly, so screenshots can be
/// taken in the background (home, search, search-results, category, detail, library, downloads,
/// settings, chatgpt, foryou, player-options).
enum MacScreenRoute {
    static var screen:String {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.first(where:{$0.hasPrefix("--mac-screen=")}).map {String($0.dropFirst(13))} ?? ""
        #else
        return ""
        #endif
    }
}

/// Moves the window's close / minimise / zoom buttons into the floating glass sidebar (Oct 25:
/// left at the window's top edge they straddled the panel's border). They stay there with the sidebar hidden and go back
/// to the window edge while the player is up.
struct MacTrafficLights:NSViewRepresentable {
    var inset:Bool
    func makeNSView(context:Context)->Probe {let view=Probe();view.inset=inset;return view}
    func updateNSView(_ view:Probe,context:Context) {view.inset=inset}
    final class Probe:NSView {
        var inset=false {didSet {if inset != oldValue {layoutButtons()}}}
        private var observers:[Any]=[]
        private var original:[NSWindow.ButtonType:NSPoint]=[:]
        private var originalBar:NSRect?
        static let bar:CGFloat=52
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach {NotificationCenter.default.removeObserver($0)};observers=[]
            guard let window else {return}
            for name in [NSWindow.didResizeNotification,NSWindow.didEndLiveResizeNotification,NSWindow.didExitFullScreenNotification,NSWindow.didBecomeKeyNotification,NSWindow.didResignKeyNotification] {
                observers.append(NotificationCenter.default.addObserver(forName:name,object:window,queue:.main) {[weak self] _ in MainActor.assumeIsolated {self?.layoutButtons()}})
            }
            DispatchQueue.main.async {[weak self] in self?.layoutButtons()}
        }
        private func layoutButtons() {
            guard let window,!window.styleMask.contains(.fullScreen),let close=window.standardWindowButton(.closeButton),let titlebar=close.superview,let container=titlebar.superview else {return}
            let kinds:[NSWindow.ButtonType]=[.closeButton,.miniaturizeButton,.zoomButton]
            if original.isEmpty {
                for kind in kinds {if let button=window.standardWindowButton(kind) {original[kind]=button.frame.origin}}
                originalBar=container.frame
            }
            if inset {
                let height=Self.bar
                container.frame=NSRect(x:container.frame.minX,y:window.frame.height-height,width:container.frame.width,height:height)
                titlebar.frame=NSRect(x:titlebar.frame.minX,y:0,width:titlebar.frame.width,height:height)
                for (index,kind) in kinds.enumerated() {
                    guard let button=window.standardWindowButton(kind) else {continue}
                    // Centred on the sidebar header row: 8 pt panel margin, then the panel's own padding.
                    button.setFrameOrigin(NSPoint(x:20+CGFloat(index)*20,y:height-28-button.frame.height/2))
                }
            } else if let originalBar {
                container.frame=NSRect(x:originalBar.minX,y:window.frame.height-originalBar.height,width:container.frame.width,height:originalBar.height)
                titlebar.frame=NSRect(x:titlebar.frame.minX,y:0,width:titlebar.frame.width,height:originalBar.height)
                for kind in kinds {if let button=window.standardWindowButton(kind),let point=original[kind] {button.setFrameOrigin(point)}}
            }
        }
        deinit {observers.forEach {NotificationCenter.default.removeObserver($0)}}
    }
}

// MARK: Sidebar icons

/// BlackBox's own sidebar icons (Oct 25, Milan: drawn in SwiftUI, not SF Symbols). One family on a
/// 20 pt grid: 1.6 pt round strokes, soft corners. Selected icons fill their body with the accent
/// and draw their marks on top, so the selected page reads at a glance.
struct BBIcon:View {
    enum Kind {case search,home,forYou,live,library,downloads,sidebar}
    let kind:Kind
    var selected=false
    var size:CGFloat=20
    var body:some View {
        Canvas {context,canvas in
            let s=canvas.width/20
            func p(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:x*s,y:y*s)}
            func r(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat)->CGRect {CGRect(x:x*s,y:y*s,width:w*s,height:h*s)}
            let line=StrokeStyle(lineWidth:1.6*s,lineCap:.round,lineJoin:.round)
            let ink:Color=selected ? Theme.accentSoft : .white.opacity(0.6)
            let body:Color=Theme.accent.opacity(0.32)
            var outline=Path(),marks=Path()
            switch kind {
            case .search:
                outline.addEllipse(in:r(3,3,10.5,10.5))
                marks.move(to:p(12.2,12.2));marks.addLine(to:p(16.8,16.8))
            case .home:
                outline.move(to:p(3.2,9.2));outline.addLine(to:p(10,3.6));outline.addLine(to:p(16.8,9.2))
                outline.addLine(to:p(16.8,15.4));outline.addQuadCurve(to:p(15.2,17),control:p(16.8,17))
                outline.addLine(to:p(4.8,17));outline.addQuadCurve(to:p(3.2,15.4),control:p(3.2,17));outline.closeSubpath()
                marks.move(to:p(8.2,17));marks.addLine(to:p(8.2,13.2));marks.addQuadCurve(to:p(11.8,13.2),control:p(10,11.2));marks.addLine(to:p(11.8,17))
            case .forYou:
                // A four-point spark with a small companion: picks, not a person.
                outline.move(to:p(9,2.8))
                outline.addQuadCurve(to:p(15.2,9),control:p(9.6,8.4))
                outline.addQuadCurve(to:p(9,15.2),control:p(9.6,9.6))
                outline.addQuadCurve(to:p(2.8,9),control:p(8.4,9.6))
                outline.addQuadCurve(to:p(9,2.8),control:p(8.4,8.4))
                marks.move(to:p(15.4,13.2));marks.addLine(to:p(15.4,17.4))
                marks.move(to:p(13.3,15.3));marks.addLine(to:p(17.5,15.3))
            case .live:
                // A screen with a broadcast dot and waves.
                outline.addRoundedRect(in:r(2.8,4.6,14.4,10.6),cornerSize:CGSize(width:2.6*s,height:2.6*s))
                marks.addEllipse(in:r(8.6,8.5,2.8,2.8))
                marks.move(to:p(6.6,7.3));marks.addQuadCurve(to:p(6.6,12.5),control:p(5.2,9.9))
                marks.move(to:p(13.4,7.3));marks.addQuadCurve(to:p(13.4,12.5),control:p(14.8,9.9))
                marks.move(to:p(7.6,17.4));marks.addLine(to:p(12.4,17.4))
            case .library:
                // A poster with two more stacked behind it.
                outline.addRoundedRect(in:r(3.4,6.4,9.6,11),cornerSize:CGSize(width:2*s,height:2*s))
                marks.move(to:p(6.4,4.2));marks.addLine(to:p(13.4,4.2));marks.addQuadCurve(to:p(15.2,6),control:p(15.2,4.2));marks.addLine(to:p(15.2,14.4))
                marks.move(to:p(9.4,2.2));marks.addLine(to:p(15.6,2.2));marks.addQuadCurve(to:p(17.4,4),control:p(17.4,2.2));marks.addLine(to:p(17.4,11.6))
            case .downloads:
                // A tray with an arrow dropping into it.
                outline.move(to:p(3,12));outline.addLine(to:p(3,15.2));outline.addQuadCurve(to:p(4.8,17),control:p(3,17))
                outline.addLine(to:p(15.2,17));outline.addQuadCurve(to:p(17,15.2),control:p(17,17));outline.addLine(to:p(17,12))
                marks.move(to:p(10,3));marks.addLine(to:p(10,12.4))
                marks.move(to:p(6.4,9));marks.addLine(to:p(10,12.6));marks.addLine(to:p(13.6,9))
            case .sidebar:
                outline.addRoundedRect(in:r(2.6,3.6,14.8,12.8),cornerSize:CGSize(width:3*s,height:3*s))
                marks.move(to:p(8,3.8));marks.addLine(to:p(8,16.2))
                marks.move(to:p(4.6,7));marks.addLine(to:p(5.8,7));marks.move(to:p(4.6,9.4));marks.addLine(to:p(5.8,9.4))
            }
            if selected && kind != .downloads {context.fill(outline,with:.color(body))}
            context.stroke(outline,with:.color(ink),style:line)
            context.stroke(marks,with:.color(ink),style:line)
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}
extension MacPage {
    var drawnIcon:BBIcon.Kind {switch self {case .home:return .home;case .forYou:return .forYou;case .live:return .live;case .library:return .library;case .downloads:return .downloads;case .search:return .search}}
}

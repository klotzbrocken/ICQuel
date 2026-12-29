import SwiftUI
import AppKit

// MARK: Classic window chrome (borderless NSWindow, custom title bar and frame)
final class ChromeWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    weak var luna: WinInfo?

    // Borderless windows don't provide an AppKit zoom button. Preserve the
    // actual previous rectangle, including a manual resize or monitor change.
    func toggleMaximize() {
        guard let info = luna, info.resizable, let screen = screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        if var previous = info.restoreFrame {
            info.restoreFrame = nil
            previous.origin.x = max(visible.minX, min(previous.minX, visible.maxX - previous.width))
            previous.origin.y = min(visible.maxY - previous.height, max(previous.minY, visible.minY))
            setFrame(previous, display: true)
        } else {
            info.restoreFrame = frame
            setFrame(visible, display: true)
        }
    }
}
final class WinInfo: ObservableObject {
    @Published var title: String; @Published var key = true; let icon: String; let small: Bool
    @Published var client: CGSize
    @Published var restoreFrame: NSRect?
    @Published var scale: CGFloat
    let titleHeight: CGFloat
    let resizable: Bool
    init(title: String, icon: String, small: Bool, resizable: Bool, client: CGSize) {
        self.title = title; self.icon = icon; self.small = small; self.client = client; self.resizable = resizable
        titleHeight = Theme.isXP ? Luna.caption : (small ? 15 : 18)
        scale = UI.fit(client.width, client.height, titleHeight)
    }
}
private final class DragNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.makeKeyAndOrderFront(nil); window?.performDrag(with: event) }
}
private struct DragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragNSView() }
    func updateNSView(_ v: NSView, context: Context) {}
}
private struct TBtnStyle: ButtonStyle {
    var w: CGFloat = 16, h: CGFloat = 14
    func makeBody(configuration c: Configuration) -> some View {
        c.label.frame(width: w, height: h).background(ButtonBG(pressed: c.isPressed))
            .offset(x: c.isPressed ? 1 : 0, y: c.isPressed ? 1 : 0)
    }
}
private struct TitleBar: View {
    @ObservedObject var info: WinInfo; let close: () -> Void; let mini: () -> Void
    var body: some View {
        let sm = info.small, bw: CGFloat = sm ? 13 : 16, bh: CGFloat = sm ? 11 : 14, k: CGFloat = sm ? 0.8 : 1
        HStack(spacing: 2) {
            if !info.icon.isEmpty { Pix(name: info.icon, w: 16) }
            Text(info.title).font(rf(11, bold: !sm)).foregroundColor(info.key ? .white : Color(white: 0.75)).lineLimit(1).padding(.leading, sm ? 2 : 0)
            Spacer(minLength: 0)
            Button(action: mini) { Canvas { c, _ in c.fill(Path(CGRect(x: 4 * k, y: 9 * k, width: 6 * k, height: 2)), with: .color(.black)) } }.buttonStyle(TBtnStyle(w: bw, h: bh))
            Color.clear.frame(width: 2, height: 1)
            Button(action: close) {
                Canvas { c, _ in
                    var p = Path(); p.move(to: .init(x: 4 * k, y: 3 * k)); p.addLine(to: .init(x: 11 * k, y: 10 * k)); p.move(to: .init(x: 11 * k, y: 3 * k)); p.addLine(to: .init(x: 4 * k, y: 10 * k))
                    c.stroke(p, with: .color(.black), lineWidth: sm ? 1.4 : 1.8)
                }
            }.buttonStyle(TBtnStyle(w: bw, h: bh))
        }.padding(.horizontal, 2).frame(height: sm ? 15 : 18)
            .background(info.key ? Color(red: 0, green: 0, blue: 128 / 255) : Color(white: 0.5))
    }
}
struct ChromeView<C: View>: View {
    @ObservedObject var info: WinInfo; let close: () -> Void; let mini: () -> Void; var zoom: () -> Void = {}
    @ViewBuilder var content: C
    var body: some View {
        let th = info.titleHeight, skin = Theme.skin
        let inset: CGFloat = skin == .aqua || skin == .xp ? 0 : 4
        let frame = VStack(spacing: 0) {
            Group {
                switch skin {
                case .xp: LunaTitleBar(info: info, close: close, mini: mini, zoom: zoom)
                case .win98: TitleBar(info: info, close: close, mini: mini)
                case .platinum: PlatinumTitleBar(info: info, close: close, mini: mini)
                case .aqua: AquaTitleBar(info: info, close: close, mini: mini, zoom: zoom)
                }
            }.padding(.top, inset).padding(.horizontal, inset)
            content.frame(width: info.client.width, height: info.client.height + (skin == .aqua ? 4 : 0), alignment: .topLeading)
                .background(Color.gray98).padding(.horizontal, 4).padding(.bottom, skin == .aqua ? 0 : 4)
        }.frame(width: info.client.width + 8, height: info.client.height + 8 + th, alignment: .topLeading)
        if skin == .xp {
            frame.background(LunaBorder(active: info.key)).clipShape(LunaTop(radius: info.restoreFrame == nil ? 8 : 0))
        } else {
            let classic = frame.background(Color.gray98).overlay(Bevel(raised: true, win: true))
            if skin == .aqua { classic.clipShape(RoundedRectangle(cornerRadius: 6)) } else { classic }
        }
    }
}

/// Hosting view that turns a click on the title bar (but not on its buttons) into a window drag.
final class ChromeHost<V: View>: NSHostingView<V> {
    weak var info: WinInfo?
    var dragBottom: CGFloat = 0, dragExcludeRight: CGFloat = 0, dragExcludeLeft: CGFloat = 0
    required init(rootView: V) { super.init(rootView: rootView) }
    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var dragFrom: NSPoint?, winFrom: NSPoint = .zero
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let fromTop = isFlipped ? p.y : bounds.height - p.y
        let k = info?.scale ?? 1
        if fromTop <= dragBottom * k && p.x < bounds.width - dragExcludeRight * k && p.x > dragExcludeLeft * k {
            window?.makeKeyAndOrderFront(nil)
            if let win = window as? ChromeWindow, let luna = win.luna {
                if event.clickCount == 2 { win.toggleMaximize(); return }
                if luna.restoreFrame != nil { return }
            }
            dragFrom = NSEvent.mouseLocation; winFrom = window?.frame.origin ?? .zero
        } else { dragFrom = nil; super.mouseDown(with: event) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let d = dragFrom, let w = window else { super.mouseDragged(with: event); return }
        let now = NSEvent.mouseLocation
        w.setFrameOrigin(NSPoint(x: winFrom.x + now.x - d.x, y: winFrom.y + now.y - d.y))
    }
    override func mouseUp(with event: NSEvent) { if dragFrom != nil { dragFrom = nil } else { super.mouseUp(with: event) } }
}
struct WinRoot<C: View>: View {
    @ObservedObject var info: WinInfo; let close: () -> Void; let mini: () -> Void; var zoom: () -> Void = {}
    @ViewBuilder var content: C
    var body: some View {
        let th = info.titleHeight, k = info.scale
        ChromeView(info: info, close: close, mini: mini, zoom: zoom) { content }
            .scaleEffect(k, anchor: .topLeading)
            .frame(width: (info.client.width + 8) * k, height: (info.client.height + 8 + th) * k, alignment: .topLeading)
    }
}

final class WinMgr: NSObject, NSWindowDelegate {
    static let shared = WinMgr()
    private var wins: [String: NSWindow] = [:]
    private var infos: [String: WinInfo] = [:]
    func open<V: View>(_ id: String, _ title: String, _ w: CGFloat, _ h: CGFloat, at: NSPoint? = nil, icon: String = "online", small: Bool = false, resizable: Bool = false, activate: Bool = true, _ content: () -> V) {
        if let win = wins[id] { if activate { win.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }; return }
        if Theme.isModern {
            var mask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]; if resizable { mask.insert(.resizable) }
            let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: mask, backing: .buffered, defer: false)
            win.contentView = NSHostingView(rootView: content())
            win.title = brand(title); win.identifier = NSUserInterfaceItemIdentifier(id); win.isReleasedWhenClosed = false; win.delegate = self
            if let p = at { win.setFrameTopLeftPoint(p) } else { win.center(); win.setFrameOrigin(NSPoint(x: win.frame.minX + .random(in: -30...30), y: win.frame.minY + .random(in: -30...30))) }
            wins[id] = win
            if activate { win.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) } else { win.orderFront(nil) }
            return
        }
        let title = brand(title)
        let info = WinInfo(title: title, icon: icon, small: small, resizable: resizable, client: CGSize(width: w, height: h))
        let th = info.titleHeight, k = info.scale
        if Theme.isXP { info.key = false }
        let win = ChromeWindow(contentRect: NSRect(x: 0, y: 0, width: ceil((w + 8) * k), height: ceil((h + 8 + th) * k)), styleMask: resizable ? [.borderless, .closable, .miniaturizable, .resizable] : [.borderless, .closable, .miniaturizable], backing: .buffered, defer: false)
        if resizable { win.contentMinSize = NSSize(width: ceil((w + 8) * k), height: ceil((h + 8 + th) * k)) }
        let host = ChromeHost(rootView: WinRoot(info: info, close: { [weak win] in win?.close() }, mini: { [weak win] in win?.miniaturize(nil) }, zoom: { [weak win] in
            if win?.luna != nil { win?.toggleMaximize() } else { win?.zoom(nil) }
        }) { content().win98() })
        host.info = info; host.sizingOptions = []; host.dragBottom = 4 + th + 1
        switch Theme.skin {
        case .xp: win.luna = info; host.dragExcludeRight = Luna.controlsWidth; host.dragBottom = 4 + th
        case .win98: host.dragExcludeRight = small ? 40 : 46
        case .platinum: host.dragExcludeLeft = 22; host.dragExcludeRight = 22
        case .aqua: host.dragExcludeLeft = 60
        }
        win.contentView = host
        win.title = title; win.identifier = NSUserInterfaceItemIdentifier(id)
        win.appearance = NSAppearance(named: .aqua); win.hasShadow = true
        if Theme.skin == .aqua || Theme.isXP { win.backgroundColor = .clear; win.isOpaque = false } else { win.backgroundColor = NSColor(Color.gray98); win.isOpaque = true }
        win.isReleasedWhenClosed = false; win.delegate = self
        if let p = at { win.setFrameTopLeftPoint(p) } else {
            win.center(); win.setFrameOrigin(NSPoint(x: win.frame.minX + .random(in: -30...30), y: win.frame.minY + .random(in: -30...30)))
        }
        if Theme.isXP { keepVisible(win) }
        wins[id] = win; infos[id] = info
        if activate { win.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) } else { win.orderBack(nil) }
    }
    private func keepVisible(_ win: NSWindow) {
        guard let visible = (win.screen ?? NSScreen.main)?.visibleFrame else { return }
        let frame = win.frame
        let x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
        let y = min(visible.maxY - frame.height, max(frame.minY, visible.minY))
        if x != frame.minX || y != frame.minY { win.setFrameOrigin(NSPoint(x: x, y: y)) }
    }
    /// Change the client size of an open window (keeps its top-left corner).
    func resize(_ id: String, _ w: CGFloat, _ h: CGFloat) {
        guard let win = wins[id] else { return }
        if Theme.isModern { win.setContentSize(NSSize(width: w, height: h)); return }
        guard let info = infos[id] else { return }
        let th = info.titleHeight, top = win.frame.maxY, left = win.frame.minX
        if Theme.isXP { info.scale = UI.fit(w, h, th); info.restoreFrame = nil }
        let k = info.scale
        info.client = CGSize(width: w, height: h)
        let nw = ceil((w + 8) * k), nh = ceil((h + 8 + th) * k)
        if win.styleMask.contains(.resizable) { win.contentMinSize = NSSize(width: nw, height: nh) }
        win.setFrame(NSRect(x: left, y: top - nh, width: nw, height: nh), display: true)
        if Theme.isXP { keepVisible(win) }
        win.contentView?.needsLayout = true
    }
    #if DEBUG
    /// Debug aid (ICQ_SNAPSHOT=<dir>): writes every open window's contents to PNG, without touching the screen.
    func snapshot(to dir: String, prefix: String = "") {
        for (id, w) in wins {
            // composited image of this one window (own window id only), so native AppKit controls are included
            if w.windowNumber > 0, let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(w.windowNumber), [.boundsIgnoreFraming, .bestResolution]) {
                try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(prefix)\(id).png")); continue
            }
            guard let v = w.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(prefix)\(id).png"))
        }
    }
    #endif
    func has(_ id: String) -> Bool { wins[id] != nil }
    func frame(_ id: String) -> NSRect? { wins[id]?.frame }
    func close(_ id: String) { wins[id]?.close() }
    private(set) var closingAll = false
    func closeAll() {
        closingAll = true
        defer { closingAll = false }
        let current = Array(wins.values)
        // Closing the key window first can briefly promote a background chat.
        let key = current.first(where: { $0.isKeyWindow })
        current.filter { $0 !== key }.forEach { $0.close() }
        key?.close()
    }
    func setTitle(_ id: String, _ t: String) { infos[id]?.title = brand(t); wins[id]?.title = brand(t) }
    func setLevel(_ id: String, _ level: NSWindow.Level) { wins[id]?.level = level }
    func minimize(_ id: String) { wins[id]?.miniaturize(nil) }
    func front(_ id: String) { wins[id]?.makeKeyAndOrderFront(nil) }
    func windowWillClose(_ n: Notification) {
        if Theme.isXP { RMenu.dismiss() }
        if let w = n.object as? NSWindow, let id = w.identifier?.rawValue { wins[id] = nil; infos[id] = nil; if id == "main" { if !closingAll { ICQ.toMenuOnly() }; ICQ.refreshTray() } }
    }
    func windowDidResize(_ n: Notification) {
        guard !Theme.isModern, let w = n.object as? NSWindow, let id = w.identifier?.rawValue, let info = infos[id], w.styleMask.contains(.resizable) else { return }
        if w.inLiveResize, info.restoreFrame != nil { info.restoreFrame = nil }
        let k = info.scale, th = info.titleHeight
        let cw = w.frame.width / k - 8, ch = w.frame.height / k - 8 - th   // exact values: no rounding, so no feedback into the window size
        if abs(cw - info.client.width) > 0.01 || abs(ch - info.client.height) > 0.01 { info.client = CGSize(width: cw, height: ch) }
    }
    func windowDidBecomeKey(_ n: Notification) { if let id = (n.object as? NSWindow)?.identifier?.rawValue { infos[id]?.key = true } }
    func windowDidResignKey(_ n: Notification) { if let id = (n.object as? NSWindow)?.identifier?.rawValue { infos[id]?.key = false } }
}

// MARK: Popup menus
struct RMItem {
    var title = ""; var icon: String?; var checked = false; var enabled = true; var sep = false; var header = false; var bold = false
    var children: [RMItem]?; var fn: (() -> Void)?
    var rowHeight: CGFloat { sep ? 6 : (header ? 16 : 18) }
}
final class MenuCursor: ObservableObject {
    @Published var index: Int?
    var items: [RMItem] = []
    func move(_ step: Int) {
        let choices = items.indices.filter { !items[$0].sep && !items[$0].header && items[$0].enabled }
        guard !choices.isEmpty else { return }
        let pos = index.flatMap { choices.firstIndex(of: $0) } ?? (step > 0 ? -1 : 0)
        index = choices[(pos + step + choices.count) % choices.count]
    }
}
final class MenuWindow: NSWindow {
    var level_ = 0
    let cursor = MenuCursor()
    override var canBecomeKey: Bool { false }
}
enum RMenu {
    static var wins: [MenuWindow] = []
    static var monitors: [Any] = []
    static var bar: (button: NSRect, step: (Int) -> Void, end: () -> Void)?
    static var font: NSFont {
        if Theme.isXP { return Luna.font() }
        switch Theme.skin { case .platinum: return NSFont(name: "Geneva", size: 11) ?? .systemFont(ofSize: 11); case .aqua: return NSFont(name: "LucidaGrande", size: 11) ?? .systemFont(ofSize: 11); default: return NSFont(name: "Helvetica", size: 11) ?? .systemFont(ofSize: 11) }
    }
    static func width(_ items: [RMItem]) -> CGFloat {
        let t = items.filter { !$0.sep }.map {
            (brand($0.title) as NSString).size(withAttributes: [.font: Theme.isXP && $0.bold ? Luna.font(bold: true) : font]).width
        }.max() ?? 40
        return ceil(t) + 26 + 20 + 6 + (items.contains { $0.header } ? 10 : 0)
    }
    static func height(_ items: [RMItem]) -> CGFloat { items.reduce(6) { $0 + $1.rowHeight } }

    static func show(_ items: [RMItem], at p: NSPoint, level: Int = 0) {
        if level == 0 { dismiss() } else { closeFrom(level) }
        let parent = wins.last
        let screen = parent?.screen ?? NSScreen.screens.first(where: { $0.frame.contains(p) }) ?? NSScreen.main
        let menuWidth = width(items), w = ceil(menuWidth * UI.scale)
        let fullHeight = ceil(height(items) * UI.scale)
        let h = min(fullHeight, (screen?.visibleFrame.height ?? fullHeight + 4) - 4)
        let win = MenuWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
        win.cursor.items = items
        win.level_ = level; win.level = .popUpMenu; win.hasShadow = true; win.isOpaque = true; win.backgroundColor = NSColor(Color.gray98)
        win.appearance = NSAppearance(named: .aqua); win.isReleasedWhenClosed = false
        let menu = RMenuView(cursor: win.cursor, level: level, menuWidth: menuWidth, scroll: fullHeight > h)
        win.contentView = NSHostingView(rootView: menu.frame(width: menuWidth, height: h / UI.scale, alignment: .topLeading)
            .scaleEffect(UI.scale, anchor: .topLeading).frame(width: w, height: h, alignment: .topLeading))
        var o = NSPoint(x: p.x, y: p.y - h)
        if let v = screen?.visibleFrame {
            if let parent, o.x + w > v.maxX { o.x = parent.frame.minX - w + 3 * UI.scale }
            o.x = max(v.minX, min(o.x, v.maxX - w - 2))
            o.y = min(v.maxY - h, max(o.y, v.minY + 2))
        }
        win.setFrameOrigin(o); win.orderFrontRegardless(); wins.append(win)
        if level == 0 { install() }
    }
    static func closeFrom(_ level: Int) { wins.filter { $0.level_ >= level }.forEach { $0.orderOut(nil) }; wins.removeAll { $0.level_ >= level } }
    static func dismiss() {
        wins.forEach { $0.orderOut(nil) }; wins.removeAll()
        monitors.forEach { NSEvent.removeMonitor($0) }; monitors.removeAll()
        bar?.end(); bar = nil
    }
    static func openChildren(_ index: Int, level: Int) {
        guard let win = wins.first(where: { $0.level_ == level }) else { return }
        let items = win.cursor.items
        guard items.indices.contains(index), let kids = items[index].children, items[index].enabled else { closeFrom(level + 1); return }
        let above = items.prefix(index).reduce(CGFloat.zero) { $0 + $1.rowHeight }
        show(kids, at: NSPoint(x: win.frame.maxX - 3 * UI.scale, y: win.frame.maxY - above * UI.scale), level: level + 1)
    }
    static func invoke(_ item: RMItem) {
        guard item.enabled, item.children == nil else { return }
        dismiss()
        DispatchQueue.main.async { item.fn?() }
    }
    private static func navigate(_ key: UInt16) -> Bool {
        guard let win = wins.last else { return false }
        let cursor = win.cursor
        switch key {
        case 53, 123: // Esc / left
            if win.level_ > 0 { closeFrom(win.level_) }
            else if key == 123, let bar { bar.step(-1) }
            else { dismiss() }
        case 125, 126: cursor.move(key == 125 ? 1 : -1)
        case 115, 119: cursor.index = nil; cursor.move(key == 115 ? 1 : -1)
        case 124, 36, 76, 49: // right / return / keypad enter / space
            if let i = cursor.index, cursor.items[i].children != nil {
                openChildren(i, level: win.level_)
                wins.last?.cursor.move(1)
            } else if key == 124 {
                bar?.step(1)
            } else if let i = cursor.index { invoke(cursor.items[i]) }
        default: return false
        }
        return true
    }
    private static func install() {
        let down: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let m = NSEvent.addLocalMonitorForEvents(matching: down.union(.keyDown), handler: { e in
            if e.type == .keyDown {
                if Theme.isXP, navigate(e.keyCode) { return nil }
                if e.keyCode == 53 { dismiss(); return nil }
                return e
            }
            if !wins.contains(where: { $0 === e.window }) {
                let sameButton = bar?.button.contains(NSEvent.mouseLocation) == true
                dismiss()
                if sameButton { return nil }
            }
            return e
        }) { monitors.append(m) }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: down, handler: { _ in dismiss() }) { monitors.append(g) }
    }
}
private struct RMenuView: View {
    @ObservedObject var cursor: MenuCursor
    let level: Int; let menuWidth: CGFloat; let scroll: Bool
    var body: some View {
        Group {
            if scroll {
                ScrollViewReader { reader in
                    ScrollView { rows }
                        .onChange(of: cursor.index) { if let i = $0 { reader.scrollTo(i) } }
                }
            } else { rows }
        }.background(Theme.isXP ? Color.white : Color.gray98).overlay(Bevel(raised: true, win: true))
    }
    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(cursor.items.enumerated()), id: \.offset) { i, it in
                if it.sep { VStack(spacing: 0) { Color.shade.frame(height: 1); Color.white.frame(height: 1) }.frame(height: 6).padding(.horizontal, 2) }
                else if it.header {
                    HStack(spacing: 3) {
                        VStack(spacing: 0) { Color.shade.frame(height: 1); Color.white.frame(height: 1) }.frame(maxWidth: .infinity)
                        Text(it.title).font(rf()).foregroundColor(.black).fixedSize()
                        VStack(spacing: 0) { Color.shade.frame(height: 1); Color.white.frame(height: 1) }.frame(maxWidth: .infinity)
                    }.frame(height: 16).padding(.horizontal, 3)
                }
                else {
                    let hot = cursor.index == i && it.enabled
                    HStack(spacing: 0) {
                        ZStack {
                            if it.checked { Text("✓").font(rf(10, bold: true)).foregroundColor(hot ? .white : .black) }
                            else if let ic = it.icon {
                                if Theme.isXP { Image(nsImage: pic(ic)).resizable().interpolation(.high).frame(width: 16, height: 16) }
                                else { Pix(name: ic, w: 16) }
                            }
                        }.frame(width: 26)
                        Text(brand(it.title)).font(rf(10.5, bold: it.bold)).foregroundColor(!it.enabled ? Color.shade : (hot ? .white : .black)).shadow(color: it.enabled ? .clear : .white, radius: 0, x: 1, y: 1)
                        Spacer(minLength: 0)
                        if it.children != nil { Text("▶").font(rf(7)).foregroundColor(hot ? .white : .black).padding(.trailing, 6) }
                    }.frame(height: it.rowHeight).background(hot ? Color.navy : Color.clear).contentShape(Rectangle())
                        .onHover { inside in
                            if inside {
                                cursor.index = i
                                RMenu.openChildren(i, level: level)
                            } else if cursor.index == i && it.children == nil { cursor.index = nil }
                        }
                        .onTapGesture { RMenu.invoke(it) }
                }
            }
        }.padding(.vertical, 3).padding(.horizontal, 2).frame(width: menuWidth)
    }
}
func convert(_ items: [NSMenuItem]) -> [RMItem] {
    items.map { it in
        if it.isSeparatorItem { return RMItem(sep: true) }
        let m = it as? MItem
        return RMItem(title: it.title, icon: m?.iconName, checked: it.state == .on, enabled: it.isEnabled, children: it.submenu.map { convert($0.items) }, fn: m?.fn)
    }
}
func popMenu(_ items: [NSMenuItem]) { popRMenu(convert(items)) }
func popRMenu(_ items: [RMItem]) {
    if Theme.isModern { nativeMenu(items).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) } else { RMenu.show(items, at: NSEvent.mouseLocation) }
}

final class MItem: NSMenuItem {
    var fn: (() -> Void)?; var iconName: String?
    init(_ title: String, icon: String? = nil, checked: Bool = false, enabled: Bool = true, fn: (() -> Void)? = nil) {
        super.init(title: title, action: nil, keyEquivalent: "")
        self.fn = fn; iconName = icon; isEnabled = enabled; state = checked ? .on : .off
        target = self; action = #selector(fire)
    }
    required init(coder: NSCoder) { fatalError() }
    @objc func fire() { fn?() }
}
func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
    let it = NSMenuItem(title: title, action: nil, keyEquivalent: ""); let m = NSMenu(); items.forEach { m.addItem($0) }; it.submenu = m; return it
}

// MARK: right-click (control-click) without the native context menu
struct RightClick: NSViewRepresentable {
    let action: () -> Void
    final class V: NSView {
        var action: () -> Void = {}
        override func hitTest(_ p: NSPoint) -> NSView? {
            let e = NSApp.currentEvent
            guard e?.type == .rightMouseDown || (e?.type == .leftMouseDown && e?.modifierFlags.contains(.control) == true) else { return nil }
            return super.hitTest(p)
        }
        override func rightMouseDown(with e: NSEvent) { action() }
        override func mouseDown(with e: NSEvent) { action() }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.action = action; return v }
    func updateNSView(_ v: V, context: Context) { v.action = action }
}

// MARK: Windows-98 message boxes
private var boxCount = 0
func retroBox(_ title: String, _ text: String, icon: String = "info32", buttons: [String] = ["OK"], _ choose: @escaping (Int) -> Void = { _ in }) {
    if Theme.isModern { choose(nativeAlert(title, text, icon: icon, buttons: buttons)); return }
    boxCount += 1; let id = "box\(boxCount)"
    let font = Theme.isXP ? Luna.font() : (NSFont(name: "Helvetica", size: 11) ?? .systemFont(ofSize: 11)), tw: CGFloat = 250
    let th = ceil((text as NSString).boundingRect(with: NSSize(width: tw, height: 1000), options: .usesLineFragmentOrigin, attributes: [.font: font]).height)
    let bw = CGFloat(buttons.count) * 81 - 6
    let w = max(bw + 24, 12 + 32 + 12 + tw + 12), h = 12 + max(32, th) + 16 + 23 + 12
    WinMgr.shared.open(id, title, w, h) {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Pix(name: icon, w: 32)
                Text(text).font(rf()).foregroundColor(.black).fixedSize(horizontal: false, vertical: true).frame(width: tw, alignment: .leading).padding(.top, 2)
                Spacer(minLength: 0)
            }.padding(.horizontal, 12).padding(.top, 12)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                ForEach(Array(buttons.enumerated()), id: \.offset) { i, b in
                    PushBtn(label: b, isDefault: i == 0, isCancel: i == buttons.count - 1 && buttons.count > 1) { WinMgr.shared.close(id); choose(i) }.frame(width: 75, height: 23)
                }
            }.padding(.bottom, 12)
        }
    }
}
func confirm(_ title: String, _ text: String, ok: String = "Yes", cancel: String = "No", _ yes: @escaping () -> Void) {
    retroBox(title, text, icon: "question32", buttons: [ok, cancel]) { if $0 == 0 { yes() } }
}
func notice(_ text: String) { retroBox(App.name, text) }
func comingSoon() { notice("Coming soon.") }

/// Global UI scale of the classic theme: the 1999 pixel layout is enlarged uniformly (1.0 = original size, default 1.05; 1.5 = exactly 3 device pixels per original pixel on Retina).
enum UI {
    static var scale: CGFloat {
        get {
            #if DEBUG
            if let e = ProcessInfo.processInfo.environment["ICQ_SCALE"], let d = Double(e) { return CGFloat(d) }   // debug builds only
            #endif
            let v = UserDefaults.standard.double(forKey: "ui_scale"); return v >= 1 ? CGFloat(v) : 1.05
        }
        set { UserDefaults.standard.set(Double(newValue), forKey: "ui_scale") }
    }
    /// The chosen scale, reduced so that a window of this client size still fits on the screen (buttons stay reachable).
    static func fit(_ w: CGFloat, _ h: CGFloat, _ th: CGFloat) -> CGFloat {
        let v = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1400, height: 900)
        return max(0.75, min(scale, (v.height - 8) / (h + 8 + th), (v.width - 8) / (w + 8)))
    }
}

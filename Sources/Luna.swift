import AppKit
import SwiftUI

// Luna Blue, at 96 dpi. The 25-point caption shares the top 4-point
// resize border. Keep these units unscaled until WinRoot is displayed.
enum Luna {
    static let caption: CGFloat = 25
    static let button: CGFloat = 21
    static let gap: CGFloat = 3
    static let rightInset: CGFloat = 5
    static let controlsWidth = rightInset + button * 3 + gap * 2

    static func rgb(_ value: Int) -> Color {
        Color(.sRGB, red: Double(value >> 16) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }

    static let face = rgb(0xECE9D8)
    static let selection = rgb(0x316AC5)
    static let fieldEdge = rgb(0x7F9DB9)
    static let paneEdge = rgb(0x919B9C)
    static let amber = LinearGradient(colors: [rgb(0xFFF0CF), rgb(0xFDD98C), rgb(0xF8B330), rgb(0xE59700)], startPoint: .top, endPoint: .bottom)
    static let glow = LinearGradient(colors: [rgb(0xCEE7FF), rgb(0xBCD4F6), rgb(0x89ADE4), rgb(0x6982EE)], startPoint: .top, endPoint: .bottom)
    static let title = NSFont(name: "TrebuchetMS-Bold", size: 13.33) ?? NSFont.boldSystemFont(ofSize: 13)

    static func font(_ size: CGFloat = 11, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "Tahoma-Bold" : "Tahoma", size: size)
            ?? NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }
}

/// Only the top two corners are rounded on an XP window or tab.
struct LunaTop: Shape {
    let radius: CGFloat
    func path(in r: CGRect) -> Path {
        guard radius > 0 else { return Path(r) }
        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.maxY))
        path.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.midX, y: r.minY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: radius)
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        path.closeSubpath()
        return path
    }
}

struct LunaBorder: View {
    let active: Bool
    var body: some View {
        ZStack(alignment: .bottom) {
            Luna.rgb(0x0054E3)
            HStack(spacing: 0) {
                LinearGradient(colors: [Luna.rgb(0x0038B9), Luna.rgb(0x147CFF), Luna.rgb(0x0053DC), Luna.rgb(0x003ABA)], startPoint: .leading, endPoint: .trailing).frame(width: 4)
                Spacer()
                LinearGradient(colors: [Luna.rgb(0x0044CA), Luna.rgb(0x0062FB), Luna.rgb(0x001E8D)], startPoint: .leading, endPoint: .trailing).frame(width: 4)
            }
            LinearGradient(colors: [Luna.rgb(0x003ED1), Luna.rgb(0x0051E9), Luna.rgb(0x001481)], startPoint: .top, endPoint: .bottom).frame(height: 4)
        }.opacity(active ? 1 : 0.32).background(Luna.rgb(0xB4C4ED))
    }
}

struct LunaTitleBar: View {
    @ObservedObject var info: WinInfo
    let close, mini, zoom: () -> Void

    private var paint: LinearGradient {
        LinearGradient(stops: [
            .init(color: Luna.rgb(0x004CC9), location: 0),
            .init(color: Luna.rgb(0x3995FF), location: 0.07),
            .init(color: Luna.rgb(0x1684FF), location: 0.13),
            .init(color: Luna.rgb(0x0055E5), location: 0.31),
            .init(color: Luna.rgb(0x026AFE), location: 0.70),
            .init(color: Luna.rgb(0x0062F3), location: 0.86),
            .init(color: Luna.rgb(0x0043CF), location: 1)
        ], startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: pic("xp_messenger")).resizable().interpolation(.high)
                .frame(width: 16, height: 16).accessibilityHidden(true)
            Text(info.title).font(Font(Luna.title)).lineLimit(1)
                .foregroundColor(info.key ? .white : Luna.rgb(0xD8E4F8))
                .shadow(color: info.key ? Luna.rgb(0x0A1883) : .clear, radius: 0, x: 1, y: 1)
            Spacer(minLength: 0)
            HStack(spacing: Luna.gap) {
                LunaCaptionButton(kind: .minimize, action: mini)
                LunaCaptionButton(kind: info.restoreFrame == nil ? .maximize : .restore, action: zoom)
                    .disabled(!info.resizable)
                LunaCaptionButton(kind: .close, action: close)
            }.fixedSize().opacity(info.key ? 1 : 0.62)
        }
        .padding(.leading, 6).padding(.trailing, Luna.rightInset).padding(.top, 2)
        .frame(height: Luna.caption + 4)
        .background(paint.opacity(info.key ? 1 : 0.32).background(Luna.rgb(0xB4C4ED)))
        .overlay {
            LinearGradient(stops: [.init(color: .black.opacity(0.18), location: 0), .init(color: .clear, location: 0.02),
                                   .init(color: .clear, location: 0.98), .init(color: .black.opacity(0.3), location: 1)],
                           startPoint: .leading, endPoint: .trailing).allowsHitTesting(false)
        }
    }
}

private struct LunaCaptionButton: View {
    enum Kind: String { case minimize = "Minimize", maximize = "Maximize", restore = "Restore", close = "Close" }
    let kind: Kind
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hot = false

    var body: some View {
        Button(action: action) {
            Canvas { c, _ in
                func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
                    c.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(.white))
                }
                switch kind {
                case .minimize:
                    bar(5, 13, 8, 3)
                case .maximize:
                    bar(5, 5, 11, 3); bar(5, 8, 1, 7); bar(15, 8, 1, 7); bar(5, 15, 11, 1)
                case .restore:
                    bar(8, 5, 8, 2); bar(8, 7, 1, 1); bar(15, 7, 1, 6); bar(13, 12, 2, 1)
                    bar(5, 8, 8, 2); bar(5, 10, 1, 5); bar(12, 10, 1, 5); bar(5, 15, 8, 1)
                case .close:
                    var p = Path()
                    p.move(to: CGPoint(x: 5.5, y: 5.5)); p.addLine(to: CGPoint(x: 15.5, y: 15.5))
                    p.move(to: CGPoint(x: 15.5, y: 5.5)); p.addLine(to: CGPoint(x: 5.5, y: 15.5))
                    c.stroke(p, with: .color(.white), lineWidth: 2.5)
                }
            }.frame(width: Luna.button, height: Luna.button).contentShape(Rectangle())
        }
        .buttonStyle(LunaCaptionStyle(red: kind == .close, hot: enabled && hot))
        .opacity(enabled ? 1 : 0.45).onHover { hot = $0 }
        .accessibilityLabel(Text(kind.rawValue)).help(kind.rawValue)
    }
}

private struct LunaCaptionStyle: ButtonStyle {
    let red, hot: Bool
    func makeBody(configuration c: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .circular)
        let colors = red ? [0xFFD4BF, 0xF7855D, 0xE9461D, 0xBC2104] : [0xCEE0FF, 0x80A9FF, 0x3A75F2, 0x1042B2]
        c.label.background {
            shape.fill(RadialGradient(colors: colors.map(Luna.rgb), center: c.isPressed ? .bottomTrailing : .topLeading, startRadius: 0, endRadius: 25))
                .brightness(c.isPressed ? -0.15 : (hot ? 0.13 : 0))
                .overlay(shape.strokeBorder(.white, lineWidth: 1))
                .shadow(color: Luna.rgb(0x00206F).opacity(0.65), radius: 0.75, x: 0, y: 1)
        }
    }
}

struct LunaButtonFace: View {
    let pressed, isDefault: Bool
    @State private var hot = false
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .circular)
        let colors = !enabled ? [0xF5F4EA] : pressed ? [0xD1CCC1, 0xF2F1EE] : [0xFCFCFB, 0xF3F3EF, 0xECEBE6, 0xDEDCCD]
        shape.fill(LinearGradient(colors: colors.map(Luna.rgb), startPoint: .top, endPoint: .bottom))
            .overlay {
                if enabled && !pressed && (hot || isDefault) {
                    shape.inset(by: 1).strokeBorder(hot ? Luna.amber : Luna.glow, lineWidth: 2)
                }
            }
            .overlay(shape.strokeBorder(Luna.rgb(enabled ? 0x003C74 : 0xC9C7BA), lineWidth: 1))
            .onHover { hot = $0 }
    }
}

struct LunaCheck: View {
    let on: Bool
    var radio = false
    @State private var hot = false
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radio ? 6.5 : 0, style: .circular)
        let disabled = Luna.rgb(0xCAC8BB)
        ZStack {
            shape.fill(LinearGradient(colors: [enabled ? Luna.rgb(0xDCDCD7) : .white, .white], startPoint: .topLeading, endPoint: .bottomTrailing))
            if hot && enabled { shape.inset(by: 1).strokeBorder(Luna.amber, lineWidth: 2) }
            shape.strokeBorder(enabled ? Luna.rgb(0x1C5180) : disabled, lineWidth: 1)
            if on && radio {
                Circle().fill(LinearGradient(colors: enabled ? [Luna.rgb(0x55D551), Luna.rgb(0x139210)] : [disabled], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 5, height: 5)
            } else if on {
                Path { p in
                    p.move(to: CGPoint(x: 3, y: 5)); p.addLine(to: CGPoint(x: 5.5, y: 9)); p.addLine(to: CGPoint(x: 10, y: 3))
                }.stroke(enabled ? Luna.rgb(0x21A121) : disabled, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
        }.frame(width: 13, height: 13).onHover { hot = $0 }
    }
}

struct LunaTab: View {
    let on: Bool
    @State private var hot = false
    var body: some View {
        let shape = LunaTop(radius: 3)
        LinearGradient(colors: [.white, Luna.rgb(on ? 0xFCFCFE : 0xF4F3EE)], startPoint: .top, endPoint: .bottom)
            .overlay(shape.stroke(Luna.paneEdge, lineWidth: 1))
            .overlay(alignment: .top) {
                if on || hot {
                    LinearGradient(colors: [Luna.rgb(0xE68B2C), Luna.rgb(0xFFC83C)], startPoint: .top, endPoint: .bottom).frame(height: 3)
                }
            }
            .clipShape(shape).onHover { hot = $0 }
    }
}

/// AppKit converts these anchors to screen coordinates, including WinRoot's
/// scale and the current display's origin. Never position a menu over its label.
private struct LunaAnchor: NSViewRepresentable {
    let name: String
    let anchors: NSMapTable<NSString, NSView>
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { anchors.setObject(view, forKey: name as NSString) }
}

struct LunaMenuBar: View {
    let menus: [(String, [RMItem])]
    @State private var hovered: String?
    @State private var open: String?
    @State private var anchors = NSMapTable<NSString, NSView>.strongToWeakObjects()

    private func show(_ name: String, keyboard: Bool = false) {
        guard let i = menus.firstIndex(where: { $0.0 == name }), let anchor = anchors.object(forKey: name as NSString),
              let window = anchor.window else { return }
        let frame = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        RMenu.show(menus[i].1, at: frame.origin)
        open = name
        RMenu.bar = (frame, { offset in
            let next = (i + offset + menus.count) % menus.count
            show(menus[next].0, keyboard: true)
        }, { open = nil })
        if keyboard { RMenu.wins.first?.cursor.move(1) }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(menus, id: \.0) { name, _ in
                let hot = (open ?? hovered) == name
                Button { show(name) } label: {
                    Text(name).font(rf(11)).padding(.horizontal, 6).frame(height: 19)
                        .foregroundColor(hot ? .white : .black)
                        .background(hot ? Color.navy : .clear).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(LunaAnchor(name: name, anchors: anchors).allowsHitTesting(false))
                .onHover { inside in
                    if inside {
                        hovered = name
                        if let open, open != name { show(name) }
                    } else if hovered == name { hovered = nil }
                }
            }
            Spacer(minLength: 0)
        }.padding(.leading, 1).frame(height: 20).background(Luna.face)
            .overlay(Color.white.frame(height: 1), alignment: .bottom)
    }
}

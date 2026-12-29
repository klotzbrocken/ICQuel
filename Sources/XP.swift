import SwiftUI
import AppKit

// The Messenger client area uses pale blue glass even when Luna draws a beige dialog.
enum XP {
    static func rgb(_ value: Int) -> Color { Luna.rgb(value) }
    static let outline = rgb(0x8491a9)
    static var initialStatus: Status {
        let settings = UserDefaults.standard
        guard settings.object(forKey: "xp.rememberStatus") as? Bool != false,
              let name = settings.string(forKey: "xp.savedStatus"),
              let status = Status(rawValue: name), status != .offline else { return .online }
        return status
    }
    static let ink = rgb(0x142949)
    static let link = rgb(0x123879)
    static let glass = gradient([0xffffff, 0xf4f6fd, 0xe3e9f6, 0xd2daee, 0xedf1fa])
    static func gradient(_ colors: [Int]) -> LinearGradient {
        LinearGradient(colors: colors.map(rgb), startPoint: .top, endPoint: .bottom)
    }

    static let pictures = [("hill", "Hills"), ("flower", "Daisy"), ("avatar", "Messenger")]
    static func choosePicture(_ binding: Binding<String>) {
        popRMenu(pictures.map { id, label in
            RMItem(title: label, icon: "xp_" + id, checked: binding.wrappedValue == id) { binding.wrappedValue = id }
        })
    }

    static func statuses() -> [RMItem] {
        let s = Store.shared
        return [Status.online, .occupied, .away, .na, .dnd, .ffc, .invisible, .offline].map { st in
            RMItem(title: st.xpLabel, icon: "xp_" + st.xpIcon, checked: s.status == st) { ICQ.setStatus(st) }
        }
    }

    static func contactMenu(_ c: Contact) -> [RMItem] {
        let u = c.uin
        var rows = [
            RMItem(title: "Send an Instant Message", icon: "xp_messenger", bold: true) { ICQ.openSession(u) },
            RMItem(title: "Send a File…", icon: "xp_file") { ICQ.openSession(u); Attach.pickFile(u) },
            RMItem(title: "View Message History") { ICQ.openArchive(u) }, RMItem(sep: true)
        ] + convert(ICQ.contactItems(c))
        if c.isBot {
            rows.append(RMItem(title: "Edit AI Chatbot…") { ICQ.openBot(u) })
            rows.append(RMItem(title: "AI Assistant Mode", checked: c.isAssistant) { Store.shared.toggleAssistant(u) })
        }
        return rows + [RMItem(sep: true), RMItem(title: "Delete Contact…") { ICQ.confirmDelete(u) }]
    }
}

extension Status {
    var xpLabel: String {
        switch self {
        case .occupied: return "Busy"
        case .na: return "Be Right Back"
        case .dnd: return "Do Not Disturb"
        case .invisible: return "Appear Offline"
        default: return label
        }
    }
    var xpIcon: String {
        switch self {
        case .away, .na: return "away"
        case .occupied, .dnd: return "busy"
        case .offline, .invisible: return "offline"
        case .online, .ffc: return "online"
        }
    }
}

struct XPIcon: View {
    let name: String
    var size: CGFloat
    init(_ name: String, _ size: CGFloat = 16) { self.name = name; self.size = size }
    var body: some View {
        Image(nsImage: pic("xp_" + name)).resizable().interpolation(.high).frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct XPWordmark: View {
    var full = true
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("msn").font(.custom("Arial-BoldItalicMT", size: 17)).kerning(-1).foregroundColor(XP.rgb(0x102e6a))
                .overlay(XPIcon("butterfly", 13).offset(x: 11, y: -1), alignment: .topTrailing)
            if full { Text("Messenger").font(.custom("Verdana-Bold", size: 11.5)).foregroundColor(XP.ink).padding(.leading, 15) }
        }.fixedSize()
    }
}

struct XPArrow: View {
    var up = false
    var body: some View {
        Canvas { ctx, s in
            var p = Path()
            p.move(to: .zero); p.addLine(to: CGPoint(x: s.width, y: 0))
            p.addLine(to: CGPoint(x: s.width / 2, y: s.height)); p.closeSubpath()
            ctx.fill(p, with: .color(XP.ink))
        }.frame(width: 7, height: 4).rotationEffect(.degrees(up ? 180 : 0)).accessibilityHidden(true)
    }
}

/// A flat toolbar item that acquires a thin inset border on hover.
struct XPTool<Content: View>: View {
    let label: String
    let action: () -> Void
    let content: Content
    @State private var hot = false
    @Environment(\.isEnabled) private var enabled
    init(_ label: String, action: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.label = label; self.action = action; self.content = content()
    }
    var body: some View {
        Button(action: action) { content.padding(2).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .background(RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(hot && enabled ? 0.56 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(hot && enabled ? XP.outline : Color.clear))
            .onHover { hot = $0 }.accessibilityLabel(label).help(label)
    }
}

struct XPBackdrop: View {
    var body: some View {
        Canvas { ctx, s in
            let w = s.width, h = s.height
            for index in 0..<2 {
                let t = CGFloat(index)
                var path = Path()
                path.move(to: CGPoint(x: w, y: h * (0.28 + t * 0.29)))
                path.addCurve(to: CGPoint(x: w * (0.58 - t * 0.5), y: h),
                              control1: CGPoint(x: w * (0.8 - t * 0.3), y: h * 0.49),
                              control2: CGPoint(x: w * (0.79 - t * 0.3), y: h * 0.85))
                path.addLine(to: CGPoint(x: w, y: h)); path.closeSubpath()
                ctx.fill(path, with: .linearGradient(Gradient(colors: [XP.rgb(0xb7c9e8).opacity(0.55), .white.opacity(0.2)]),
                                                     startPoint: CGPoint(x: w * 0.7, y: h * 0.6), endPoint: CGPoint(x: w, y: h)))
            }
        }.background(XP.gradient([0xdce3f2, 0xf3f5fc, 0xeff2fa, 0xe2e8f7])).allowsHitTesting(false)
    }
}

struct XPConnecting: View {
    @State private var progress = 0
    var body: some View {
        VStack(spacing: 10) {
            XPWordmark()
            XPIcon("messenger", 72).rotationEffect(.degrees(progress % 2 == 0 ? 5 : -5))
            Text(progress > 6 ? "Retrieving your contact list…" : "Signing in…").font(rf(12))
            HStack(spacing: 2) {
                ForEach(0..<15, id: \.self) { i in
                    XP.gradient([0xb0f578, 0x4fc535, 0x92e679]).frame(width: 9, height: 10).opacity(i < progress ? 1 : 0)
                }
            }.padding(3).background(Color.white).overlay(Bevel(raised: false))
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(XPBackdrop())
        .task {
            for i in 1...15 {
                do { try await Task.sleep(nanoseconds: 105_000_000) } catch { return }
                progress = i
            }
            if !Task.isCancelled { WinMgr.shared.close("connect"); ICQ.begin() }
        }
    }
}

struct XPAbout: View {
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) { XPIcon("messenger", 54); XPWordmark() }
            Text("\(App.name)  \(version)  •  Windows XP").font(rf(12, bold: true))
            Text("Independent fan theme inspired by MSN Messenger 7.5. Uses ICQuel contacts and services. No Microsoft account or connection to MSN.").multilineTextAlignment(.center)
            RButton(title: "OK", isDefault: true) { WinMgr.shared.close("about") }.keyboardShortcut(.defaultAction)
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity).background(XPBackdrop())
    }
}

struct XPAdd: View {
    @ObservedObject private var s = Store.shared
    @State private var name = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                XPIcon("add", 38)
                Text("Add a Contact").font(rf(15, bold: true)).foregroundColor(XP.link)
                Spacer()
            }.padding(10).background(XP.gradient([0xffffff, 0xdce9fe]))
            VStack(alignment: .leading, spacing: 6) {
                Text("Type a display name for a new sample contact.")
                RField(placeholder: "Display name", text: $name, onSubmit: add).focused($focused)
                HStack(spacing: 5) {
                    RButton(title: "Messages…", minWidth: 88) { ICQ.openMessagesImport() }.disabled(!s.bridgeEnabled)
                    RButton(title: "WhatsApp…", minWidth: 88) { ICQ.openWAImport() }.disabled(!s.waEnabled)
                    RButton(title: "AI Chatbot…", minWidth: 88) { ICQ.openBot(nil) }
                }
                Text("Enable chat services in Options > Bridge.").foregroundColor(.hint)
            }.padding(.horizontal, 12)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                RButton(title: "Add", isDefault: true, action: add).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                RButton(title: "Cancel") { WinMgr.shared.close("add") }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 12).padding(.bottom, 10)
        }.onAppear { focused = true }
    }
    private func add() {
        if let c = s.add(name) { s.selected = c.uin; WinMgr.shared.close("add") }
    }
}

import SwiftUI
import AppKit
import UniformTypeIdentifiers

// The two participants share one conversation, including messages arriving while it is open.
struct XPChat: View {
    static let size = CGSize(width: 536, height: 454)
    let uin: String
    @ObservedObject private var s = Store.shared
    @ObservedObject private var draft: Delivery
    @AppStorage("xp.picture") private var myPicture = "hill"
    @AppStorage("xp.showPictures") private var pictures = true
    @AppStorage("xp.chatBackdrop") private var background = ""
    @AppStorage("xp.chatTypeface") private var face = "ArialMT"
    @AppStorage("xp.chatColor") private var ink = 0x172b87
    @AppStorage("xp.chatSize") private var pointSize = 13
    @AppStorage("xp.showChatTools") private var showTools = true
    @State private var handwriting = false
    @State private var wink: String?
    @State private var shake: CGFloat = 0
    @State private var nudged: Date?
    @State private var editor = XPEditorHandle()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(uin: String) {
        self.uin = uin
        let value = Delivery.forContact(uin)
        _draft = ObservedObject(wrappedValue: value)
        _handwriting = State(initialValue: XPInk.hasInk(value))
    }

    private var contact: Contact? { s.contact(uin) }
    private var files: [URL] { s.attachments[uin] ?? [] }
    private var history: [Msg] { s.history[uin] ?? [] }
    private var outgoingFont: NSFont { NSFont(name: face, size: CGFloat(pointSize)) ?? Luna.font(CGFloat(pointSize)) }
    private var statusText: String {
        if draft.sending { return "Sending…" }
        if s.drafting.contains(uin) { return "Preparing an AI reply draft…" }
        if s.aiDrafts[uin] != nil { return "Review the AI draft before sending." }
        if let m = history.last(where: { $0.dir == "in" }) {
            return "Last message received at " + m.t.formatted(date: .omitted, time: .shortened) + " on " + m.t.formatted(date: .numeric, time: .omitted) + "."
        }
        return ""
    }
    private func toolbarItem(_ icon: String, _ label: String, _ tip: String, _ action: @escaping () -> Void) -> some View {
        XPTool(tip, action: action) {
            VStack(spacing: 0) {
                XPToolbarIcon(icon, 26)
                Text(label).font(rf(10.5)).foregroundColor(XP.ink).fixedSize()
            }.padding(.horizontal, 3)
        }
    }

    private var fontItems: [RMItem] {
        let faces = [("ArialMT", "Arial"), ("Tahoma", "Tahoma"), ("ComicSansMS", "Comic Sans MS"), ("Verdana", "Verdana")]
        let colors = [(0x172b87, "Blue"), (0x000000, "Black"), (0x8e1686, "Purple"), (0xb51111, "Red"), (0x006931, "Green")]
        return faces.map { id, label in RMItem(title: label, checked: face == id) { face = id } }
            + [RMItem(sep: true), RMItem(title: "Size", children: [11, 13, 16, 20].map { n in
                RMItem(title: "\(n)", checked: pointSize == n) { pointSize = n }
            }), RMItem(title: "Color", children: colors.map { value, name in
                RMItem(title: name, checked: ink == value) { ink = value }
            })]
    }
    private var backdropItems: [RMItem] {
        [RMItem(title: "None", checked: background.isEmpty) { background = "" }] +
            XP.pictures.map { id, name in RMItem(title: name, icon: "xp_" + id, checked: background == id) { background = id } }
    }
    private var emotes: [RMItem] {
        [("smile", "Smile", ":-)"), ("wink", "Wink", ";-)"), ("nudge", "Surprised", ":-O"),
         ("", "Big grin", ":-D"), ("", "Sad", ":-("), ("", "Tongue", ":-P"), ("", "Cool", "8-)"), ("", "Heart", "<3")]
            .map { icon, name, code in
                RMItem(title: name + "   " + code, icon: icon.isEmpty ? nil : "xp_" + icon) { editor.insert(code) }
            }
    }

    private func menus(_ c: Contact) -> [(String, [RMItem])] {
        let edit = [("Cut", #selector(NSText.cut(_:))), ("Copy", #selector(NSText.copy(_:))),
                    ("Paste", #selector(NSText.paste(_:))), ("Select All", #selector(NSText.selectAll(_:)))]
        return [
            ("File", [RMItem(title: "Send a File…", icon: "xp_file", enabled: !draft.sending) { Attach.pickFile(uin) },
                      RMItem(title: "View Message History") { ICQ.openArchive(uin) },
                      RMItem(sep: true), RMItem(title: "Close") { WinMgr.shared.close("sess" + uin) }]),
            ("Edit", edit.map { title, selector in RMItem(title: title) { NSApp.sendAction(selector, to: nil, from: nil) } }),
            ("Actions", [RMItem(title: "Send a Nudge", icon: "xp_nudge", enabled: c.isDemo) { nudge() },
                         RMItem(title: "Insert an Emoticon", children: emotes),
                         RMItem(title: "Send a Photo…", icon: "xp_photo", enabled: !draft.sending) { Attach.pickPhoto(uin) }]
                + convert(ICQ.contactItems(c))),
            ("Tools", [RMItem(title: "Show Toolbar", checked: showTools) { showTools.toggle() },
                       RMItem(title: "Change Font…", children: fontItems),
                       RMItem(title: "Change Background", children: backdropItems),
                       RMItem(title: "Show Display Pictures", checked: pictures) { pictures.toggle() },
                       RMItem(title: "Options…") { ICQ.openPrefs(3) }]),
            ("Help", [RMItem(title: "About " + App.name) { ICQ.openAbout() }])
        ]
    }
    var body: some View {
        Group {
            if let c = contact {
                VStack(spacing: 0) {
                    LunaMenuBar(menus: menus(c))
                    toolbar(c)
                    HStack(spacing: 7) {
                        VStack(spacing: 6) {
                            conversation(c)
                            composer(c)
                        }
                        if pictures { displays(c) }
                    }.padding(.top, 6).padding(.bottom, 8).padding(.leading, 9).padding(.trailing, 16)
                    footer(c)
                }.background(XPBackdrop()).offset(x: shake).clipped()
                .overlay {
                    if let wink {
                        XPIcon(wink, 110).shadow(radius: 3).allowsHitTesting(false)
                            .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                    }
                }
                .onAppear { draft.updateSuggestion() }
                .onChange(of: c.name) { WinMgr.shared.setTitle("sess" + uin, $0 + " - Conversation") }
                .onChange(of: s.aiDrafts[uin]) { _ in draft.updateSuggestion() }
            } else {
                Text("This contact is no longer on your list.").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func invite() {
        let others = s.contacts.filter {
            $0.uin != uin && !(s.hideDemo && $0.isDemo) && !($0.isIM && !s.opts.showIMessage)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        popRMenu([RMItem(title: "Open a separate conversation", enabled: false, header: true)] +
            others.prefix(18).map { other in
                RMItem(title: other.name, icon: s.online.contains(other.uin) ? "xp_online" : "xp_offline") {
                    ICQ.openSession(other.uin)
                }
            } + [RMItem(sep: true), RMItem(title: "Contact List…") { ICQ.openApp() }])
    }

    private func activities() {
        popRMenu([
            RMItem(title: "Send a Photo…", icon: "xp_photo", enabled: !draft.sending) { Attach.pickPhoto(uin) },
            RMItem(title: "Insert a GIF…", icon: "xp_smile", enabled: !draft.sending) { Attach.giphy(uin) },
            RMItem(title: "Change Background", children: backdropItems),
            RMItem(sep: true),
            RMItem(title: "View Message History", icon: "xp_mail") { ICQ.openArchive(uin) },
            RMItem(title: "Find Messages…", icon: "xp_search") { ICQ.openFind() }
        ])
    }

    private func toolbar(_ c: Contact) -> some View {
        HStack(alignment: .top, spacing: 0) {
            XPTool(showTools ? "Hide toolbar" : "Show toolbar", action: { showTools.toggle() }) {
                XPArrow(up: showTools).frame(width: 13, height: 13).background(Circle().fill(XP.glass))
                    .overlay(Circle().strokeBorder(XP.outline))
            }.padding(.top, 1)
            if showTools {
                HStack(spacing: 6) {
                    toolbarItem("invite", "Invite", "Open a separate conversation", invite)
                    toolbarItem("file", "Send Files", "Choose a file to attach") { Attach.pickFile(uin) }.disabled(draft.sending)
                    toolbarItem("video", "Video", "Start a FaceTime video call") { ICQ.faceTime(c, audio: false) }
                    toolbarItem("voice", "Voice", "Start a FaceTime audio call") { ICQ.faceTime(c, audio: true) }
                    toolbarItem("activities", "Activities", "Photos, GIFs, backgrounds and history", activities)
                    toolbarItem("games", "Games", "Play a game on this Mac") {
                        popRMenu([RMItem(title: "Tic-Tac-Toe (local)", icon: "xp_games") { XPGames.open() }])
                    }
                }.padding(.top, 3)
            }
            Spacer(minLength: 0)
            if showTools {
                HStack(spacing: 2) {
                    XPTool(s.sounds ? "Mute sounds" : "Enable sounds", action: { s.sounds.toggle(); s.save() }) {
                        XPToolbarIcon(s.sounds ? "sound" : "block", 17)
                    }
                    XPTool("Change font and color", action: { popRMenu(fontItems) }) { XPToolbarIcon("pen", 17) }
                }.padding(.top, 20).padding(.trailing, 34)
            }
            XPWordmark(full: false).padding(.trailing, 30)
        }.padding(.leading, 2).frame(height: showTools ? 52 : 21, alignment: .top)
            .background { if showTools { XPToolbarGlass() } else { XP.glass } }
    }

    private func displays(_ c: Contact) -> some View {
        VStack(spacing: 5) {
            XPDisplay(picture: "avatar", label: "Contact details") { popRMenu(XP.contactMenu(c)) }
            Spacer(minLength: 0)
            XPDisplay(picture: myPicture, label: "Change display picture") { XP.choosePicture($myPicture) }
        }.frame(width: 106)
            .overlay(alignment: .topTrailing) {
                Button { pictures = false } label: {
                    XPArrow().rotationEffect(.degrees(-90)).frame(width: 9, height: 26)
                        .background(XP.glass).clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(XP.outline))
                }.buttonStyle(.plain).offset(x: 8, y: 7).help("Hide display pictures")
            }
    }

    private func conversation(_ c: Contact) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Text("To:").foregroundColor(XP.ink)
                Text(c.name).font(rf(11)).lineLimit(1)
                if c.isIM || c.isWA || c.isBot {
                    Text(c.isIM ? "(iMessage)" : (c.isWA ? "(WhatsApp)" : "(AI Chatbot)")).foregroundColor(.hint)
                }
                Spacer(minLength: 0)
                if !pictures {
                    XPTool("Show display pictures", action: { pictures = true }) { XPIcon("messenger", 15) }
                }
            }.padding(.horizontal, 7).frame(height: 23).background(XP.gradient([0xe5ebf7, 0xf6f9ff, 0xe7ebf5]))
                .overlay(XP.outline.frame(height: 1), alignment: .bottom)
            if let warning = warning(c) {
                HStack(alignment: .top, spacing: 5) {
                    Text("i").font(.custom("Georgia-Bold", size: 10)).foregroundColor(.white)
                        .frame(width: 13, height: 13).background(Circle().fill(XP.rgb(0x2353b8)))
                    Text(warning).font(rf(11)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }.padding(4).background(XP.rgb(0xffffdf))
                    .overlay(XP.outline.frame(height: 1), alignment: .bottom)
            }
            Transcript(uin: uin) { messages in
                LazyVStack(alignment: .leading, spacing: 3) {
                    if messages.isEmpty {
                        Text("Never give out your password or credit card number in an instant message conversation.")
                            .foregroundColor(.gray).font(.custom("ArialMT", size: 13))
                    }
                    ForEach(messages) { m in line(m, c) }
                    if s.showReceipts, messages.last?.id == history.last?.id, messages.last?.dir == "out",
                       let receipt = s.receipts[uin] {
                        Text(receipt).font(rf(10)).foregroundColor(.hint).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    if nudged != nil {
                        Text(c.isDemo && warning(c) == nil ? "You have just sent a nudge!" : "Nudge preview on this Mac only.")
                            .font(rf(11, bold: true)).foregroundColor(XP.link)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
            }.background {
                if !background.isEmpty {
                    GeometryReader { g in
                        Image(nsImage: pic("xp_" + background)).resizable().scaledToFill()
                            .frame(width: g.size.width, height: g.size.height).opacity(0.23).clipped()
                    }
                }
            }.onChange(of: history.last?.id) { _ in nudged = nil }
        }.background(Color.white).clipShape(LunaTop(radius: 7)).overlay(LunaTop(radius: 7).stroke(XP.outline, lineWidth: 1))
    }

    private func warning(_ c: Contact) -> String? {
        if s.status == .offline { return "You are offline. Change your status to send messages." }
        if c.isDemo && !s.online.contains(uin) { return "\(c.name) appears to be offline." }
        if c.isIM && !s.bridgeEnabled { return "Messages is off. Open Options > Bridge to enable it." }
        if c.isWA && !s.waEnabled { return "WhatsApp is off. Open Options > Bridge to enable it." }
        return nil
    }

    private func line(_ m: Msg, _ c: Contact) -> some View {
        let mine = m.dir == "out"
        return VStack(alignment: .leading, spacing: 1) {
            Text((mine ? s.nick : c.name) + " says:").font(.custom("ArialMT", size: 12.5))
                .foregroundColor(XP.rgb(0x606060))
            if !m.text.isEmpty {
                XPEmoticons.render(m.text)
                    .font(mine ? Font(outgoingFont) : .custom("ArialMT", size: 13))
                    .foregroundColor(mine ? XP.rgb(ink) : .black)
                    .textSelection(.enabled).padding(.leading, 12)
            }
            if let f = m.files, !f.isEmpty { AttachList(files: f).padding(.leading, 12) }
        }.frame(maxWidth: .infinity, alignment: .leading).help(stamp(m.t))
    }

    private func insertWink() {
        let options = [("wink", "Wink", ";-)"), ("smile", "Smile", ":-)"), ("nudge", "Surprise", ":-O")]
        popRMenu(options.map { image, name, code in
            RMItem(title: name, icon: "xp_" + image) {
                editor.insert(code)
                withAnimation(.easeOut(duration: 0.18)) { wink = image }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) {
                    withAnimation(.easeIn(duration: 0.18)) { wink = nil }
                }
            }
        })
    }

    private func voiceClip() {
        if Persist.testMode { return }
        let panel = NSOpenPanel()
        panel.title = "Attach a voice clip"
        panel.allowedContentTypes = [.audio]
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { Attach.add(uin, url) }
    }

    private func editorTools(_ c: Contact) -> some View {
        HStack(spacing: 4) {
            XPTool("Change font and color on this Mac", action: { popRMenu(fontItems) }) { XPIcon("font", 16) }
            XPTool("Insert an emoticon", action: { popRMenu(emotes) }) {
                HStack(spacing: 4) { XPIcon("smile", 16); XPArrow() }
            }.disabled(handwriting)
            XPTool("Attach a recorded voice clip", action: voiceClip) {
                HStack(spacing: 2) { XPToolbarIcon("sound", 16); Text("Voice Clip").font(rf(10.5)) }
            }
            XPTool("Preview a wink locally and insert its text code", action: insertWink) {
                HStack(spacing: 3) { XPIcon("wink", 16); Text("Winks").font(rf(10.5)); XPArrow() }
            }.disabled(handwriting)
            XPTool("Change background", action: { popRMenu(backdropItems) }) {
                HStack(spacing: 3) { XPIcon("photo", 16); XPArrow() }
            }
            XPTool("Pictures and animated GIFs", action: {
                popRMenu([RMItem(title: "Send a Photo…", icon: "xp_photo") { Attach.pickPhoto(uin) },
                          RMItem(title: "Find a GIF…", icon: "xp_smile") { Attach.giphy(uin) }])
            }) { HStack(spacing: 3) { XPToolbarIcon("gift", 16); XPArrow() } }
            XPTool(c.isDemo && warning(c) == nil ? "Send a nudge" : "Preview nudge locally", action: nudge) { XPIcon("nudge", 17) }
            Spacer(minLength: 0)
            if s.canDraft(c) {
                XPTool("Prepare AI reply draft", action: { s.prepareDraft(for: c, force: true) }) { Text("Draft…") }
                    .disabled(!draft.text.isEmpty || s.drafting.contains(uin) || handwriting)
            }
        }.disabled(draft.sending).padding(.horizontal, 4).frame(height: 23).background(XP.glass)
            .overlay(XP.outline.frame(height: 1), alignment: .bottom)
    }

    private func tab(_ title: String, ink: Bool) -> some View {
        let active = ink == handwriting
        return Button {
            handwriting = ink
            if !ink { editor.focus() }
        } label: {
            Text(title).font(rf(10)).foregroundColor(XP.ink).padding(.horizontal, 6).frame(height: 17)
                .background(active ? Color.white : XP.rgb(0xe4e9f4))
                .overlay(XP.outline.frame(width: 1), alignment: .leading)
                .overlay((active ? XP.rgb(0xe4a031) : XP.outline).frame(height: active ? 2 : 1), alignment: .bottom)
        }.buttonStyle(.plain)
    }

    private func composer(_ c: Contact) -> some View {
        VStack(spacing: 0) {
            editorTools(c)
            if !files.isEmpty {
                HStack {
                    XPIcon("file", 14)
                    Text(files.map(\.lastPathComponent).joined(separator: ", ")).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    XPTool("Remove all attachments", action: { s.attachments[uin] = nil }) { Text("Remove").underline() }.disabled(draft.sending)
                }.padding(.horizontal, 6).frame(height: 20).background(XP.rgb(0xfffce4))
            }
            if let error = draft.error {
                HStack {
                    Text(error).font(rf(10)).foregroundColor(XP.rgb(0x971515)).lineLimit(2).help(error)
                    Spacer(minLength: 0)
                    XPTool("Dismiss error", action: { draft.error = nil }) { Text("×") }
                }.padding(.horizontal, 5).background(XP.rgb(0xfffce4))
            }
            HStack(spacing: 3) {
                if handwriting {
                    XPInkPad(draft: draft).disabled(draft.sending)
                } else {
                    XPEditor(text: $draft.text, font: outgoingFont, color: NSColor(XP.rgb(ink)), enabled: !draft.sending,
                             handle: editor, send: send)
                }
                Button(action: send) {
                    Text("Send").font(rf(11)).frame(width: 53, height: 39)
                        .background(XP.gradient([0xffffff, 0xf6f8fd, 0xe2e8f4]))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(XP.outline))
                }.buttonStyle(.plain).disabled(draft.sending || !(draft.canSend || (handwriting && XPInk.hasInk(draft))))
                    .padding(.trailing, 5)
            }.frame(height: handwriting ? 75 : 65).padding(.vertical, 3)
            HStack(spacing: 0) {
                Text(handwriting && !draft.text.isEmpty ? "Send includes your typed message." : statusText)
                    .font(rf(10)).foregroundColor(XP.ink).lineLimit(1).help(statusText).padding(.leading, 5)
                Spacer(minLength: 0)
                tab(XPInk.hasInk(draft) ? "Handwrite •" : "Handwrite", ink: true)
                tab("Type", ink: false)
            }.padding(.trailing, 8).frame(height: 19).background(XP.glass)
                .overlay(XP.outline.frame(height: 1), alignment: .top)
        }.background(Color.white).clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(XP.outline))
    }

    private func footer(_ c: Contact) -> some View {
        HStack(spacing: 5) {
            XPTool("View message history", action: { ICQ.openArchive(uin) }) {
                Text("View your conversation history with " + c.name).font(rf(10.5)).foregroundColor(XP.link).lineLimit(1)
            }
            Spacer(minLength: 0)
            Canvas { ctx, _ in
                for i in 0..<3 { for j in 0...i {
                    ctx.fill(Path(CGRect(x: 10 - j * 4, y: 2 + i * 4, width: 2, height: 2)), with: .color(XP.outline))
                } }
            }.frame(width: 14, height: 14)
        }.padding(.leading, 10).frame(height: 21).background(Color.white.opacity(0.75))
            .overlay(XP.outline.opacity(0.7).frame(height: 1), alignment: .top)
    }
    private func send() {
        guard !draft.sending, !handwriting || XPInk.attach(draft), draft.canSend else { return }
        draft.send()
        editor.focus()
    }
    private func nudge() {
        if let last = nudged, Date().timeIntervalSince(last) < 2 { return }
        nudged = Date()
        Sound.play("xp_nudge")
        guard !reduceMotion else { return }
        Task { @MainActor in
            for x in [6, -6, 5, -5, 4, -4, 2, -2, 0] {
                shake = CGFloat(x)
                try? await Task.sleep(nanoseconds: 45_000_000)
            }
        }
    }
}


private struct XPToolbarGlass: View {
    var body: some View {
        Canvas { ctx, s in
            let x = s.width - 155
            var p = Path()
            p.move(to: .zero); p.addLine(to: CGPoint(x: s.width, y: 0))
            p.addLine(to: CGPoint(x: s.width, y: 19)); p.addLine(to: CGPoint(x: x, y: 19))
            p.addCurve(to: CGPoint(x: x - 41, y: s.height - 1), control1: CGPoint(x: x - 17, y: 19),
                       control2: CGPoint(x: x - 27, y: s.height - 1))
            p.addLine(to: CGPoint(x: 0, y: s.height - 1))
            ctx.fill(p, with: .linearGradient(Gradient(colors: [XP.rgb(0xcbd6ed), .white, XP.rgb(0xe0e9fa),
                XP.rgb(0xc7d2e7), XP.rgb(0xe6eefa), .white, XP.rgb(0xdce6f6)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height)))
            ctx.stroke(p, with: .color(XP.outline.opacity(0.7)), lineWidth: 1)
        }.allowsHitTesting(false)
    }
}

private struct XPDisplay: View {
    let picture: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                XPIcon(picture, 96).clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(XP.outline))
                HStack { Spacer(); XPArrow() }.frame(width: 92, height: 14)
            }.padding(.top, 4).frame(width: 106)
                .background(XP.gradient([0xfcfeff, 0xe2e8f4, 0xf1f4fb]))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(XP.outline))
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

enum XPEmoticons {
    private static let codes = [":-)": "smile", ":)": "smile", ";-)": "wink", ";)": "wink", ":-O": "nudge"]
    private static let pattern = try! NSRegularExpression(pattern: #"(?<!\S)(?:[:;]-?\)|:-O)(?!\S)"#)
    static func render(_ value: String) -> Text {
        let source = value as NSString
        let matches = pattern.matches(in: value, range: NSRange(location: 0, length: source.length))
        if matches.isEmpty { return Text(verbatim: value) }
        var result = Text(""), start = 0
        for match in matches {
            guard let name = codes[source.substring(with: match.range)] else { continue }
            let image = pic("xp_" + name).copy() as! NSImage
            image.size = NSSize(width: 17, height: 17)
            result = result + Text(verbatim: source.substring(with: NSRange(location: start, length: match.range.location - start)))
                + Text(Image(nsImage: image)).baselineOffset(-3)
            start = NSMaxRange(match.range)
        }
        return result + Text(verbatim: source.substring(from: start))
    }
}

/// Keep selection and marked text in AppKit, including while a menu is open.
private final class XPEditorHandle {
    weak var view: NSTextView?
    func focus() { if let view { view.window?.makeFirstResponder(view) } }
    func insert(_ code: String) {
        guard let view, view.isEditable else { return }
        focus()
        let range = view.selectedRange()
        let space = range.location > 0 && (view.string as NSString).character(at: range.location - 1) != 32
        view.insertText((space ? " " : "") + code + " ", replacementRange: range)
    }
}

private struct XPEditor: NSViewRepresentable {
    @Binding var text: String
    let font: NSFont
    let color: NSColor
    let enabled: Bool
    let handle: XPEditorHandle
    let send: () -> Void

    final class Editor: NSTextView {
        var submit: () -> Void = {}
        override func keyDown(with event: NSEvent) {
            if (event.keyCode == 36 || event.keyCode == 76) && !hasMarkedText() {
                if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.option) { insertNewline(nil) }
                else { submit() }
                return
            }
            super.keyDown(with: event)
        }
    }

    final class Observer: NSObject, NSTextViewDelegate {
        var parent: XPEditor
        init(_ value: XPEditor) { parent = value }
        func textDidChange(_ notification: Notification) {
            if let editor = notification.object as? NSTextView { parent.text = editor.string }
        }
    }
    func makeCoordinator() -> Observer { Observer(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .noBorder
        let v = Editor(frame: scroll.contentView.bounds)
        v.isRichText = false; v.allowsUndo = true; v.isAutomaticQuoteSubstitutionEnabled = false
        v.isAutomaticDashSubstitutionEnabled = false; v.isAutomaticTextReplacementEnabled = false
        v.isVerticallyResizable = true; v.isHorizontallyResizable = false
        v.minSize = .zero; v.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        v.autoresizingMask = [.width]; v.textContainer?.widthTracksTextView = true
        v.textContainerInset = NSSize(width: 2, height: 2)
        v.delegate = context.coordinator
        v.setAccessibilityLabel("Instant message")
        scroll.documentView = v
        handle.view = v
        DispatchQueue.main.async { [weak v] in if let v { v.window?.makeFirstResponder(v) } }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let v = scroll.documentView as? Editor else { return }
        context.coordinator.parent = self
        v.submit = send
        if v.isEditable != enabled { v.isEditable = enabled }
        guard !v.hasMarkedText() else { return }
        if v.string != text {
            v.string = text
            v.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            v.undoManager?.removeAllActions(withTarget: v)
        }
        v.insertionPointColor = .black
        if v.font != font { v.font = font }
        if v.textColor != color { v.textColor = color }
    }
}

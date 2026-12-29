import SwiftUI
import AppKit

struct XPGroup: Identifiable {
    let id: String
    let contacts: [Contact]

    static func sections(_ s: Store, query: String, byName: Bool = false) -> [XPGroup] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var buckets: [String: [Contact]] = [:]
        for c in s.contacts {
            if (s.hideDemo && c.isDemo) || (!s.opts.showIMessage && c.isIM) { continue }
            if !term.isEmpty && !c.name.localizedCaseInsensitiveContains(term) && !c.displayNumber.contains(term) { continue }
            let group: String
            if c.isIM { group = "iMessage" }
            else if c.isWA { group = "WhatsApp" }
            else if c.isBot { group = "AI Chatbots" }
            else if s.status != .offline && s.online.contains(c.uin) { group = "Online" }
            else if s.opts.showOffline { group = "Offline" }
            else { continue }
            buckets[byName ? "All Contacts" : group, default: []].append(c)
        }
        return ["All Contacts", "Online", "iMessage", "WhatsApp", "AI Chatbots", "Offline"].compactMap { id in
            guard let list = buckets[id] else { return nil }
            return XPGroup(id: id, contacts: list.sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            })
        }
    }
}

struct XPContacts: View {
    // At 1x the Luna frame brings this to the 301 × 518 sign-in window.
    static let size = CGSize(width: 293, height: 485)
    @ObservedObject private var s = Store.shared
    @AppStorage("xp.picture") private var picture = "hill"
    @AppStorage("xp.personal") private var personal = ""
    @AppStorage("xp.compact") private var compact = false
    @AppStorage("xp.byName") private var byName = false
    @State private var collapsed = Set<String>()
    @State private var query = ""
    @State private var signedOut = false
    @FocusState private var focus: Field?

    init(signedOut: Bool = Store.shared.status == .offline) {
        _signedOut = State(initialValue: signedOut)
    }

    private enum Field { case personal, search, list }
    private var selected: Contact? { visibleContacts.first { $0.uin == s.selected } }
    private var groups: [XPGroup] { XPGroup.sections(s, query: query, byName: byName) }
    private var visibleContacts: [Contact] {
        groups.filter { !collapsed.contains($0.id) || !query.isEmpty }.flatMap(\.contacts)
    }
    private var sortItems: [RMItem] {
        [RMItem(title: "Sort by Status", checked: !byName) { byName = false },
         RMItem(title: "Sort by Name", checked: byName) { byName = true },
         RMItem(sep: true), RMItem(title: "Show Offline Contacts", checked: s.opts.showOffline) {
             s.opts.showOffline.toggle(); s.save()
         }]
    }
    private var menus: [(String, [RMItem])] {
        let contact = selected
        return [
            ("File", [RMItem(title: "Sign Out", enabled: !signedOut) { ICQ.setStatus(.offline); signedOut = true },
                      RMItem(title: "My Status", children: XP.statuses()),
                      RMItem(title: "View Message History", icon: "xp_mail") { ICQ.openArchive() },
                      RMItem(sep: true), RMItem(title: "Close") { WinMgr.shared.close("main") },
                      RMItem(title: "Exit") { ICQ.shutDown() }]),
            ("Contacts", [RMItem(title: "Add a Contact…", icon: "xp_add") { ICQ.openAdd() },
                          RMItem(title: "Search for a Contact…", icon: "xp_search") { ICQ.openFind() },
                          RMItem(title: "Sort Contacts by", children: sortItems),
                          RMItem(title: "Import from Messages…", enabled: s.bridgeEnabled) { ICQ.openMessagesImport() },
                          RMItem(title: "Import from WhatsApp…", enabled: s.waEnabled) { ICQ.openWAImport() },
                          RMItem(title: "Delete Contact…", enabled: contact != nil) { if let c = contact { ICQ.confirmDelete(c.uin) } }]),
            ("Actions", contact.map { XP.contactMenu($0) } ?? [
                RMItem(title: "Send an Instant Message…") { ICQ.openFind() },
                RMItem(title: "Recent Conversations") { ICQ.openActive() },
                RMItem(title: "Random Chat") { ICQ.randomChat() }
            ]),
            ("Tools", [RMItem(title: "Change Display Picture…", icon: "xp_photo") { XP.choosePicture($picture) },
                       RMItem(title: "Change Display Name…") { ICQ.openPrefs(0) },
                       RMItem(title: "Show My Details", checked: !compact) { compact.toggle() },
                       RMItem(title: "Sounds", checked: s.sounds) { s.sounds.toggle(); s.save() },
                       RMItem(sep: true), RMItem(title: "Options…") { ICQ.openPrefs(7) }]),
            ("Help", [RMItem(title: "Messenger Help") {
                notice("Double-click a contact or select one and press Enter. Change your status next to your name. Click the picture to change it. Your personal message and picture stay on this Mac.")
            }, RMItem(title: "About " + App.name) { ICQ.openAbout() }])
        ]
    }
    var body: some View {
        VStack(spacing: 0) {
            LunaMenuBar(menus: menus)
            if signedOut {
                XPSignIn(picture: picture) { st in
                    ICQ.setStatus(st); signedOut = false
                }
            } else {
                contacts
            }
        }.background(XP.rgb(0xe9effa))
            .onChange(of: s.status) { if $0 != .offline { signedOut = false } }
            .onChange(of: s.flash) { _ in ICQ.refreshTray() }
            .onAppear { if !signedOut { focus = .list } }
            .onChange(of: signedOut) { focus = $0 ? nil : .list }
    }

    private var contacts: some View {
        VStack(spacing: 0) {
            header
            HStack(alignment: .top, spacing: 0) {
                if s.opts.tabs { sidebar }
                VStack(spacing: 0) {
                    if s.status == .offline { infoBar }
                    actions
                    roster
                    if !compact { banner }
                    if s.opts.search { search }
                }
            }.background(XP.rgb(0xecf0fa))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                XPTool(compact ? "Show my details" : "Hide my details", action: { compact.toggle() }) {
                    Circle().fill(XP.glass).frame(width: 13, height: 13).overlay(Circle().stroke(XP.outline))
                        .overlay(XPArrow(up: !compact))
                }
                XPWordmark(full: !compact).scaleEffect(0.88, anchor: .leading)
                Spacer(minLength: 0)
                if compact { status }
            }.frame(height: 19)
            if !compact {
                HStack(spacing: 6) {
                    XPTool("Change display picture", action: { XP.choosePicture($picture) }) {
                        XPIcon(picture, 48).clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(XP.outline))
                            .shadow(color: XP.ink.opacity(0.2), radius: 1, x: 1, y: 1)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        status.frame(height: 17)
                        HStack(spacing: 1) {
                            TextField("<Type a personal message>", text: $personal)
                                .textFieldStyle(.plain).font(rf(11)).foregroundColor(XP.rgb(0x495670))
                                .focused($focus, equals: .personal).onSubmit { focus = .list }
                                .accessibilityLabel("Personal message, local only").help("Personal message, local only")
                            XPTool("Personal message", action: {
                                popRMenu([RMItem(title: "Edit Personal Message") { focus = .personal },
                                          RMItem(title: "Clear Personal Message", enabled: !personal.isEmpty) { personal = "" }])
                            }) { XPArrow() }
                        }.padding(.horizontal, 3).frame(height: 17).background(focus == .personal ? Color.white : .clear)
                        shortcuts
                    }
                }.padding(.horizontal, 2)
            }
        }.padding(.horizontal, 3).padding(.top, 1).padding(.bottom, 3)
            .background(XP.gradient([0xc3d1ea, 0xf7f9ff, 0xffffff, 0xe9eef9, 0xe0e7f6]))
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(XP.outline.opacity(0.7)))
    }

    private var shortcuts: some View {
        HStack(spacing: 6) {
            XPTool("Unread messages and history", action: {
                if let u = s.unread.first(where: { !$0.value.isEmpty })?.key { ICQ.openIncoming(u) }
                else { ICQ.openArchive() }
            }) {
                HStack(spacing: 3) {
                    XPIcon("mail", 14)
                    Text(s.unreadCount > 0 ? "Messages (\(s.unreadCount))" : "Messages")
                }
            }
            XPTool("Recent conversations", action: ICQ.openActive) {
                HStack(spacing: 3) { XPIcon("butterfly", 14); Text("Recent Chats") }
            }
            Spacer(minLength: 0)
        }.font(rf(11)).lineLimit(1).foregroundColor(XP.link).frame(height: 19)
            .background(XP.gradient([0xcdd9f0, 0xe4eaf6, 0xf5f8ff]))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var status: some View {
        XPTool("Change my status", action: { popRMenu(XP.statuses()) }) {
            HStack(spacing: 4) {
                Text(s.nick).font(rf(11, bold: true)).lineLimit(1)
                Text("(\(s.status.xpLabel))").font(rf(11)).foregroundColor(XP.rgb(0x4b5870)).lineLimit(1)
                XPArrow()
            }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            XPTool("My status", action: { popRMenu(XP.statuses()) }) { XPIcon(s.status.xpIcon, 25) }
                .frame(height: 31)
            tab("mail", "Message history") { ICQ.openArchive() }
            tab("messenger", "Recent conversations", action: ICQ.openActive)
            tab("photo", "Change display picture") { XP.choosePicture($picture) }
            tab("search", "Find messages", action: ICQ.openFind)
            tab("wink", "Random chat", action: ICQ.randomChat)
            tab("add", "Add a contact", action: ICQ.openAdd)
            Spacer(minLength: 0)
            XPTool("Messenger options", action: { ICQ.openPrefs(7) }) { XPIcon("butterfly", 17) }
                .padding(.bottom, 4)
        }.frame(width: 29).frame(maxHeight: .infinity)
            .background(LinearGradient(colors: [XP.rgb(0xffffff), XP.rgb(0xe4e9f4)], startPoint: .leading, endPoint: .trailing))
            .overlay(XP.outline.opacity(0.7).frame(width: 1), alignment: .trailing)
    }

    private func tab(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        XPTool(label, action: action) { XPIcon(icon, 22) }
            .frame(width: 27, height: 34)
            .background(XPSideTab().fill(XP.gradient([0xc3cfe8, 0xf5f8ff, 0xffffff, 0xc3cfe8])))
            .overlay(XPSideTab().stroke(XP.outline.opacity(0.82), lineWidth: 0.8).allowsHitTesting(false))
    }

    private var infoBar: some View {
        Button { ICQ.setStatus(.online) } label: {
            Text("You are offline. Click here to sign in.").underline().font(rf(11)).foregroundColor(XP.link)
                .padding(5).frame(maxWidth: .infinity, alignment: .leading).background(XP.rgb(0xffffdf))
        }.buttonStyle(.plain)
    }
    private var actions: some View {
        HStack(spacing: 1) {
            XPTool("Add a contact", action: ICQ.openAdd) {
                HStack(spacing: 3) { XPIcon("add", 15); Text("Add a Contact").font(rf(11)) }
            }
            Spacer()
            XPTool("Sort contacts", action: { popRMenu(sortItems) }) {
                HStack(spacing: 3) { XPIcon("messenger", 15); XPArrow() }
            }
        }.foregroundColor(XP.ink).padding(.horizontal, 3).frame(height: 21)
            .background(XP.gradient([0xdce4f6, 0xffffff]))
    }

    private var roster: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if groups.isEmpty {
                        Text(query.isEmpty ? "No contacts to display." : "No matching contacts.").foregroundColor(.hint).padding(10)
                    }
                    ForEach(groups) { group in
                        let open = !collapsed.contains(group.id) || !query.isEmpty
                        if !byName && query.isEmpty {
                            Button {
                                if group.contacts.contains(where: { $0.uin == s.selected }) { s.selected = nil }
                                if open { collapsed.insert(group.id) } else { collapsed.remove(group.id) }
                                focus = .list
                            } label: {
                                HStack(spacing: 6) {
                                    ZStack {
                                        XP.ink.frame(width: 5, height: 1)
                                        if !open { XP.ink.frame(width: 1, height: 5) }
                                    }.frame(width: 9, height: 9)
                                        .background(XP.glass).overlay(Rectangle().strokeBorder(XP.outline))
                                    Text("\(group.id) (\(group.contacts.count))").font(rf(11, bold: true))
                                    Spacer(minLength: 0)
                                }.foregroundColor(XP.rgb(0x142251)).padding(.leading, 6).frame(height: 18).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        if open { ForEach(group.contacts) { contact in XPContactRow(c: contact, indent: !byName && query.isEmpty) { focus = .list }.id(contact.uin) } }
                    }
                }.padding(.vertical, 2).frame(maxWidth: .infinity, alignment: .leading)
            }.background(Color.white).focusable().focused($focus, equals: .list).modifier(XPListFocus())
                .onMoveCommand { direction in
                    guard direction == .up || direction == .down else { return }
                    let list = visibleContacts
                    guard !list.isEmpty else { return }
                    let current = list.firstIndex { $0.uin == s.selected } ?? (direction == .down ? -1 : list.count)
                    let next = min(list.count - 1, max(0, current + (direction == .down ? 1 : -1)))
                    s.selected = list[next].uin; proxy.scrollTo(list[next].uin)
                }
                .background(Button("Open contact") {
                    if let c = visibleContacts.first(where: { $0.uin == s.selected }) { ICQ.openSession(c.uin) }
                }.keyboardShortcut(.return, modifiers: []).disabled(focus != .list).hidden())
        }
    }

    private var banner: some View {
        Button { ICQ.openAbout() } label: {
            ZStack(alignment: .leading) {
                XP.gradient([0xf6faff, 0xffffff, 0xffffff])
                XPIcon("messenger", 44).opacity(0.12).padding(.leading, 6)
                XPWordmark().frame(maxWidth: .infinity).padding(.bottom, 4)
                LinearGradient(colors: [XP.rgb(0xffeb73), XP.rgb(0xf5bd26), .white], startPoint: .leading, endPoint: .trailing)
                    .frame(height: 3).padding(.horizontal, 2).offset(y: 17)
            }.frame(width: 200, height: 50).overlay(Rectangle().strokeBorder(XP.outline.opacity(0.65)))
        }.buttonStyle(.plain).help("About " + App.name)
            .frame(maxWidth: .infinity).padding(.top, 5).padding(.bottom, 3)
            .overlay(XP.outline.opacity(0.25).frame(height: 1), alignment: .top)
    }
    private func openSearchResult() {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { focus = .search; return }
        if let c = visibleContacts.first { s.selected = c.uin; ICQ.openSession(c.uin) }
    }

    private var search: some View {
        HStack(spacing: 4) {
            HStack(spacing: 0) {
                TextField("Find a contact…", text: $query).textFieldStyle(.plain).font(rf(11))
                    .focused($focus, equals: .search).onSubmit(openSearchResult)
                    .onExitCommand { query = ""; focus = .list }
                if !query.isEmpty {
                    XPTool("Clear search", action: { query = ""; focus = .list }) { Text("×").font(rf(12, bold: true)) }
                }
            }.padding(.horizontal, 4).frame(height: 20).background(Color.white).overlay(Bevel(raised: false))
            PushBtn(label: "Search", action: openSearchResult).frame(width: 50, height: 20)
        }.padding(.horizontal, 4).padding(.bottom, 5).padding(.top, 2)
    }
}

/// Consecutive Messenger tabs share a curved seam.
private struct XPSideTab: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.minY - 5))
        path.addCurve(to: CGPoint(x: r.maxX, y: r.minY + 5),
                      control1: CGPoint(x: r.minX + 4, y: r.minY + 2),
                      control2: CGPoint(x: r.maxX - 6, y: r.minY - 4))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY + 5))
        path.addCurve(to: CGPoint(x: r.minX, y: r.maxY - 5),
                      control1: CGPoint(x: r.maxX - 6, y: r.maxY - 4),
                      control2: CGPoint(x: r.minX + 4, y: r.maxY + 2))
        path.closeSubpath()
        return path
    }
}

// Observe presence here as a recycled row may move to another section with the same contact ID.
private struct XPContactRow: View {
    @ObservedObject private var s = Store.shared
    let c: Contact
    let indent: Bool
    let select: () -> Void
    @State private var hovered = false

    var body: some View {
        let offline = c.isDemo && (s.status == .offline || !s.online.contains(c.uin))
        let pending = !(s.unread[c.uin] ?? []).isEmpty
        let sel = s.selected == c.uin
        return HStack(spacing: 3) {
            XPIcon(pending && s.flash ? "mail" : (offline ? "offline" : "online"), 14)
            Text(c.name).font(rf(11, bold: pending)).lineLimit(1)
            if offline { Text("(Offline)").font(rf(11)).foregroundColor(sel ? .white : XP.rgb(0x717682)).fixedSize() }
            if pending { Text("(\(s.unread[c.uin]?.count ?? 0))").font(rf(11, bold: true)) }
        }.padding(.horizontal, 2).frame(height: 16)
            .foregroundColor(sel ? .white : .black)
            .background(sel ? Luna.selection : (hovered ? XP.rgb(0xeaf2ff) : Color.clear))
            .padding(.leading, indent ? 18 : 5).frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .onTapGesture(count: 2) { ICQ.openSession(c.uin) }
            .simultaneousGesture(TapGesture().onEnded { s.selected = c.uin; select() })
            .overlay(RightClick { s.selected = c.uin; popRMenu(XP.contactMenu(c)) })
            .accessibilityElement(children: .combine).accessibilityAction { ICQ.openSession(c.uin) }
    }
}

private struct XPListFocus: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 14, *) { content.focusEffectDisabled() } else { content }
    }
}

struct XPSignIn: View {
    let picture: String
    let signIn: (Status) -> Void
    @ObservedObject private var s = Store.shared
    @AppStorage("xp.rememberStatus") private var remember = true
    @AppStorage("xp.savedStatus") private var saved = Status.online.rawValue
    @AppStorage("xp.automatic") private var automatic = true
    @AppStorage("xp.showSignInPicture") private var showPicture = true
    @State private var status = XP.initialStatus
    @State private var compact = false

    private func link(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).underline().foregroundColor(XP.rgb(0x15213c)) }.buttonStyle(.plain)
    }

    private var profile: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Local profile:")
            Button {
                popRMenu([RMItem(title: s.nick, checked: true) {},
                          RMItem(title: "Edit My Details…") { ICQ.openPrefs(0) }])
            } label: {
                HStack(spacing: 0) {
                    Text(s.nick).lineLimit(1).foregroundColor(.white).padding(.horizontal, 2)
                        .background(Luna.selection).padding(.leading, 3)
                    Spacer(minLength: 0)
                    XPArrow().frame(width: 19, height: 19).background(XP.glass)
                        .overlay(Rectangle().strokeBorder(XP.outline))
                }.frame(height: 21).background(Color.white).overlay(Rectangle().strokeBorder(Luna.fieldEdge))
            }.buttonStyle(.plain)
            Text("Password:").padding(.top, 6)
            Text("Not required on this Mac").foregroundColor(XP.rgb(0x566785))
                .padding(.leading, 4).frame(maxWidth: .infinity, minHeight: 21, alignment: .leading)
                .background(Color.white.opacity(0.13)).overlay(Rectangle().strokeBorder(XP.outline.opacity(0.8)))
            HStack(spacing: 4) {
                Text("Status:")
                XPTool("Choose your status", action: {
                    popRMenu(Status.allCases.filter { $0 != .offline }.map { st in
                        RMItem(title: st.xpLabel, icon: "xp_" + st.xpIcon, checked: st == status) { status = st }
                    })
                }) { HStack(spacing: 7) { Text(status.xpLabel); XPArrow() } }
            }.padding(.top, 3)
            VStack(alignment: .leading, spacing: 5) {
                RCheck(title: "Remember my status", on: $remember)
                RCheck(title: "Show my display picture", on: $showPicture)
                RCheck(title: "Sign me in automatically", on: $automatic)
            }.padding(.top, 8)
        }.frame(width: 183)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                XPTool("Toggle display picture", action: { compact.toggle() }) {
                    XPArrow(up: !compact).frame(width: 15, height: 15).background(Circle().fill(XP.glass))
                        .overlay(Circle().strokeBorder(XP.outline))
                }
                XPWordmark()
                Spacer()
            }.padding(.horizontal, 2).frame(height: 24)
            Spacer(minLength: 10)
            if !compact {
                XPIcon(showPicture ? picture : "avatar", 96).clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(XP.outline))
                    .shadow(color: XP.outline.opacity(0.35), radius: 2, x: 1, y: 1)
                    .padding(.bottom, 10)
            }
            profile
            RButton(title: "Sign In", isDefault: true, minWidth: 80) {
                saved = remember ? status.rawValue : Status.online.rawValue
                signIn(status)
                Sound.play("startup")
            }.keyboardShortcut(.defaultAction).padding(.top, 24)
            Spacer(minLength: 12)
            VStack(alignment: .leading, spacing: 6) {
                link("Sign-in help") { notice("This is an ICQuel profile on this Mac. Choose your status and click Sign In. No Microsoft account or password is needed.") }
                HStack {
                    link("Service settings") { ICQ.openPrefs(8) }
                    Spacer()
                    link("Edit my profile") { ICQ.openPrefs(0) }
                }
            }.padding(.horizontal, 25).padding(.bottom, 18)
            HStack(spacing: 4) {
                XPIcon("messenger", 16)
                Text(App.name + " · Local profile")
                Spacer()
            }.padding(.horizontal, 7).frame(height: 26).background(Color.white.opacity(0.7))
                .overlay(XP.outline.opacity(0.3).frame(height: 1), alignment: .top)
        }.font(rf(11)).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(alignment: .bottomTrailing) {
                XPIcon("messenger", 141).saturation(0.25).opacity(0.09).padding(.bottom, 20)
            }
            .background(XP.gradient([0xc2cfe7, 0xffffff, 0xe9effa, 0xd4def3, 0xcad7ef, 0xe5ebf7, 0xffffff]))
            .overlay(LunaTop(radius: 5).stroke(XP.outline.opacity(0.8)))
    }
}

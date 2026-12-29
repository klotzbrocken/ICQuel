import Combine
import SwiftUI
import AppKit

/// Keep a bounded snapshot while the user is reading earlier messages. This
/// also protects the scroll position when a capped history evicts its first row.
struct TranscriptWindow {
    private(set) var rows: [Msg]
    private(set) var atEnd = true
    private(set) var pending = false

    init(_ initial: [Msg]) { rows = initial }

    mutating func receive(_ history: [Msg]) {
        guard history.map(\.id) != rows.map(\.id) else { return }
        if atEnd || history.isEmpty { jump(to: history) }
        else { pending = true }
    }

    mutating func jump(to history: [Msg]) {
        rows = history
        atEnd = true
        pending = false
    }

    var latest: UUID? { rows.last?.id }

    mutating func scrolled(toEnd: Bool) { atEnd = toEnd }

    func canRead(latest id: UUID?, inVisibleWindow visible: Bool) -> Bool {
        visible && atEnd && !pending && id != nil && latest == id
    }
}

enum VisibleChat {
    static func isActive(_ id: String) -> Bool {
        guard !WinMgr.shared.closingAll, NSApp.isActive, let window = NSApp.keyWindow, window.identifier?.rawValue == id else { return false }
        return window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
    }

    static var changes: AnyPublisher<Notification, Never> {
        let center = NotificationCenter.default
        return Publishers.Merge3(center.publisher(for: NSWindow.didBecomeKeyNotification),
                                 center.publisher(for: NSWindow.didChangeOcclusionStateNotification),
                                 center.publisher(for: NSApplication.didBecomeActiveNotification)).eraseToAnyPublisher()
    }
}

private struct TranscriptEnd: PreferenceKey {
    static var defaultValue: CGFloat? { nil }
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = nextValue() ?? value }
}

/// Common transcript for Messenger, modern sessions and the message archive.
/// Measure the entire stack, including its off-screen rows. An end sentinel
/// alone would disappear once the lazy stack unloads that row.
struct Transcript<Content: View>: View {
    private let uin: String
    private let archive: Bool
    private let limit: Int
    private let content: ([Msg]) -> Content
    @ObservedObject private var s = Store.shared
    @State private var displayed: TranscriptWindow
    @State private var space = UUID()
    @State private var movingToEnd = true

    init(uin: String, archive: Bool = false, limit: Int = 500,
         @ViewBuilder content: @escaping ([Msg]) -> Content) {
        self.uin = uin
        self.archive = archive
        self.limit = limit
        self.content = content
        _displayed = State(initialValue: TranscriptWindow(Array((Store.shared.history[uin] ?? []).suffix(limit))))
    }

    private var current: [Msg] { Array((s.history[uin] ?? []).suffix(limit)) }

    private func markRead() {
        guard !archive, !movingToEnd, s.unread[uin] != nil,
              displayed.canRead(latest: s.history[uin]?.last?.id, inVisibleWindow: VisibleChat.isActive("sess" + uin)) else { return }
        s.unread[uin] = nil
        ICQ.refreshTray()
    }

    private func follow(_ reader: ScrollViewProxy) {
        movingToEnd = true
        let latest = displayed.latest
        DispatchQueue.main.async {
            guard latest == displayed.latest else { return }
            reader.scrollTo("end", anchor: .bottom)
            DispatchQueue.main.async {
                guard latest == displayed.latest else { return }
                movingToEnd = false
                markRead()
            }
        }
    }

    var body: some View {
        GeometryReader { frame in
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 0) {
                        content(displayed.rows)
                        Color.clear.frame(height: 1).id("end")
                    }
                    .background(GeometryReader { stack in
                        Color.clear.preference(key: TranscriptEnd.self, value: stack.frame(in: .named(space)).maxY)
                    })
                }
                .coordinateSpace(name: space)
                .onAppear { follow(reader) }
                // Include older rows: importing a backlog can insert entries
                // without changing the last message or the capped row count.
                .onChange(of: (s.history[uin] ?? []).suffix(limit).map(\.id)) { _ in
                    displayed.receive(current)
                    if !displayed.pending { follow(reader) }
                }
                .onPreferenceChange(TranscriptEnd.self) { y in
                    guard !movingToEnd, let y else { return }
                    let atEnd = y <= frame.size.height + 4
                    displayed.scrolled(toEnd: atEnd)
                    if atEnd && displayed.pending {
                        displayed.jump(to: current)
                        follow(reader)
                    } else if atEnd { markRead() }
                }
                .onReceive(VisibleChat.changes) { _ in markRead() }
                .overlay(alignment: .bottom) {
                    if displayed.pending {
                        Button("New messages ↓") {
                            displayed.jump(to: current)
                            follow(reader)
                        }.padding(.bottom, 6)
                    }
                }
            }
        }
    }
}

import SwiftUI

/// One local board for the Games button. No contact or transport is involved.
struct XPGames: View {
    static func open() {
        WinMgr.shared.open("xpGames", "Tic-Tac-Toe - Local", 266, 327) { XPGames() }
    }

    private enum Mark: String { case x = "X", o = "O" }
    private struct Board {
        static let lines = [[0, 1, 2], [3, 4, 5], [6, 7, 8],
                            [0, 3, 6], [1, 4, 7], [2, 5, 8],
                            [0, 4, 8], [2, 4, 6]]
        var cells = [Mark?](repeating: nil, count: 9)
        var turn: Mark = .x
        var winningLine: [Int]? {
            Self.lines.first { row in
                guard let mark = cells[row[0]] else { return false }
                return cells[row[1]] == mark && cells[row[2]] == mark
            }
        }
        var finished: Bool { winningLine != nil || !cells.contains(nil) }

        mutating func play(_ index: Int, againstMac: Bool) {
            guard !finished, cells[index] == nil else { return }
            cells[index] = turn
            turn = turn == .x ? .o : .x
            if againstMac, turn == .o, !finished, let reply = macMove() {
                cells[reply] = .o
                turn = .x
            }
        }

        // Take an immediate win, then block, then prefer the center and corners.
        func macMove() -> Int? {
            for mark in [Mark.o, Mark.x] {
                for row in Self.lines where row.filter({ cells[$0] == mark }).count == 2 {
                    if let space = row.first(where: { cells[$0] == nil }) { return space }
                }
            }
            return [4, 0, 2, 6, 8, 1, 3, 5, 7].first { cells[$0] == nil }
        }
    }

    @State private var board = Board()
    @State private var againstMac = true
    @State private var hover: Int?

    private var status: String {
        if let row = board.winningLine, let mark = board.cells[row[0]] {
            if againstMac { return mark == .x ? "You win!" : "Mac wins!" }
            return mark.rawValue + " wins!"
        }
        if board.finished { return "It's a draw!" }
        return againstMac ? "Your turn (X)" : board.turn.rawValue + "'s turn"
    }

    private func square(_ index: Int) -> some View {
        let mark = board.cells[index]
        let playable = mark == nil && !board.finished
        let won = board.winningLine?.contains(index) == true
        return Button {
            board.play(index, againstMac: againstMac)
        } label: {
            Text(mark?.rawValue ?? "")
                .font(rf(32, bold: true))
                .foregroundColor(mark == .o ? XP.rgb(0xc12419) : XP.rgb(0x144cb2))
                .frame(width: 57, height: 57)
                .background(won ? Luna.amber : (playable && hover == index ? Luna.glow : XP.glass))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(XP.outline))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!playable)
        .onHover { if $0 { hover = index } else if hover == index { hover = nil } }
        .accessibilityLabel("Row \(index / 3 + 1), column \(index % 3 + 1), \(mark?.rawValue ?? "empty")")
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 9) {
                XPToolbarIcon("games", 29)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tic-Tac-Toe").font(rf(14, bold: true)).foregroundColor(XP.link)
                    Text("Local game on this Mac").font(rf(11))
                }
                Spacer()
            }.padding(.horizontal, 12).frame(height: 44).background(XP.glass)
            HStack(spacing: 18) {
                RRadio(title: "Play Mac", on: againstMac) { if !againstMac { againstMac = true; board = Board() } }
                RRadio(title: "Two players", on: !againstMac) { if againstMac { againstMac = false; board = Board() } }
            }
            VStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { col in square(3 * row + col) }
                    }
                }
            }.padding(3).background(Color.white).overlay(Bevel(raised: false))
            Text(status).font(rf(12, bold: true)).foregroundColor(XP.link)
            HStack(spacing: 8) {
                RButton(title: "New Game") { board = Board() }
                RButton(title: "Close") { WinMgr.shared.close("xpGames") }.keyboardShortcut(.cancelAction)
            }.padding(.bottom, 8)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(XPBackdrop())
    }

    #if DEBUG
    static func selfTest() {
        for line in Board.lines {
            var board = Board()
            let other = (0..<9).filter { !line.contains($0) }
            for i in [line[0], other[0], line[1], other[1], line[2], other[2]] {
                board.play(i, againstMac: false)
            }
            SelfTest.check(board.winningLine == line && board.cells[other[2]] == nil, "local game stops on winning line \(line)")
        }
        var draw = Board()
        for i in [0, 1, 2, 4, 3, 5, 7, 6, 8] { draw.play(i, againstMac: false) }
        SelfTest.check(draw.finished && draw.winningLine == nil, "local game draw")
        var game = Board()
        for i in [0, 0, 1] { game.play(i, againstMac: true) }
        SelfTest.check(game.cells[4] == .o && game.cells[2] == .o && game.cells.compactMap({ $0 }).count == 4,
                       "Mac blocks a win and ignores duplicate moves")
        game.play(3, againstMac: true)
        SelfTest.check(game.winningLine == [2, 4, 6] && game.cells[6] == .o, "Mac takes an available win")
    }
    #endif
}

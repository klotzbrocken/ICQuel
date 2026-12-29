import SwiftUI

/// Small Messenger toolbar drawings. A common 32-unit grid keeps the bevels
/// and highlights proportional in the full toolbar and the smaller editor row.
struct XPToolbarIcon: View {
    let name: String
    let size: CGFloat
    init(_ name: String, _ size: CGFloat = 26) { self.name = name; self.size = size }

    private enum Glyph: String {
        case invite, file, video, voice, activities, games, gift, block, pen, sound
    }

    var body: some View {
        if let glyph = Glyph(rawValue: name) {
            Canvas { ctx, frame in
                ctx.scaleBy(x: frame.width / 32, y: frame.height / 32)
                let art = Art(ctx: ctx)
                switch glyph {
                case .invite: art.invite()
                case .file: art.files()
                case .video: art.image("video", 1, 2, 29)
                case .voice: art.microphone()
                case .activities: art.activities()
                case .games: art.games()
                case .gift: art.gift()
                case .block: art.block()
                case .pen: art.pen()
                case .sound: art.sound()
                }
            }
            .frame(width: size, height: size)
            .shadow(color: XP.rgb(0x263953).opacity(0.35), radius: size / 28, x: size / 26, y: size / 20)
            .accessibilityHidden(true)
        } else {
            XPIcon(name, size)
        }
    }

    private struct Art {
        let ctx: GraphicsContext
        let silver = [0xffffff, 0x94a9c5, 0xf2f6ff, 0x687795, 0x485877]
        let paper = [0xffffff, 0xf9fcff, 0xc3cfdf]
        let blue = [0xe3fbff, 0x71c8fc, 0x2167c3, 0x123775]

        func image(_ name: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat) {
            ctx.draw(Image(nsImage: pic("xp_" + name)), in: CGRect(x: x, y: y, width: size, height: size))
        }
        func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h))
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 1) -> Path {
            Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
        }
        func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
            var path = Path()
            path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
            return path
        }
        func coat(_ path: Path, _ colors: [Int], _ edge: Int = 0x404f70, _ width: CGFloat = 1.15) {
            let bounds = path.boundingRect
            let gradient = Gradient(colors: colors.map(XP.rgb))
            ctx.fill(path, with: .linearGradient(gradient, startPoint: CGPoint(x: bounds.minX, y: bounds.minY),
                                                 endPoint: CGPoint(x: bounds.maxX, y: bounds.maxY)))
            ctx.stroke(path, with: .color(XP.rgb(edge)), style: StrokeStyle(lineWidth: width, lineJoin: .round))
        }
        func fill(_ shape: Path, _ color: Int) { ctx.fill(shape, with: .color(XP.rgb(color))) }

        func invite() {
            image("online", 0, 6, 24)
            coat(box(16, 2, 15, 11, 4), paper, 0x677391)
            fill(polygon([(20, 12), (24, 12), (18, 17)]), 0x8e9db5)
            fill(box(22, 4, 3, 7), 0x2679a1)
            fill(box(20, 6, 7, 3), 0x2679a1)
        }

        func files() {
            coat(polygon([(3, 10), (20, 2), (28, 19), (11, 27)]), silver)
            coat(polygon([(9, 3), (30, 7), (27, 24), (6, 20)]), paper)
            coat(box(2, 10, 22, 17), paper)
            coat(box(4, 12, 18, 12, 0), blue, 0x5478a1, 0.75)
            fill(oval(6, 13, 4, 4), 0xffef91)
            fill(polygon([(4, 22), (9, 17), (13, 20), (17, 15), (22, 19), (22, 24), (4, 24)]), 0x61ae43)
            coat(polygon([(12, 21), (22, 21), (22, 16), (31, 23), (22, 30), (22, 26), (12, 26)]),
                 [0xf8ffbb, 0x95ec45, 0x46aa17, 0x26690c], 0x276115)
        }

        func microphone() {
            coat(oval(5, 23, 22, 7), silver)
            coat(box(14, 17, 4, 10), silver)
            var fork = Path()
            fork.move(to: CGPoint(x: 6, y: 11))
            fork.addCurve(to: CGPoint(x: 26, y: 11), control1: CGPoint(x: 6, y: 26), control2: CGPoint(x: 26, y: 26))
            ctx.stroke(fork, with: .color(XP.rgb(0x34446a)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            ctx.stroke(fork, with: .color(.white), lineWidth: 1)
            coat(box(9, 1, 14, 17, 7), silver)
            for i in 0..<4 { fill(box(10, CGFloat(i * 2 + 5), 7, 1), 0x38435c) }
            fill(oval(12, 2, 5, 2), 0xffffff)
        }

        func activities() {
            // Three little glass blocks with a lit top and a shaded side.
            func block(_ x: CGFloat, _ y: CGFloat, _ edge: Int, _ colors: [Int]) {
                coat(polygon([(x, y + 3), (x + 7, y), (x + 12, y + 3), (x + 5, y + 6)]),
                     [0xffffff, colors[1]], edge, 0.85)
                coat(polygon([(x, y + 3), (x + 5, y + 6), (x + 5, y + 19), (x, y + 16)]),
                     [colors[1], edge], edge, 0.85)
                coat(polygon([(x + 5, y + 6), (x + 12, y + 3), (x + 12, y + 16), (x + 5, y + 19)]),
                     colors, edge, 0.85)
                fill(box(x + 6, y + 6, 1, 9), 0xc2eeff)
            }
            block(10, 1, 0x273c83, blue)
            block(18, 6, 0x452a83, [0xf0cdff, 0xaf75f0, 0x5e26ac])
            block(2, 9, 0x1e526e, [0xcdfffa, 0x3eded0, 0x13798c])
        }

        func games() {
            coat(polygon([(2, 8), (17, 3), (24, 24), (9, 29)]), paper, 0x8e6438)
            fill(polygon([(4, 10), (6, 6), (10, 9), (8, 13)]), 0xcc2516)
            fill(polygon([(9, 22), (11, 18), (15, 21), (13, 25)]), 0xcc2516)
            coat(polygon([(14, 2), (30, 7), (23, 30), (7, 25)]), paper, 0x5c6881)
            var spade = Path()
            spade.move(to: CGPoint(x: 21, y: 8))
            spade.addCurve(to: CGPoint(x: 17, y: 18), control1: CGPoint(x: 6, y: 13), control2: CGPoint(x: 11, y: 22))
            spade.addCurve(to: CGPoint(x: 21, y: 8), control1: CGPoint(x: 22, y: 25), control2: CGPoint(x: 27, y: 19))
            fill(spade, 0x10162b)
            fill(polygon([(18, 16), (19, 23), (13, 21)]), 0x10162b)
            fill(oval(15, 5, 2, 3), 0x10162b)
            fill(oval(21, 24, 2, 3), 0x10162b)
        }

        func gift() {
            coat(box(4, 12, 24, 17, 2), blue)
            coat(box(2, 9, 28, 6, 2), [0xffffff, 0xbdeaff, 0x447ae0])
            let ribbon = [0xffe6bb, 0xff5348, 0xb91820]
            coat(box(13, 9, 6, 20), ribbon, 0x92292e)
            for x in [CGFloat(5), 16] {
                coat(oval(x, 2, 11, 8), ribbon, 0x92292e)
                fill(oval(x + 3, 5, 5, 3), 0x9b1928)
            }
            coat(oval(13, 6, 6, 5), ribbon, 0x92292e)
        }

        func block() {
            coat(oval(2, 2, 28, 28), paper)
            let red = [0xffae6c, 0xe94b37, 0xc01517]
            coat(oval(5, 5, 22, 22), red, 0x9e2222)
            fill(oval(9, 9, 14, 14), 0xfffdfe)
            coat(polygon([(7, 10), (10, 7), (25, 22), (22, 25)]), red, 0xb72d20, 0.8)
        }

        func pen() {
            coat(oval(2, 2, 28, 28), paper)
            coat(polygon([(7, 25), (10, 17), (15, 22)]), silver)
            coat(polygon([(10, 17), (21, 6), (26, 11), (15, 22)]), blue)
            fill(polygon([(12, 17), (21, 8), (22, 9), (13, 18)]), 0xdeefff)
        }

        func sound() {
            coat(box(2, 11, 11, 11), silver)
            coat(polygon([(9, 11), (18, 4), (18, 28), (9, 22)]), silver)
            for radius in [CGFloat(6), 11] {
                var wave = Path()
                wave.addArc(center: CGPoint(x: 18, y: 16), radius: radius, startAngle: .degrees(-48),
                            endAngle: .degrees(48), clockwise: false)
                ctx.stroke(wave, with: .color(XP.link), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
        }
    }
}

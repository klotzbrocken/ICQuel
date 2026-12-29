import AppKit
import SwiftUI

/// A drawing stays with its draft. The preview and PNG use the same paths.
struct XPInk {
    fileprivate enum Pen: String, CaseIterable {
        case blue = "Blue", black = "Black", red = "Red", green = "Green"
        var color: CGColor {
            switch self {
            case .blue: return CGColor(red: 0.06, green: 0.19, blue: 0.65, alpha: 1)
            case .black: return CGColor(red: 0, green: 0, blue: 0, alpha: 1)
            case .red: return CGColor(red: 0.80, green: 0.08, blue: 0.08, alpha: 1)
            case .green: return CGColor(red: 0.00, green: 0.46, blue: 0.15, alpha: 1)
            }
        }
    }

    private struct Stroke {
        let pen: Pen
        let width: CGFloat
        var points: [CGPoint]
    }

    private var strokes: [Stroke] = []
    private var page: CGSize = .zero

    static func hasInk(_ draft: Delivery) -> Bool { !draft.ink.strokes.isEmpty }

    fileprivate mutating func undo() {
        _ = strokes.popLast()
        if strokes.isEmpty { page = .zero }
    }

    /// Keep the handwriting proportional if pictures are hidden or the window resizes.
    private func scale(in size: CGSize) -> CGFloat {
        min(1, size.width / max(1, page.width), size.height / max(1, page.height))
    }

    fileprivate mutating func draw(_ point: CGPoint, in size: CGSize, pen: Pen, width: CGFloat, start: Bool) {
        guard size.width > 0, size.height > 0 else { return }
        let factor = scale(in: size)
        page = CGSize(width: max(page.width, size.width / factor), height: max(page.height, size.height / factor))
        let p = CGPoint(x: max(0, min(point.x, size.width)) / factor,
                        y: max(0, min(point.y, size.height)) / factor)
        if start || strokes.isEmpty {
            strokes.append(Stroke(pen: pen, width: width / factor, points: [p]))
        } else if strokes.last?.points.last != p {
            strokes[strokes.count - 1].points.append(p)
        }
    }

    fileprivate func paint(_ context: CGContext, in size: CGSize) {
        let factor = scale(in: size)
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: factor, y: factor)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for stroke in strokes {
            guard let first = stroke.points.first else { continue }
            if stroke.points.count == 1 {
                context.setFillColor(stroke.pen.color)
                let radius = stroke.width / 2
                context.fillEllipse(in: CGRect(x: first.x - radius, y: first.y - radius,
                                               width: stroke.width, height: stroke.width))
                continue
            }
            context.setStrokeColor(stroke.pen.color)
            context.setLineWidth(stroke.width)
            context.beginPath()
            context.move(to: first)
            var previous = first
            for point in stroke.points.dropFirst() {
                let middle = CGPoint(x: (previous.x + point.x) / 2, y: (previous.y + point.y) / 2)
                context.addQuadCurve(to: middle, control: previous)
                previous = point
            }
            context.addLine(to: previous)
            context.strokePath()
        }
    }

    private func png() -> Data? {
        guard !strokes.isEmpty, page.width > 0, page.height > 0 else { return nil }
        let density = min(2, 4096 / max(page.width, page.height))
        let w = Int(ceil(page.width * density)), h = Int(ceil(page.height * density))
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        context.translateBy(x: 0, y: CGFloat(h))
        context.scaleBy(x: density, y: -density)
        paint(context, in: page)
        guard let image = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    /// Queue synchronously before Delivery snapshots the editor. After this
    /// step an offline retry uses the queued file and never exports a duplicate.
    static func attach(_ draft: Delivery) -> Bool {
        guard !draft.sending else { return false }
        guard hasInk(draft) else { return true }
        return attach(draft, directory: Attach.outDir)
    }

    private static func attach(_ draft: Delivery, directory: URL) -> Bool {
        guard let id = draft.attachmentTarget else {
            draft.error = "Contact missing, changed or ambiguous."
            return false
        }
        guard let data = draft.ink.png() else {
            draft.error = "Could not render your handwriting. Your drawing is still here."
            return false
        }
        let url = directory.appendingPathComponent("Handwriting-\(UUID().uuidString).png", isDirectory: false)
        do {
            try data.write(to: url, options: .atomic)
            Store.shared.attachments[id, default: []].append(url)
            draft.ink = XPInk()
            draft.error = nil
            return true
        } catch {
            draft.error = "Could not save your handwriting. \(error.localizedDescription)"
            return false
        }
    }
}

struct XPInkPad: View {
    @ObservedObject var draft: Delivery
    @State private var pen = XPInk.Pen.blue
    @State private var width: CGFloat = 2
    @State private var drawing = false

    private var palette: some View {
        VStack(spacing: 4) {
            HStack(spacing: 1) {
                ForEach(XPInk.Pen.allCases, id: \.rawValue) { color in
                    Button { pen = color } label: {
                        Rectangle().fill(Color(cgColor: color.color)).frame(width: 10, height: 10)
                            .padding(2).overlay(Rectangle().strokeBorder(pen == color ? XP.ink : .clear))
                    }.buttonStyle(.plain).help(color.rawValue).accessibilityLabel(color.rawValue)
                }
            }
            HStack(spacing: 2) {
                ForEach([CGFloat(1), 2, 4], id: \.self) { weight in
                    Button { width = weight } label: {
                        Capsule().fill(Color(cgColor: pen.color)).frame(width: 13, height: weight)
                            .frame(width: 18, height: 14).contentShape(Rectangle())
                            .overlay(Rectangle().strokeBorder(width == weight ? XP.outline : .clear))
                    }.buttonStyle(.plain).help("Pen width \(Int(weight))").accessibilityLabel("Pen width \(Int(weight))")
                }
            }
            HStack(spacing: 5) {
                Button("Undo") { draft.ink.undo() }
                Button("Clear") { draft.ink = XPInk() }
            }.font(rf(10)).buttonStyle(.plain).foregroundColor(XP.link).disabled(!XPInk.hasInk(draft))
        }.frame(width: 67).frame(maxHeight: .infinity).background(XP.glass)
            .overlay(XP.outline.frame(width: 1), alignment: .trailing)
    }

    var body: some View {
        HStack(spacing: 0) {
            palette
            GeometryReader { geo in
                Canvas { [ink = draft.ink] context, size in
                    context.withCGContext { ink.paint($0, in: size) }
                }
                .background(Color.white).contentShape(Rectangle()).clipped()
                .accessibilityLabel("Handwriting pad")
                .help("Drag to draw. Send attaches the drawing as a PNG.")
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        guard !draft.sending else { return }
                        draft.ink.draw(value.location, in: geo.size, pen: pen, width: width, start: !drawing)
                        drawing = true
                    }.onEnded { _ in drawing = false })
            }
        }.disabled(draft.sending)
    }
}

#if DEBUG
extension XPInk {
    static var example: Self {
        var ink = Self()
        let strokes = [[(12, 8), (10, 41)], [(30, 8), (28, 41)], [(11, 25), (29, 23)],
                       [(42, 19), (40, 37), (44, 40)], [(43, 10)], [(58, 9), (56, 31)], [(55, 39)]]
        for stroke in strokes {
            for (i, p) in stroke.enumerated() {
                ink.draw(CGPoint(x: p.0, y: p.1), in: CGSize(width: 110, height: 45),
                         pen: .blue, width: 2, start: i == 0)
            }
        }
        return ink
    }

    static func selfTest() {
        guard Persist.testMode else { SelfTest.check(false, "Handwriting needs an isolated profile"); return }
        let store = Store.shared
        let contact = Contact(name: "Ink test", uin: UUID().uuidString)
        let id = contact.uin
        store.contacts.append(contact)
        let draft = Delivery.forContact(id)
        defer {
            for file in store.attachments[id] ?? [] where file.path.hasPrefix(Persist.dir.path + "/") {
                try? FileManager.default.removeItem(at: file)
            }
            draft.cancel()
            Delivery.discard(id)
            store.contacts.removeAll { $0.uin == id }
        }
        let size = CGSize(width: 120, height: 60)
        func dot() {
            draft.ink.draw(CGPoint(x: 60, y: 30), in: size, pen: .blue, width: 4, start: true)
        }
        SelfTest.check(!hasInk(draft) && attach(draft) && store.attachments[id] == nil, "Empty handwriting creates no file")
        dot()
        draft.ink.draw(CGPoint(x: 15, y: 8), in: size, pen: .red, width: 2, start: true)
        draft.ink.draw(CGPoint(x: 112, y: 8), in: size, pen: .red, width: 2, start: false)
        SelfTest.check(Delivery.forContact(id).ink.strokes.count == 2, "Two strokes survive reopening")
        draft.ink.undo()
        SelfTest.check(draft.ink.strokes.count == 1 && draft.ink.strokes[0].pen == .blue, "Undo keeps the earlier stroke")
        let exported = attach(draft)
        SelfTest.check(exported && !hasInk(draft) && draft.canSend, "PNG queued synchronously for the send button")
        guard let first = store.attachments[id]?.first, let data = try? Data(contentsOf: first),
              let image = NSBitmapImageRep(data: data) else {
            SelfTest.check(false, "Handwritten PNG is readable")
            return
        }
        let center = image.colorAt(x: 120, y: 60)?.usingColorSpace(.deviceRGB)
        SelfTest.check(data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) && image.pixelsWide == 240 &&
                       image.pixelsHigh == 120 && (center?.blueComponent ?? 0) > (center?.redComponent ?? 1),
                       "Handwriting exports a real two-scale PNG with visible blue ink")
        SelfTest.check(attach(draft) && store.attachments[id] == [first], "Retry reuses the attachment")
        dot()
        // A regular file cannot act as the destination directory.
        let failed = !attach(draft, directory: first)
        SelfTest.check(failed && hasInk(draft) && draft.error != nil && store.attachments[id] == [first],
                       "A write failure preserves the drawing and earlier attachments")
        SelfTest.check(attach(draft) && store.attachments[id]?.count == 2 && store.attachments[id]?.last != first,
                       "New drawings have distinct paths")
        dot()
        let files = store.attachments[id] ?? []
        draft.cancel()
        SelfTest.check(!hasInk(draft) && !draft.canSend, "Cancel clears handwriting and attachments")
        for file in files where file.path.hasPrefix(Persist.dir.path + "/") { try? FileManager.default.removeItem(at: file) }
    }
}
#endif

// Draws the Desk Buddy app icon and writes it as a 1024x1024 PNG.
//
//   swift Tools/icon.swift out.png
//   swift Tools/icon.swift out.png small    (the same picture with heavier strokes and less detail,
//                                            for the 16 and 32 px sizes)
//
// Everything is drawn in code (CoreGraphics only), so the icon can be regenerated at any time.
// Tools/make-icon.sh turns the PNGs into Resources/AppIcon.icns.

import Foundation
import CoreGraphics
import ImageIO

typealias P = CGPoint
func + (a: P, b: P) -> P { P(x: a.x + b.x, y: a.y + b.y) }
func - (a: P, b: P) -> P { P(x: a.x - b.x, y: a.y - b.y) }
func * (a: P, k: CGFloat) -> P { P(x: a.x * k, y: a.y * k) }
func lerp(_ a: P, _ b: P, _ t: CGFloat) -> P { a + (b - a) * t }
extension CGPoint {
    var len: CGFloat { (x * x + y * y).squareRoot() }
    var unit: P { let l = len; return l < 0.0001 ? P(x: 0, y: -1) : P(x: x / l, y: y / l) }
}

func hex(_ s: String, _ alpha: CGFloat = 1) -> CGColor {
    let v = UInt32(s, radix: 16) ?? 0
    return CGColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                   blue: CGFloat(v & 255) / 255, alpha: alpha)
}

// the app's colours
let PAPER = hex("fffaf0")
let TAPE = hex("f4bd22")
let INK = hex("15211f")        // Stick
let STICK_FAR = hex("4a625c")
let TWIG = hex("2a3c96")       // Twig
let BALL = hex("e2572e")

let SIZE: CGFloat = 1024

/// The rendition for tiny sizes: heavier strokes, solid heads, no faces, no text lines in the window.
let SMALL = CommandLine.arguments.dropFirst(2).first == "small"
let BOLD: CGFloat = SMALL ? 1.4 : 1

// MARK: figures

/// Sizes of a figure, in icon pixels. Much chunkier than in the app so they survive being shrunk to 32 px.
enum Dim {
    static let headR: CGFloat = 39
    static let torso: CGFloat = 78
    static let upper: CGFloat = 59
    static let fore: CGFloat = 55
    static let thigh: CGFloat = 62
    static let shin: CGFloat = 58
    static let limb: CGFloat = 32 * BOLD     // stroke width of arms and legs
    static let body: CGFloat = 35 * BOLD     // stroke width of the torso
    static let ring: CGFloat = 24 * BOLD     // stroke width of the head's outline
    static let halo: CGFloat = 22            // extra width of the pale outline round the ink
}

/// Two-bone reach, as in Sources/Skeleton.swift: where the middle joint and the end go when a limb
/// rooted at `a` reaches for `t`. `bend` (+1 or -1) picks which side the joint bows out to.
func ik(_ a: P, _ t: P, _ l1: CGFloat, _ l2: CGFloat, _ bend: CGFloat) -> (P, P) {
    var d = t - a
    var L = d.len
    if L < 0.001 { d = P(x: 0, y: 1); L = 1 }
    let dist = min(L, l1 + l2 - 0.01)
    let u = P(x: d.x / L, y: d.y / L)
    let along = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
    let h = max(0, l1 * l1 - along * along).squareRoot()
    let n = P(x: -u.y, y: u.x)
    return (a + u * along + n * (h * bend), a + u * dist)
}

struct Figure {
    var hip: P
    var neck: P
    var hands: [P]                       // where each hand reaches for
    var feet: [P]
    var armBend: [CGFloat] = [1, -1]
    var legBend: [CGFloat] = [1, -1]
    var toes: [P] = [.zero, .zero]       // a little foot, as an offset from the ankle
    var ink: CGColor
    var far: CGColor? = nil              // colour of the far arm and leg (index 1); the ink if nil
    var tuft = false
    var gaze = P.zero                    // which way the face is turned, -1...1
    var mouthOpen = false
    var armsBehindHead = false           // seen from the front, hanging: both arms go up behind the head
    var armScale: CGFloat = 1
}

func draw(_ g: Figure, _ c: CGContext) {
    c.saveGState()
    c.setLineCap(.round)
    c.setLineJoin(.round)

    let up = (g.neck - g.hip).unit
    let side = P(x: -up.y, y: up.x)
    let head = g.neck + up * (Dim.headR + 2)
    let sh = lerp(g.neck, g.hip, 0.1)
    var elbow = [P](), hand = [P](), knee = [P](), foot = [P]()
    for k in 0..<2 {
        let (e, h) = ik(sh, g.hands[k], Dim.upper * g.armScale, Dim.fore * g.armScale, g.armBend[k])
        elbow.append(e); hand.append(h)
        let (kn, ft) = ik(g.hip, g.feet[k], Dim.thigh, Dim.shin, g.legBend[k])
        knee.append(kn); foot.append(ft)
    }

    func line(_ pts: [P], _ w: CGFloat, _ col: CGColor) {
        c.setStrokeColor(col); c.setLineWidth(w)
        c.beginPath(); c.move(to: pts[0]); for p in pts.dropFirst() { c.addLine(to: p) }; c.strokePath()
    }
    // a limb with a softly rounded middle joint
    func limb(_ a: P, _ b: P, _ e: P, _ w: CGFloat, _ col: CGColor) {
        let r: CGFloat = 0.3
        let p = lerp(b, a, r), q = lerp(b, e, r)
        c.setStrokeColor(col); c.setLineWidth(w)
        c.beginPath(); c.move(to: a); c.addLine(to: p); c.addQuadCurve(to: q, control: b); c.addLine(to: e); c.strokePath()
    }
    func dot(_ p: P, _ r: CGFloat, _ col: CGColor) {
        c.setFillColor(col); c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
    }
    func arm(_ k: Int, _ extra: CGFloat, _ col: CGColor) {
        limb(sh, elbow[k], hand[k], Dim.limb + extra, col)
        dot(hand[k], Dim.limb * 0.62 + extra / 2, col)
    }
    func leg(_ k: Int, _ extra: CGFloat, _ col: CGColor) {
        limb(g.hip, knee[k], foot[k], Dim.limb + extra, col)
        if g.toes[k] != .zero { line([foot[k], foot[k] + g.toes[k]], Dim.limb + extra, col) }
    }
    func tuft(_ extra: CGFloat, _ col: CGColor) {
        guard g.tuft else { return }
        let top = head + up * (Dim.headR - 2)
        for a: CGFloat in [-0.6, 0, 0.6] {
            let d = P(x: up.x * cos(a) - up.y * sin(a), y: up.x * sin(a) + up.y * cos(a))
            line([top, top + d * 26], 17 + extra, col)
        }
    }

    // the pale "paper" outline, so the ink stands clear of whatever is behind it
    for k in 0..<2 { arm(k, Dim.halo, PAPER); leg(k, Dim.halo, PAPER) }
    line([g.hip, g.neck], Dim.body + Dim.halo, PAPER)
    dot(head, Dim.headR + (Dim.ring + Dim.halo) / 2, PAPER)

    // the ink: far limbs, body, near leg, head, near arm
    let far = g.far ?? g.ink
    arm(1, 0, far)
    leg(1, 0, far)
    if g.armsBehindHead { arm(0, 0, g.ink) }
    line([g.hip, g.neck], Dim.body, g.ink)
    leg(0, 0, g.ink)
    tuft(0, g.ink)
    dot(head, Dim.headR, SMALL ? g.ink : PAPER)
    c.setStrokeColor(g.ink); c.setLineWidth(Dim.ring)
    c.strokeEllipse(in: CGRect(x: head.x - Dim.headR, y: head.y - Dim.headR, width: 2 * Dim.headR, height: 2 * Dim.headR))

    // the face: two eyes and a mouth
    if !SMALL {
        let eyeC = head + up * 5 + side * (g.gaze.x * 7) - up * (g.gaze.y * 5)
        for i: CGFloat in [-1, 1] { dot(eyeC + side * (i * 12), 7.5, g.ink) }
        let m = head - up * 16 + side * (g.gaze.x * 6)
        if g.mouthOpen { dot(m, 7.5, g.ink) } else { line([m - side * 7, m + side * 7], 7, g.ink) }
    }

    if !g.armsBehindHead { arm(0, 0, g.ink) }
    c.restoreGState()
}

// MARK: the window

func drawWindow(_ r: CGRect, _ c: CGContext) {
    let stroke: CGFloat = 28
    let radius: CGFloat = 36
    let bar: CGFloat = 70
    let path = CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)

    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -14), blur: 26, color: hex("5b4a1e", 0.35))
    c.setFillColor(hex("fffefb")); c.addPath(path); c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(path); c.clip()
    c.setFillColor(TAPE)
    c.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: bar))
    c.setFillColor(INK)
    c.fill(CGRect(x: r.minX, y: r.minY + bar - 10, width: r.width, height: 20))
    c.restoreGState()

    // a line of "content"
    if !SMALL {
        let y = r.minY + bar + 54
        c.setLineCap(.round)
        c.setStrokeColor(hex("15211f", 0.13)); c.setLineWidth(20)
        c.beginPath(); c.move(to: P(x: r.minX + 52, y: y)); c.addLine(to: P(x: r.minX + 52 + r.width * 0.62, y: y)); c.strokePath()
    }

    c.setStrokeColor(INK); c.setLineWidth(stroke); c.setLineJoin(.round)
    c.addPath(path); c.strokePath()

    // the three buttons
    for k in 0..<3 {
        let p = P(x: r.minX + 56 + CGFloat(k) * 46, y: r.minY + bar / 2 + 1)
        c.setFillColor(k == 0 ? BALL : INK)
        c.fillEllipse(in: CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28))
    }
}

// MARK: the icon

func drawTile(_ c: CGContext) {
    // the standard macOS shape: an 824 pt rounded square on a 1024 pt canvas, with a soft shadow below
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: hex("000000", 0.3))
    c.setFillColor(PAPER); c.addPath(path); c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(path); c.clip()
    let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                          colors: [hex("fffaf0"), hex("f6e8c9")] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(grad, start: P(x: 0, y: tile.minY), end: P(x: 0, y: tile.maxY), options: [])
    c.restoreGState()
}

func drawIcon(_ c: CGContext) {
    drawTile(c)
    let win = CGRect(x: 180, y: 346, width: 560, height: 178)
    drawWindow(win, c)

    // Stick sits on the end of the window's top edge, legs over the side, and waves
    let seat = win.minY - 14 - Dim.limb / 2        // 14 is half the window's outline
    let hip = P(x: win.maxX - 26, y: seat)
    draw(Figure(hip: hip, neck: P(x: hip.x - 8, y: seat - Dim.torso),
                hands: [P(x: hip.x + 76, y: seat - 128), P(x: hip.x - 98, y: seat - 2)],
                feet: [P(x: win.maxX + 38, y: seat + 64), P(x: win.maxX + 74, y: seat + 44)],
                armBend: [1, 1], legBend: [-1, -1],
                toes: [P(x: 20, y: 2), P(x: 19, y: -7)],
                ink: INK, far: STICK_FAR, gaze: P(x: 0.55, y: 0)), c)

    // Twig hangs from its bottom edge by both hands, swinging
    let tx: CGFloat = 338, bar = win.maxY
    let neck = P(x: tx + 1, y: bar + 132)
    let thip = neck + P(x: 10, y: 77)
    draw(Figure(hip: thip, neck: neck,
                hands: [P(x: tx - 54, y: bar), P(x: tx + 56, y: bar)],
                feet: [P(x: thip.x - 12, y: thip.y + 114), P(x: thip.x + 64, y: thip.y + 68)],
                armBend: [-1, 1], legBend: [-1, -1],
                toes: [P(x: 16, y: 6), P(x: 18, y: 6)],
                ink: TWIG, tuft: true, gaze: P(x: 0.6, y: 0.5), mouthOpen: true,
                armsBehindHead: true, armScale: 1.42), c)
}

// MARK: main

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write("usage: icon <out.png> [small]\n".data(using: .utf8)!)
    exit(2)
}
let px = Int(SIZE)
guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    FileHandle.standardError.write("icon: could not make a bitmap\n".data(using: .utf8)!)
    exit(1)
}
// draw with y running down the page
ctx.translateBy(x: 0, y: SIZE)
ctx.scaleBy(x: 1, y: -1)
drawIcon(ctx)

let url = URL(fileURLWithPath: args[1])
guard let image = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
    FileHandle.standardError.write("icon: could not write \(args[1])\n".data(using: .utf8)!)
    exit(1)
}
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else {
    FileHandle.standardError.write("icon: could not write \(args[1])\n".data(using: .utf8)!)
    exit(1)
}

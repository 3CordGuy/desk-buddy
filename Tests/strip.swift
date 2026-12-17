// Film strips of the physics: picked up and swung, thrown, a parachute, a stagger, a heap and getting up.
// Each cell follows him, so you see the pose rather than the path.
//   swiftc -swift-version 5 -parse-as-library Sources/Geometry.swift Sources/World.swift Sources/Persona.swift \
//     Sources/Skeleton.swift Sources/Ragdoll.swift Sources/Buddy.swift Tests/strip.swift -o /tmp/strip && /tmp/strip out.png
import AppKit

@MainActor func run() {
    let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169), floor = CGRect(x: 0, y: 39, width: 1800, height: 1081)
    let world = World()
    world.fake(screens: [screen], floors: [floor], wins: [])
    Buddy.speech = false
    let k: CGFloat = 3, cw: CGFloat = 80, ch: CGFloat = 125, cols = 14, rows = 6
    let c = CGContext(data: nil, width: Int(cw * CGFloat(cols) * k), height: Int(ch * CGFloat(rows) * k), bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: ch * CGFloat(rows) * k); c.scaleBy(x: k, y: -k)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    let dt: CGFloat = 1 / 60, off = P(x: -5000, y: -5000)

    var row = 0, col = 0
    func begin(dark: Bool) {
        c.setFillColor(hex(dark ? "1e2226" : "e8edf0"))
        c.fill(CGRect(x: 0, y: CGFloat(row) * ch, width: cw * CGFloat(cols), height: ch - 1))
        col = 0
    }
    func snap(_ b: Buddy, hand: P? = nil) {
        guard col < cols else { return }
        let cell = CGRect(x: CGFloat(col) * cw, y: CGFloat(row) * ch, width: cw - 1, height: ch - 1)
        c.saveGState()
        c.clip(to: cell)
        c.translateBy(x: cell.minX + 40 - b.skel.hip.x, y: cell.minY + 84 - b.skel.hip.y)
        c.setStrokeColor(hex("888888")); c.setLineWidth(1)
        c.strokeLineSegments(between: [P(x: b.skel.hip.x - 60, y: 1120), P(x: b.skel.hip.x + 60, y: 1120)])
        b.draw(c)
        if let h = hand { c.setFillColor(hex("d8452e")); c.fillEllipse(in: CGRect(x: h.x - 2.5, y: h.y - 2.5, width: 5, height: 5)) }
        c.restoreGState()
        col += 1
    }
    func stand(_ persona: Persona, at p: P) -> Buddy {
        let b = Buddy(persona, world: world)
        b.drop(at: p)
        for _ in 0..<400 { b.update(dt, mouse: off); b.plan = [.idle(100)]; if b.mode == .stand { break } }
        for _ in 0..<30 { b.update(dt, mouse: off); b.plan = [.idle(100)] }
        return b
    }

    // 1: picked up by a hand and swung about, then 2: thrown
    for (persona, part) in [(STICK, 0), (TWIG, 1)] {
        begin(dark: false)
        let b = stand(persona, at: P(x: 600, y: 1100))
        var g = part == 0 ? b.skel.hand[0] : b.skel.foot[0]
        b.grabbed(at: g)
        for i in 0..<84 {
            let t = CGFloat(i) * dt
            g = g + P(x: cos(t * 7) * 420 * dt, y: i < 40 ? -260 * dt : sin(t * 7) * 120 * dt)
            b.grab = g
            b.update(dt, mouse: g)
            if i % 6 == 5 { snap(b, hand: g) }
        }
        row += 1
        begin(dark: false)
        b.released(P(x: part == 0 ? 500 : -900, y: -650))
        var i = 0
        while col < cols && i < 900 {
            b.update(dt, mouse: off); b.plan = [.idle(100)]
            if i % 9 == 0 { snap(b) }
            i += 1
        }
        row += 1
    }

    // 3: a long fall with a parachute (on a dark window, to check it shows up)
    begin(dark: true)
    for _ in 0..<200 {
        let b = Buddy(STICK, world: world)
        b.drop(at: P(x: 900, y: 150))
        var frames = 0, opened = false
        while frames < 200 && !opened { b.update(dt, mouse: off); frames += 1; opened = b.chuteOn }
        guard opened else { continue }
        var i = 0
        while col < cols && i < 1200 {
            b.update(dt, mouse: off); b.plan = [.idle(100)]
            let landed = b.mode != .air
            if (!landed && (i < 40 ? i % 8 == 0 : i % 90 == 0)) || (landed && i % 10 == 0) { snap(b) }
            i += 1
        }
        break
    }
    row += 1

    // 4: too fast for his feet: a stagger; then too fast altogether: a heap, and getting up
    begin(dark: false)
    do {
        let b = Buddy(STICK, world: world)
        b.drop(at: P(x: 300, y: 1120 - 215))
        var i = 0, hit: Int?
        while col < 6 && i < 600 {
            b.update(dt, mouse: off); b.plan = [.idle(100)]
            if hit == nil && b.mode != .air { hit = i }
            if let h = hit, (i - h) % 6 == 0 { snap(b) }
            i += 1
        }
        for _ in 0..<50 {
            let b = Buddy(STICK, world: world)
            b.drop(at: P(x: 1300, y: 1120 - 330))
            var i = 0, hit: Int?, chute = false
            while i < 100 && !chute && b.mode == .air { b.update(dt, mouse: off); i += 1; chute = b.chuteOn }
            if chute { continue }
            i = 0
            while col < cols && i < 900 {
                b.update(dt, mouse: off); b.plan = [.idle(100)]
                if hit == nil && b.mode == .tumble { hit = i }
                if let h = hit { let n = i - h; if n < 30 ? n % 6 == 0 : (b.mode == .getUp ? n % 9 == 0 : n % 40 == 0) { snap(b) } }
                i += 1
            }
            break
        }
    }
    row += 1

    let url = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "strip.png")
    let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, c.makeImage()!, nil); CGImageDestinationFinalize(d)
}
@main struct Strip { static func main() { MainActor.assumeIsolated { run() } } }

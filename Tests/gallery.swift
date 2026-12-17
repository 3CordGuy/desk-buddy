// Draws every pose at 4x into gallery.png, to look at the drawing.
//   swiftc -swift-version 5 -parse-as-library Sources/Geometry.swift Sources/World.swift Sources/Persona.swift \
//     Sources/Skeleton.swift Sources/Ragdoll.swift Sources/Buddy.swift Tests/gallery.swift -o /tmp/gallery && /tmp/gallery out.png
import AppKit

@MainActor func run() {
    let world = World()
    let win = CGRect(x: 40, y: 60, width: 1000, height: 300)
    world.fake(screens: [CGRect(x: 0, y: 0, width: 1100, height: 420)], floors: [CGRect(x: 0, y: 0, width: 1100, height: 400)], wins: [(7, win)])
    let modes: [Mode] = [.stand, .walk, .wave, .peek, .sitEdge, .sitFlat, .sleep, .climb, .pullUp, .hang, .stumble, .getUp]
    let k: CGFloat = 4, W = 70 * CGFloat(modes.count), H: CGFloat = 110
    let c = CGContext(data: nil, width: Int(W * k), height: Int(H * k * 2), bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: H * k * 2); c.scaleBy(x: k, y: -k)
    c.setFillColor(hex("e8edf0")); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
    c.setFillColor(hex("1e2226")); c.fill(CGRect(x: 0, y: H, width: W, height: H))   // a dark window too
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    for (row, persona) in [STICK, TWIG].enumerated() {
        for (i, m) in modes.enumerated() {
            let b = Buddy(persona, world: world)
            let gy = CGFloat(row) * H + 80
            b.pos = P(x: CGFloat(i) * 70 + 35, y: gy)
            b.f = 1; b.wallOut = -1; b.phase = 1.0; b.clock = 2
            b.support = nil
            if m == .stumble { b.vel = P(x: 200, y: 0) }
            if m == .hang { b.pos.y = gy - 48.5; c.setStrokeColor(hex("888888")); c.setLineWidth(1); c.strokeLineSegments(between: [P(x: b.pos.x - 30, y: b.pos.y), P(x: b.pos.x + 30, y: b.pos.y)]) }
            b.setMode(m, blend: 0)
            if m == .pullUp { b.modeT = 0.3 }
            if m == .getUp { b.modeT = 0.2 }
            if m == .sitEdge || m == .peek { c.setStrokeColor(hex("888888")); c.setLineWidth(1); c.strokeLineSegments(between: [P(x: b.pos.x - 30, y: gy), P(x: b.pos.x + 3, y: gy)]) }
            else if m == .climb { c.setStrokeColor(hex("888888")); c.setLineWidth(1); c.strokeLineSegments(between: [P(x: b.pos.x + 6, y: gy - 60), P(x: b.pos.x + 6, y: gy + 10)]) }
            else if m != .pullUp && m != .hang { c.setStrokeColor(hex("888888")); c.setLineWidth(1); c.strokeLineSegments(between: [P(x: b.pos.x - 30, y: gy), P(x: b.pos.x + 30, y: gy)]) }
            b.skel = b.pose()
            if m == .walk { b.say(.idle, 1, force: true); b.bubble?.age = 0.5 }
            b.draw(c)
        }
    }
    let url = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "gallery.png")
    let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, c.makeImage()!, nil); CGImageDestinationFinalize(d)
}
@main struct Gallery { static func main() { MainActor.assumeIsolated { run() } } }

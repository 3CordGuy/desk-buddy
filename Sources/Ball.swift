import AppKit

/// Anything drawn in a little layer of its own on the overlay.
@MainActor
protocol Sprite: AnyObject {
    var spriteName: String { get }
    func bounds() -> CGRect
    func draw(_ c: CGContext)
    /// Changes whenever the drawing would, so nothing that hasn't visibly moved is drawn again.
    func drawKey() -> [Int]
}

/// A ball for them to play with. It bounces on window tops and floors, rolls, rides the window it has come to
/// rest on, and can be picked up and thrown with the mouse. Its physics only runs while it is moving.
@MainActor
final class Ball: Sprite {
    static let r: CGFloat = 7
    unowned let world: World
    var pos: P
    var vel = P.zero
    var turn: CGFloat = 0               // how far it has rolled, as an angle
    var held = false
    var asleep = false                  // at rest: nothing to work out until something disturbs it
    var support: Int?                   // what it is resting on
    private var supportOrigin: P?
    private var still: CGFloat = 0
    var lastKick: CGFloat = -100        // on its own clock
    var clock: CGFloat = 0

    init(world: World, at p: P) {
        self.world = world
        pos = p
    }

    var spriteName: String { "ball" }
    var moving: Bool { !asleep && !held }

    func hit(_ g: P) -> Bool { (g - pos).len < Ball.r + 6 }

    func kick(_ v: P) {
        vel = v
        asleep = false
        support = nil
        still = 0
        lastKick = clock
    }

    func update(_ dt: CGFloat) {
        clock += dt
        if held { asleep = false; support = nil; still = 0; return }
        if asleep {
            // go with the window it's resting on; if that's jerked away or gone, it's loose again
            guard let s = support, let o = world.origin(of: s), let was = supportOrigin else { asleep = false; support = nil; return }
            let d = o - was
            supportOrigin = o
            pos = pos + d
            if d.len > max(45, 1400 * world.span) {
                var v = d * (0.6 / max(world.span, 1.0 / 60))
                if v.len > 1200 { v = v * (1200 / v.len) }
                kick(v + P(x: 0, y: -120))
            } else if world.ledge(owner: s, x: pos.x, y: pos.y + Ball.r, slack: 1) == nil {
                asleep = false; support = nil
            }
            return
        }

        let n = max(1, Int((dt / (1.0 / 120)).rounded(.up)))
        let h = dt / CGFloat(n)
        var resting = false
        for _ in 0..<n {
            let before = pos
            vel.y += 1500 * h
            vel = vel * (1 - 0.12 * h)
            pos = pos + vel * h
            resting = false
            // window tops catch it coming down; nothing gets below a floor
            var on: Ledge?
            for L in world.ledges where pos.x >= L.x0 - 3 && pos.x <= L.x1 + 3 && pos.y + Ball.r > L.y {
                if L.floor || (before.y + Ball.r <= L.y + 1 && vel.y >= 0) { if on == nil || L.y < on!.y { on = L } }
            }
            if let L = on {
                pos.y = L.y - Ball.r
                if vel.y > 110 { vel.y = -vel.y * 0.62; vel.x *= 0.93 }
                else {
                    vel.y = 0
                    vel.x *= max(0, 1 - 1.6 * h)        // rolling to a stop
                    resting = true
                    support = L.owner
                }
            }
            let sc = world.area(at: pos)
            if pos.x - Ball.r < sc.minX { pos.x = sc.minX + Ball.r; vel.x = abs(vel.x) * 0.7 }
            if pos.x + Ball.r > sc.maxX { pos.x = sc.maxX - Ball.r; vel.x = -abs(vel.x) * 0.7 }
            if pos.y - Ball.r < sc.minY { pos.y = sc.minY + Ball.r; vel.y = abs(vel.y) * 0.5 }
            turn += vel.x / Ball.r * h
        }
        if !pos.x.isFinite || !pos.y.isFinite || pos.y > world.lowest + 200 {
            let s = world.screens.first ?? CGRect(x: 0, y: 0, width: 800, height: 600)
            pos = P(x: s.midX, y: s.minY + 80); vel = .zero
        }
        if resting && abs(vel.x) < 6 {
            still += dt
            if still > 0.35, let s = support {
                vel = .zero
                asleep = true
                supportOrigin = world.origin(of: s)
            }
        } else { still = 0 }
    }

    func bounds() -> CGRect { CGRect(x: pos.x - Ball.r - 4, y: pos.y - Ball.r - 4, width: 2 * Ball.r + 8, height: 2 * Ball.r + 8) }

    func drawKey() -> [Int] { [Int((pos.x * 2).rounded()), Int((pos.y * 2).rounded()), Int((turn * 12).rounded())] }

    func draw(_ c: CGContext) {
        let r = Ball.r
        let box = CGRect(x: pos.x - r, y: pos.y - r, width: 2 * r, height: 2 * r)
        c.saveGState()
        c.setFillColor(PAPER.copy(alpha: 0.88)!)                    // the same pale outline the buddies have
        c.fillEllipse(in: box.insetBy(dx: -2, dy: -2))
        c.setFillColor(hex("e2572e"))
        c.fillEllipse(in: box)
        // a pale band round it, so you can see it roll
        c.addEllipse(in: box); c.clip()
        c.translateBy(x: pos.x, y: pos.y); c.rotate(by: turn)
        c.setStrokeColor(PAPER); c.setLineWidth(2.2)
        c.beginPath(); c.move(to: P(x: -r, y: -2)); c.addQuadCurve(to: P(x: r, y: -2), control: P(x: 0, y: 4)); c.strokePath()
        c.restoreGState()
        c.setStrokeColor(hex("15211f")); c.setLineWidth(1.6)
        c.strokeEllipse(in: box)
    }
}

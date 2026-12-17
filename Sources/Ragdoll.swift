import AppKit

/// A body made of points joined by sticks (Verlet integration). It takes over whenever he isn't in
/// control of himself: in the hand, in the air, hitting the ground. `tone` is how hard his muscles
/// hold a pose: 0 is limp, 1 is trying his best.
@MainActor
struct Ragdoll {
    static let head = 0, neck = 1, hip = 2, elbow0 = 3, hand0 = 4, elbow1 = 5, hand1 = 6
    static let knee0 = 7, foot0 = 8, knee1 = 9, foot1 = 10
    static let count = 11
    static let h0: CGFloat = 1.0 / 180                 // the usual substep

    private static let inv: [CGFloat] = [0.7, 0.5, 0.33, 1.4, 2, 1.4, 2, 1, 1.25, 1, 1.25]      // 1 / mass
    private static let radius: [CGFloat] = [6, 1.5, 2, 1.5, 1.5, 1.5, 1.5, 1.5, 1.5, 1.5, 1.5]
    /// a, b, length, stiffness
    private static let sticks: [(Int, Int, CGFloat, CGFloat)] = [
        (0, 1, 7.5, 1), (1, 2, 15, 1), (0, 2, 22.5, 0.3),
        (1, 3, 8.3, 1), (3, 4, 7.5, 1), (1, 5, 8.3, 1), (5, 6, 7.5, 1),
        (2, 7, 10, 1), (7, 8, 10, 1), (2, 9, 10, 1), (9, 10, 10, 1),
    ]
    /// pairs that can't fold closer than this: elbows and knees don't close completely
    private static let apart: [(Int, Int, CGFloat)] = [(1, 4, 6), (1, 6, 6), (2, 8, 9), (2, 10, 9), (1, 7, 11), (1, 9, 11)]

    struct Hit {
        let i: Int          // which point
        let vy: CGFloat     // how fast it came down, px/s
        let owner: Int      // whose ledge
        let y: CGFloat
    }

    var p: [P]              // now
    var q: [P]              // a substep ago
    var rest: [Int?]        // the ledge owner each point is lying on
    var hPrev = Ragdoll.h0
    var tone: CGFloat = 1
    var pinned: Int?        // the point in the user's hand
    var pinFrom = P.zero, pinTo = P.zero
    /// Points gripping something (his hands on a window's edge), and where each grip is now.
    var holds: [(i: Int, to: P)] = []
    var ghost = false       // slipping off: window tops don't hold him (floors still do)
    // what happened in the last step
    var hits: [Hit] = []
    var bonk: CGFloat = 0   // how hard his head hit the edge of the screen, px/s

    /// Start from a drawn pose, moving at `vel` and turning at `spin` rad/s (clockwise on screen).
    init(_ s: Skel, vel: P, spin: CGFloat = 0) {
        p = [s.head, s.neck, s.hip, s.elbow[0], s.hand[0], s.elbow[1], s.hand[1], s.knee[0], s.foot[0], s.knee[1], s.foot[1]]
        q = p.map { pt in
            let r = pt - s.hip
            return pt - (vel + P(x: -r.y, y: r.x) * spin) * Ragdoll.h0
        }
        rest = [Int?](repeating: nil, count: Ragdoll.count)
    }

    func vel(_ i: Int) -> P { (p[i] - q[i]) * (1 / hPrev) }
    var meanVel: P { (0..<Ragdoll.count).reduce(P.zero) { $0 + vel($1) } * (1 / CGFloat(Ragdoll.count)) }
    /// How fast his centre of mass is moving.
    var comVel: P {
        var m: CGFloat = 0, v = P.zero
        for i in 0..<Ragdoll.count { let mi = 1 / Ragdoll.inv[i]; m += mi; v = v + vel(i) * mi }
        return v * (1 / m)
    }
    var maxSpeed: CGFloat { (0..<Ragdoll.count).map { vel($0).len }.max() ?? 0 }
    /// Which way his body points: (0, -1) is upright.
    var up: P { (p[Ragdoll.neck] - p[Ragdoll.hip]).unit }

    /// Carried along by whatever he's lying on.
    mutating func shift(_ d: P) {
        for i in 0..<Ragdoll.count { p[i] = p[i] + d; q[i] = q[i] + d }
    }

    mutating func kick(_ v: P) {
        for i in 0..<Ragdoll.count { q[i] = q[i] - v * hPrev }
    }

    /// How far apart two of his points can get with every limb between them pulled straight.
    static let reach: [[CGFloat]] = {
        var d = [[CGFloat]](repeating: [CGFloat](repeating: .greatestFiniteMagnitude, count: count), count: count)
        for i in 0..<count { d[i][i] = 0 }
        for s in sticks where s.3 == 1 { d[s.0][s.1] = min(d[s.0][s.1], s.2); d[s.1][s.0] = d[s.0][s.1] }
        for k in 0..<count { for i in 0..<count { for j in 0..<count where d[i][k] + d[k][j] < d[i][j] { d[i][j] = d[i][k] + d[k][j] } } }
        return d
    }()

    /// Take the speed out of him: 1 leaves it, 0 stops him dead.
    mutating func slow(_ k: CGFloat) {
        for i in 0..<Ragdoll.count { q[i] = p[i] - (p[i] - q[i]) * k }
    }

    /// Pull every point's velocity toward v: 0 leaves it, 1 makes them all v.
    mutating func carry(_ v: P, _ k: CGFloat) {
        for i in 0..<Ragdoll.count { q[i] = p[i] - lerp(vel(i), v, k) * hPrev }
    }

    /// The most any limb is pulled longer than it should be, as a fraction of its length.
    var stretch: CGFloat {
        Ragdoll.sticks.filter { $0.3 == 1 }.map { ((p[$0.1] - p[$0.0]).len - $0.2) / $0.2 }.max() ?? 0
    }

    mutating func capSpeed(_ v: CGFloat) {
        for i in 0..<Ragdoll.count {
            let d = p[i] - q[i]
            if d.len > v * hPrev { q[i] = p[i] - d * (v * hPrev / d.len) }
        }
    }

    /// - targets: where each limb point wants to be, relative to the hip, x to his right and y up his spine
    /// - righting: how hard he twists to get his feet under him
    /// - chute: 0...1, how open a parachute above him is
    mutating func step(_ dt: CGFloat, world: World, collide: Bool, targets: [P?]?, righting: CGFloat,
                       damp: CGFloat = 0.9988, chute: CGFloat = 0, sway: CGFloat = 0) {
        hits.removeAll(keepingCapacity: true)
        bonk = 0
        let n = max(1, min(12, Int((dt * 180 - 0.05).rounded(.up))))     // about 1/180 s each
        let h = dt / CGFloat(n)
        guard h > 0 else { return }
        var fixed = [Bool](repeating: false, count: Ragdoll.count)
        if let pin = pinned { fixed[pin] = true }
        for g in holds { fixed[g.i] = true }
        let holdFrom = holds.map { p[$0.i] }
        let free = pinned == nil && holds.isEmpty
        for s in 0..<n {
            let k = h / hPrev
            let cap = 3200 * h
            for i in 0..<Ragdoll.count where !fixed[i] {
                var v = (p[i] - q[i]) * (k * damp)
                if v.len > cap { v = v * (cap / v.len) }
                if chute > 0 {
                    let vt = 150 * h
                    if v.y > vt { v.y = lerp(v.y, vt, 0.1 * chute) }
                    v.x = v.x * (1 - 0.02 * chute) + sway * h * h * chute
                }
                q[i] = p[i]
                p[i] = p[i] + v + P(x: 0, y: 1500 * h * h)
            }
            if let pin = pinned {
                q[pin] = p[pin]
                p[pin] = lerp(pinFrom, pinTo, CGFloat(s + 1) / CGFloat(n))
            }
            for (j, g) in holds.enumerated() {
                q[g.i] = p[g.i]
                p[g.i] = lerp(holdFrom[j], g.to, CGFloat(s + 1) / CGFloat(n))
            }
            hPrev = h

            // muscles: pull the limbs toward a pose held relative to the spine
            if tone > 0, let t = targets {
                let before = p
                let u = up, right = P(x: -u.y, y: u.x)
                for i in 3..<Ragdoll.count where !fixed[i] {
                    guard let l = t[i] else { continue }
                    let want = p[Ragdoll.hip] + right * l.x + u * l.y
                    p[i] = p[i] + (want - p[i]) * (0.085 * tone)
                }
                if !fixed[Ragdoll.head] {
                    let want = p[Ragdoll.neck] + u * 7.5
                    p[Ragdoll.head] = p[Ragdoll.head] + (want - p[Ragdoll.head]) * (0.2 * tone)
                }
                // Muscles can't push on nothing: take out whatever they did to the body as a whole
                // (its drift and its turning), so that moving his limbs never spins or shoves him.
                // (Held by a hand or holding on, the same goes for the parts of him that are free to move.)
                do {
                    var m: CGFloat = 0, com = P.zero, shove = P.zero
                    for i in 0..<Ragdoll.count {
                        let mi = 1 / Ragdoll.inv[i]
                        m += mi; com = com + before[i] * mi; shove = shove + (p[i] - before[i]) * mi
                    }
                    com = com * (1 / m); shove = shove * (1 / m)
                    var turn: CGFloat = 0, inertia: CGFloat = 0
                    for i in 0..<Ragdoll.count {
                        let mi = 1 / Ragdoll.inv[i], r = before[i] - com, d = p[i] - before[i] - shove
                        turn += mi * (r.x * d.y - r.y * d.x)
                        inertia += mi * (r.x * r.x + r.y * r.y)
                    }
                    let w = inertia > 0 ? turn / inertia : 0
                    for i in 0..<Ragdoll.count where !fixed[i] {
                        let r = before[i] - com
                        p[i] = p[i] - shove - P(x: -w * r.y, y: w * r.x)
                    }
                }
            }
            // the righting reflex: turn the spine toward upright, like a cat
            if righting > 0 && free {
                let u = up
                var sx = u.x
                if u.y > 0 { sx = sx >= 0 ? 1 : -1 }       // upside down: keep turning the way he's going
                let d = sx * 0.5 * righting
                for (i, w) in [(Ragdoll.neck, -0.6), (Ragdoll.head, -0.6), (Ragdoll.hip, 0.4)] as [(Int, CGFloat)] {
                    p[i].x += d * w; q[i].x += d * w
                }
                // and stop spinning
                let rel = (p[Ragdoll.neck] - q[Ragdoll.neck]) - (p[Ragdoll.hip] - q[Ragdoll.hip])
                q[Ragdoll.neck] = q[Ragdoll.neck] + rel * (0.03 * min(righting, 2))
            }

            for _ in 0..<(free ? 5 : 14) {      // being swung by one hand asks more of the joints
                for (a, b, len, stiff) in Ragdoll.sticks {
                    let d = p[b] - p[a]
                    let l = max(d.len, 0.0001)
                    let wa = fixed[a] ? 0 : Ragdoll.inv[a], wb = fixed[b] ? 0 : Ragdoll.inv[b]
                    guard wa + wb > 0 else { continue }
                    let c = d * ((l - len) / l * stiff / (wa + wb))
                    p[a] = p[a] + c * wa
                    p[b] = p[b] - c * wb
                }
                for (a, b, minLen) in Ragdoll.apart {
                    let d = p[b] - p[a]
                    let l = max(d.len, 0.0001)
                    guard l < minLen else { continue }
                    let wa = fixed[a] ? 0 : Ragdoll.inv[a], wb = fixed[b] ? 0 : Ragdoll.inv[b]
                    guard wa + wb > 0 else { continue }
                    let c = d * ((l - minLen) / l / (wa + wb))
                    p[a] = p[a] + c * wa
                    p[b] = p[b] - c * wb
                }
            }
            if collide { contacts(world, h, fixed) }
        }
    }

    /// Window tops and floors hold him up (from above only: he passes up through them, as he's drawn in
    /// front of the windows). The edges of the screen bounce him back.
    private mutating func contacts(_ world: World, _ h: CGFloat, _ fixed: [Bool]) {
        // A window top only holds him while his hips are above it. Otherwise he passes through, as he does
        // going up, and a limp arm hooked over the edge can't carry the rest of him.
        let hipWas = q[Ragdoll.hip].y, hipNow = p[Ragdoll.hip].y
        var lying: Ledge?                   // the window top his hips are resting on
        for i in 0..<Ragdoll.count where !fixed[i] {
            let r = Ragdoll.radius[i]
            var on: Ledge?
            let was = q[i].y + r, now = p[i].y + r
            for L in world.ledges where now > L.y && !(ghost && !L.floor) {
                let slack: CGFloat = L.floor ? 14 : 2
                guard p[i].x >= L.x0 - slack, p[i].x <= L.x1 + slack else { continue }
                let v = p[i].y - q[i].y
                // window tops only catch what comes down onto them; nothing gets below a floor
                if L.floor || (was <= L.y + 1.5 && v >= 0 && hipWas <= L.y + 2) || (rest[i] == L.owner && now < L.y + 4 && hipNow <= L.y + 6) {
                    if on == nil || L.y < on!.y { on = L }
                }
            }
            if let L = on {
                let v = p[i] - q[i]
                hits.append(Hit(i: i, vy: v.y / h, owner: L.owner, y: L.y))
                p[i].y = L.y - r
                q[i].y = p[i].y + max(0, v.y) * 0.18        // a little bounce
                q[i].x = p[i].x - v.x * 0.85                // and friction
                rest[i] = L.owner
                if i == Ragdoll.hip && !L.floor { lying = L }
            } else {
                rest[i] = nil
            }

            if !world.screens.contains(where: { p[i].x >= $0.minX && p[i].x <= $0.maxX }) {
                let sc = world.area(at: p[i])
                let v = p[i].x - q[i].x
                p[i].x = clamp(p[i].x, sc.minX + r, sc.maxX - r)
                q[i].x = p[i].x + v * 0.45
                if i == Ragdoll.head { bonk = max(bonk, abs(v) / h) }
            }
            let sc = world.area(at: p[i])
            if p[i].y - r < sc.minY {
                let v = p[i].y - q[i].y
                p[i].y = sc.minY + r
                q[i].y = p[i].y + v * 0.4
                if i == Ragdoll.head { bonk = max(bonk, abs(v) / h) }
            }
        }
        // Sat or lying on a window top with a leg or an arm still through it (he came up through it, or
        // straddled it): draw the limb up onto it, as he would, so no part of him is left inside the window.
        // (Only once he's come to rest well in from its ends: not while he's sliding off one.)
        if let L = lying, p[Ragdoll.hip].x >= L.x0 + 20, p[Ragdoll.hip].x <= L.x1 - 20, (p[Ragdoll.hip] - q[Ragdoll.hip]).len < 80 * h {
            for i in 0..<Ragdoll.count where !fixed[i] && i != Ragdoll.hip {
                let under = p[i].y + Ragdoll.radius[i] - L.y
                // (not near its ends, where a limb may simply be dangling over the side)
                guard under > 0.5, under < 36, p[i].x >= L.x0 + 12, p[i].x <= L.x1 - 12 else { continue }
                p[i].y -= min(under, 220 * h)
                q[i].y = p[i].y
                rest[i] = L.owner
            }
        }
    }

    func skel(f: CGFloat) -> Skel {
        var s = Skel()
        s.head = p[0]; s.neck = p[1]; s.hip = p[2]
        s.elbow = [p[3], p[5]]; s.hand = [p[4], p[6]]
        s.knee = [p[7], p[9]]; s.foot = [p[8], p[10]]
        s.f = f
        for k in 0..<2 {
            let shin = (s.foot[k] - s.knee[k]).unit
            s.toe[k] = s.foot[k] + P(x: -shin.y, y: shin.x) * (-f * 3.2)
        }
        return s
    }
}

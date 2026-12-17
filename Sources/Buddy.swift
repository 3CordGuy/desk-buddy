import AppKit

enum Mode { case stand, walk, crouch, land, sitEdge, sitFlat, sleep, wave, peek, climb, pullUp, lowerDown, hang, leap, air, held, stumble, tumble, getUp, kick, grapple, rope }
enum LeapEnd { case ledge, wall(CGFloat), bar }

/// One thing he means to do. A plan is a short list of these.
enum Step {
    case idle(CGFloat)
    case look(CGFloat)                  // stand and stare at `gaze`
    case walkTo(CGFloat)
    case face(CGFloat)
    case sitEdge(CGFloat), sitFlat(CGFloat), sleep(CGFloat), peek(CGFloat), wave(CGFloat)
    case climbUp(Int, CGFloat, CGFloat)     // window, side, x of the edge
    case climbDown(Int, CGFloat, CGFloat)   // window, side, x of the edge
    case grabBar(Int, P)                // jump up and hang from a window's bottom edge: window, grip relative to it
    case monkey(CGFloat)                // hand over hand along it to x
    case letGoBar
    case dangle(CGFloat)                // just hang there a moment
    case swingOnto(CGFloat)             // round the corner onto the window's side, and climb
    case holdOn                         // clinging to a window's side he caught: wait till he's off it
    case kick(CGFloat)                  // the ball, this way
    case grapple(Int, P, Int)           // throw a hook up to a window's edge and climb the rope: window, spot relative to it, 0 top / 1 bottom edge
    case jump(Int, P)                   // window, landing spot relative to that window
    case hop(CGFloat)                   // off the edge, this way
}

/// On the ground (and riding whatever it is on).
private let groundModes: Set<Mode> = [.stand, .walk, .crouch, .land, .sitEdge, .sitFlat, .sleep, .wave, .peek, .stumble, .tumble, .getUp, .kick]
/// Modes in which he gets on with his plan.
private let planModes: Set<Mode> = [.stand, .walk, .crouch, .sitEdge, .sitFlat, .sleep, .wave, .peek, .climb, .pullUp, .lowerDown, .hang, .leap, .kick, .grapple, .rope]
/// While hanging, his feet are this far below his hands.
private let hangDrop: CGFloat = 48.5

@MainActor
final class Buddy: Sprite {
    var spriteName: String { p.name }
    static var font = NSFont.systemFont(ofSize: 12)
    static var speech = true

    let p: Persona
    let look: Look
    unowned let world: World

    // where he is. `pos` is the point between his feet (while climbing too).
    var pos = P.zero, vel = P.zero, f: CGFloat = 1
    private(set) var mode = Mode.air
    var modeT: CGFloat = 0, phase: CGFloat = 0, clock: CGFloat = 0
    var support: Int?               // the window (or floor) he's on or hanging from
    var supportOrigin: P?
    var wallOut: CGFloat = 1, climbDir: CGFloat = -1, climbPause: CGFloat = 0, climbStop: CGFloat?
    var cornerRel = P.zero, pullOwner = 0   // the top of the wall he's pulling up onto or lowering from, relative to `support`
    var noGrabUntil: CGFloat = 0            // just let go of a bar: don't catch it again straight away

    // what he's up to
    var plan: [Step] = []
    var stage = 0, stepT: CGFloat = 0, lastKind = ""
    var energy = CGFloat.random(in: 0.6...1)

    // the drawing
    var skel = Skel()
    var from: Skel?, blendT: CGFloat = 0, blendDur: CGFloat = 0.15
    var bubble: (text: String, size: CGSize, age: CGFloat, dur: CGFloat)?
    var lastSay: CGFloat = -100
    // remarks on what's around him
    weak var friend: Buddy?                 // the other one, if he's out
    var topic: Int?                         // the window a remark is about, when it isn't the one he's on
    var nextRemark: CGFloat = rnd(20, 50)   // when he'll next say something unprompted
    var unprompted = false, remarked = false    // his bubble is an unprompted remark; one has just finished, so the other may answer
    var thrownCount = 0, remarks = 0
    var said: [String] = []                 // for tests
    static let started = Date()
    var mouse = P.zero

    // something on screen that just changed, and caught his eye
    var gaze: P?
    var focus: Int?, focusUntil: CGFloat = 0, lastNotice: CGFloat = -100

    // jumping
    var leapFrom = P.zero, leapOwner = 0, leapRel = P.zero, leapDur: CGFloat = 0.5, leapH: CGFloat = 20
    var leapEnd = LeapEnd.ledge, leapFlip = false, leapDir: CGFloat = 1

    // off his feet: in the hand, in the air or in a heap, his body is a ragdoll
    var doll: Ragdoll?
    var grab = P.zero               // where the hand holding him is
    var thrown = false, tumbleFor: CGFloat = 1
    var wild: CGFloat = 0           // seconds until he has himself under control again
    var airT: CGFloat = 0, settleT: CGFloat = 0, offT: CGFloat = 0
    var slipT: CGFloat = 0          // seconds for which window tops won't hold him: he's sliding off one
    // holding on while the window he's hanging from or climbing is moved about
    var clingT: CGFloat = 0, load: CGFloat = 1, hipVel = P.zero
    // catching hold of window edges: in flight, and with a free hand while he's carried
    var catchy = false                  // this fall is one he'd try to stop by grabbing a window's side
    var caughtAt: CGFloat = -10         // when he last caught hold of something
    var pauseThen: CGFloat = 1          // which way he climbs after pausing on a wall
    var handHold: (i: Int, owner: Int, rel: P, kind: Int, out: CGFloat)?    // kind 0: bottom edge, 1: side, 2: top
    var catches = 0, handGrabs = 0, handSlips = 0       // for tests
    // the ball
    var kickDir: CGFloat = 1, kicked = false, lastKick: CGFloat = -100, ballHitAt: CGFloat = -10
    var kicks = 0, headers = 0, knocks = 0              // for tests
    // the grappling hook: where it is now (nil when it's put away), and the rope he's on
    var hookAt: P?
    var hookOwner = 0, hookRel = P.zero, hookKind = 0, hookFrom = P.zero, hookT: CGFloat = 0.4, hookArc: CGFloat = 30
    var ropeLen: CGFloat = 0, ropeA: CGFloat = 0, ropeW: CGFloat = 0, ropeFloor: CGFloat = 0
    var lastGrapple: CGFloat = -100, grapples = 0
    var landDeep: CGFloat = 0.8, landFor: CGFloat = 0.16
    // the parachute
    var chuteOn = false, chuteAsked = false
    var chute: CGFloat = 0          // how open it is, 0...1
    var canopy = P.zero

    init(_ p: Persona, world: World) {
        self.p = p
        self.world = world
        look = Look(ink: p.ink, far: p.far, tuft: p.tuft)
        clock = rnd(0, 10)
    }

    // MARK: - the step

    func update(_ dt: CGFloat, mouse: P) {
        self.mouse = mouse
        clock += dt; modeT += dt
        ride()
        switch mode {
        case .air: air(dt)
        case .leap: leap(dt)
        case .climb: climb(dt)
        case .pullUp: if modeT >= 0.75 { finishPullUp() }
        case .lowerDown: if modeT >= 0.7 { startClimbDown() }
        case .held: held(dt)
        case .land: if modeT >= landFor { setMode(.stand, blend: 0.12) }
        case .stumble: stumble(dt)
        case .tumble: tumble(dt)
        case .getUp: if modeT >= 1 { setMode(.stand, blend: 0.12) }
        case .kick: kicking()
        case .grapple: grappling()
        case .rope: roping(dt)
        default: break
        }
        if !chuteOn && chute > 0 {          // landed: the canopy sinks and fades
            chute = max(0, chute - dt / 0.7)
            canopy = canopy + P(x: -f * 8 * dt, y: 30 * dt)
        }
        switch mode {
        case .sleep: energy = min(1, energy + 0.05 * dt)
        case .sitEdge, .sitFlat: energy = min(1, energy + 0.015 * dt)
        default: energy = max(0, energy - 0.0015 * dt)
        }
        runPlan(dt)

        var t = pose()
        if doll != nil && (mode == .hang || mode == .climb) { t = cling(dt, t) }
        else if let a = from {
            blendT += dt
            t = blend(a, t, ease(blendT / blendDur))
            if blendT >= blendDur { from = nil }
        }
        skel = t
        if var b = bubble {
            b.age += dt
            bubble = b.age > b.dur ? nil : b
            if bubble == nil && unprompted { unprompted = false; remarked = true }
        }
        // now and then, when he's standing, sitting or dangling with nothing else going on, a remark about what's around him
        if clock > nextRemark, bubble == nil, clock - lastSay > 15, support != nil, !world.talking {
            var dangling = false
            if mode == .hang, case .dangle? = plan.first { dangling = true }
            if dangling || [.stand, .sitEdge, .sitFlat].contains(mode) {
                nextRemark = clock + rnd(55, 125) / p.chatty
                say(dangling ? .hangOn : .idle, 1, force: true)
                unprompted = bubble != nil
                if unprompted { remarks += 1 }
            }
        }
    }

    func setMode(_ m: Mode, blend: CGFloat = 0.15) {
        if blend > 0 { from = skel; blendT = 0; blendDur = blend } else { from = nil }
        if m != .air && m != .held && m != .tumble { doll = nil }
        if m != .air { chuteOn = false }
        if m != .grapple && m != .rope { hookAt = nil }
        mode = m
        modeT = 0
    }

    /// Whether the physics is running: that wants every frame; walking and climbing get by on half.
    var flying: Bool { (doll != nil && busy) || mode == .leap || mode == .stumble || mode == .kick || mode == .grapple || mode == .rope }

    /// Changes whenever the drawing would, so a buddy who hasn't visibly moved isn't drawn again.
    func drawKey() -> [Int] {
        var k: [Int] = []
        k.reserveCapacity(40)
        for pt in skel.points { k.append(Int((pt.x * 2).rounded())); k.append(Int((pt.y * 2).rounded())) }
        switch skel.eyes { case .open: k.append(0); case .wide: k.append(1); case .shut: k.append(2); case .cross: k.append(3) }
        k.append(skel.mouth > 0.5 ? 1 : 0)
        k.append(Int((skel.look.x * 3).rounded())); k.append(Int((skel.look.y * 3).rounded()))
        // bubbles fading, the z's of sleep, stars round his head, the parachute: these move by themselves
        if bubble != nil || mode == .sleep || mode == .tumble || chute > 0 || hookAt != nil { k.append(Int(clock * 120)) }
        return k
    }

    /// Whether he needs smooth animation right now. Standing about, sitting and sleeping don't.
    var busy: Bool {
        if from != nil || chute > 0 || (doll != nil && mode != .tumble) { return true }
        if let b = bubble, b.age < 0.3 || b.dur - b.age < 0.4 { return true }
        switch mode {
        case .stand, .sitEdge, .sitFlat, .sleep: return false
        case .tumble: return doll != nil && settleT < 0.35
        case .climb: return climbPause <= 0
        case .hang: if case .dangle? = plan.first { return false } else { return true }
        default: return true
        }
    }

    /// Move with the window he's on, and notice if it has gone or been covered.
    private func ride() {
        guard let s = support else { return }
        let heap = mode == .tumble && doll != nil
        guard let o = world.origin(of: s) else {
            if heap { support = nil; settleT = 0 } else { fall(covered: false) }
            return
        }
        if let so = supportOrigin {
            let d = o - so
            if d.x != 0 || d.y != 0 {
                pos = pos + d
                if mode == .hang || mode == .climb {    // hold on: his hands go with it, the rest of him has to follow
                    if doll == nil { doll = Ragdoll(skel, vel: .zero); load = 1; hipVel = .zero }
                    clingT = 0.8
                } else { doll?.shift(d) }
                if d.len > max(45, 1400 * world.span) && (groundModes.contains(mode) || mode == .climb || mode == .hang) {
                    supportOrigin = o
                    knockedOff(d)
                    return
                }
                if d.len > 6 && groundModes.contains(mode) { say(.shaken, 0.03) }
            }
        }
        supportOrigin = o
        if heap { return }                  // the ragdoll finds out for itself
        if groundModes.contains(mode) {
            if let L = world.ledge(owner: s, x: pos.x, y: pos.y) { pos.y = L.y }
            else { fall(covered: world.origin(of: s) != nil && s >= 0) }
        } else if mode == .hang {
            if let B = barUnder(s) { pos.y = B.y } else { letGoBar() }
        }
    }

    /// What he's holding is moving. His hands stay on it; his body is a ragdoll swinging from them, and if
    /// that asks more of his grip than he has, off he comes with whatever speed the swing gave him.
    private func cling(_ dt: CGFloat, _ target: Skel) -> Skel {
        guard var d = doll else { return target }
        clingT -= dt
        // window positions arrive in steps: ease his hands onto them (and, just after a catch, more gently still)
        let k = min(1, dt / (clock - caughtAt < 0.25 ? 0.11 : 0.05))
        d.holds = [(Ragdoll.hand0, lerp(d.p[Ragdoll.hand0], target.hand[0], k)), (Ragdoll.hand1, lerp(d.p[Ragdoll.hand1], target.hand[1], k))]
        d.pinned = nil
        d.tone = mode == .climb ? 0.45 : 0.2
        // the rest of the pose he'd like to be in, relative to his own spine
        let u = (target.neck - target.hip).unit, right = P(x: -u.y, y: u.x)
        var want = [P?](repeating: nil, count: Ragdoll.count)
        for (i, pt) in [(Ragdoll.elbow0, target.elbow[0]), (Ragdoll.elbow1, target.elbow[1]), (Ragdoll.knee0, target.knee[0]),
                        (Ragdoll.foot0, target.foot[0]), (Ragdoll.knee1, target.knee[1]), (Ragdoll.foot1, target.foot[1])] {
            let r = pt - target.hip
            want[i] = P(x: r.x * right.x + r.y * right.y, y: r.x * u.x + r.y * u.y)
        }
        d.step(dt, world: world, collide: false, targets: want, righting: 0, damp: 0.994)

        // how hard his hands are being pulled, in bodyweights: 1 hanging still
        // (his weight, plus whatever it takes to change the way the whole of him is moving)
        let v = d.comVel
        let a = (v - hipVel) * (1 / max(dt, 0.001)) - P(x: 0, y: 1500)
        hipVel = v
        load = lerp(load, a.len / 1500, min(1, dt / 0.12))
        let hands = (d.p[Ragdoll.hand0] + d.p[Ragdoll.hand1]) * 0.5
        var s = d.skel(f: f)
        s.look = target.look; s.eyes = .wide; s.mouth = load > 2 ? 1 : 0
        // too much for his grip, or swung right up over his hands (give him a moment to swing down after a catch)
        if load > p.grip || (d.p[Ragdoll.hip].y < hands.y - 3 && clock - caughtAt > 0.45) {
            lastTouch = load > p.grip ? String(format: "load %.1f", load) : "over the top"
            d.holds = []
            doll = d
            plan.removeAll()
            support = nil
            vel = d.meanVel
            thrown = false
            wild = 0.6 / p.agile; airT = 0; chuteAsked = false
            noGrabUntil = clock + 1
            setMode(.air, blend: 0)
            say(.shaken, 1, force: true)
            return s
        }
        doll = d
        if clingT <= 0 && (d.vel(Ragdoll.hip) - d.vel(Ragdoll.hand0)).len < 45 {     // it's stopped and so has he: back to what he was doing
            doll = nil
            from = s; blendT = 0; blendDur = 0.35
        }
        return s
    }

    private func barUnder(_ s: Int) -> Ledge? {
        world.bars.first { $0.owner == s && pos.x >= $0.x0 - 3 && pos.x <= $0.x1 + 3 }
    }

    /// Off his feet. From here his body is a ragdoll, starting from exactly how he's drawn.
    private func launch(_ v: P, wild w: CGFloat = 0) {
        support = nil
        vel = v
        doll = Ragdoll(skel, vel: v)
        wild = w
        catchy = false
        airT = 0
        chuteAsked = false
        setMode(.air, blend: 0)
    }

    private func letGoBar() {
        noGrabUntil = clock + 0.8
        launch(P(x: f * 25, y: 0))
    }

    private func fall(covered: Bool) {
        plan.removeAll()
        launch(P(x: f * 30, y: 0))
        catchy = true
        if covered { say(.covered, 0.8, force: true) } else { say(.fall, 0.4) }
    }

    private func knockedOff(_ d: P) {
        plan.removeAll()
        var v = d * (0.6 / max(world.span, 1.0 / 60))
        if v.len > 1400 { v = v * (1400 / v.len) }
        if mode == .tumble && doll != nil {
            doll!.kick(v)
            support = nil
            wild = 0.5; airT = 0; chuteAsked = false
            setMode(.air, blend: 0)
        } else {
            launch(v, wild: 0.7 / p.agile)
        }
        catchy = true
        noGrabUntil = clock + 0.35
        say(.shaken, 1, force: true)
    }

    private func letGo() {           // on purpose: keeps the plan
        launch(P(x: wallOut * 35, y: 0))
    }

    /// Stand him at `at` (in mid-air) and let go.
    private func appear(at: P, vx: CGFloat) {
        pos = at
        // Don't start him with a window's top edge through his middle: stand him on it if there's room
        // above, otherwise start below it.
        let top = world.area(at: at).minY, tall: CGFloat = 54
        for _ in 0..<4 {
            guard let L = world.ledges.filter({ !$0.floor && at.x >= $0.x0 && at.x <= $0.x1 && $0.y > pos.y - tall && $0.y < pos.y + 1 })
                .min(by: { $0.y < $1.y }) else { break }
            if L.y - 2 - tall >= top { pos.y = L.y - 2; break }
            pos.y = L.y + tall + 4
        }
        plan.removeAll()
        doll = nil
        mode = .stand
        from = nil
        skel = pose()
        launch(P(x: vx, y: 0))
    }

    func respawn() {
        let s = world.screens.first ?? CGRect(x: 0, y: 0, width: 800, height: 600)
        chute = 0
        appear(at: P(x: rnd(s.minX + 120, s.maxX - 120), y: s.minY + 70), vx: rnd(-80, 80))
    }

    func drop(at p: P) {
        appear(at: p, vx: rnd(-40, 40))
    }

    // MARK: - physics

    private func air(_ dt: CGFloat) {
        guard var d = doll else { launch(vel); return }
        airT += dt
        wild = max(0, wild - dt)
        let v0 = d.meanVel, hip0 = d.p[Ragdoll.hip]

        // a long way down: now and then he has a parachute
        if !chuteOn && !chuteAsked && v0.y > 380 && airT > 0.2 {
            let ground = world.landing(x: hip0.x, from: hip0.y + 24, to: .greatestFiniteMagnitude)?.y ?? world.lowest
            if ground - hip0.y > 400 {
                chuteAsked = true
                if chance(p.chute) {
                    chuteOn = true
                    chute = 0
                    canopy = d.p[Ragdoll.neck]
                    wild = 0
                    say(.chute, 0.45)
                } else { say(.noChute, 0.25) }
            }
        }
        if chuteOn {
            chute = min(1, chute + dt / 0.45)
            let want = d.p[Ragdoll.neck] + P(x: -v0.x * 0.07, y: -47 * chute)
            canopy = lerp(canopy, want, 1 - exp(-14 * dt))
        }

        let calm = wild <= 0
        slipT = max(0, slipT - dt)
        d.tone = chuteOn ? 0.5 : (calm ? 0.4 : 0.05)
        d.ghost = slipT > 0
        d.step(dt, world: world, collide: true, targets: airTargets(calm: calm),
               righting: chuteOn ? 2.5 : (calm ? p.agile : 0.1), chute: chuteOn ? chute : 0, sway: sin(clock * 1.7) * 160)
        doll = d
        pos = d.p[Ragdoll.hip] + P(x: 0, y: Dim.hipH)
        vel = d.meanVel
        if !pos.x.isFinite || !pos.y.isFinite || pos.y > world.lowest + 300 { respawn(); return }
        if d.bonk > 600 { say(.landHard, 0.4); wild = max(wild, 0.4) }

        if !d.hits.isEmpty { touchDown(d, speed: v0.y); return }

        // flying or falling past a window's edge: catch hold of it, if he isn't going too fast
        if !chuteOn, clock > noGrabUntil, vel.len < 500 + 350 * p.agile {
            let h1 = pos.y - 44, h0 = h1 - vel.y * dt
            let hip = pos.y - Dim.hipH
            if d.up.y < -0.6, abs(vel.y) < 650,
               let B = world.bars.first(where: { $0.y >= min(h0, h1) - 16 && $0.y <= max(h0, h1) + 6 && pos.x >= $0.x0 && pos.x <= $0.x1 }) {
                noGrabUntil = clock + 0.5
                if chance(p.catchBar) { catchBar(B, x: pos.x, keep: d) }
            } else if catchy, airT > 0.1, d.up.y < 0.1,
                      let w = world.walls.first(where: { (pos.x - $0.x) * $0.out > -4 && (pos.x - $0.x) * $0.out < 14 && $0.y1 - $0.y0 > 48
                                                         && hip > $0.y0 + 14 && hip < $0.y1 - 10 }),
                      !world.ledges.contains(where: { pos.x >= $0.x0 && pos.x <= $0.x1 && $0.y > pos.y - 2 && $0.y < pos.y + 34 }) {
                noGrabUntil = clock + 0.5
                if chance(p.catchBar) { catchWall(w, feetY: pos.y, keep: d) }
            }
        }
    }

    /// Caught hold of a window's bottom edge: hang from it, swinging with whatever speed he arrived at.
    private func catchBar(_ B: Ledge, x: CGFloat, keep d: Ragdoll?) {
        pos = P(x: clamp(x, B.x0 + 2, B.x1 - 2), y: B.y)
        vel = .zero
        support = B.owner
        supportOrigin = world.origin(of: B.owner)
        plan = [.dangle(rnd(1.2, 3))]
        stage = 0; stepT = 0
        thrown = false
        setMode(.hang, blend: 0.15)
        swing(from: d)
        say(.caught, 0.5)
    }

    /// Caught hold of a window's side: cling there, then climb.
    private func catchWall(_ w: Wall, feetY: CGFloat, keep d: Ragdoll?) {
        support = w.owner
        supportOrigin = world.origin(of: w.owner)
        wallOut = w.out
        f = -w.out
        pos = P(x: w.x + w.out * 6, y: clamp(feetY, w.y0 + 18 + Dim.hipH, w.y1 - 8 + Dim.hipH))
        vel = .zero
        climbDir = -1
        climbStop = nil
        climbPause = rnd(0.8, 1.4)          // get his breath back, then up
        pauseThen = -1
        plan = [.holdOn]
        stage = 0; stepT = 0
        thrown = false
        setMode(.climb, blend: 0.15)
        swing(from: d)
        say(.caught, 0.5)
    }

    /// Keep the body he arrived with, now held by the hands (see `cling`): his arms take most of the speed
    /// out of it, and the rest swings him. If that's more than his grip can take, he's off again.
    private func swing(from d: Ragdoll?) {
        catches += 1
        caughtAt = clock
        guard var d = d else { return }
        d.pinned = nil
        d.ghost = false
        d.holds = []
        d.slow(min(0.4, 200 / max(d.comVel.len, 1)))     // however fast he came in, he swings gently
        doll = d
        clingT = 0.8
        load = 1
        hipVel = d.comVel
    }

    /// Where his limbs try to be in the air, relative to his hip: x to his right, y up his spine.
    private func airTargets(calm: Bool) -> [P?] {
        var t = [P?](repeating: nil, count: Ragdoll.count)
        if chuteOn {                        // hands up on the lines, legs hanging
            let k = sin(clock * 2.1) * 1.5
            t[Ragdoll.elbow0] = P(x: f * 6, y: 18); t[Ragdoll.hand0] = P(x: f * 5, y: 25.5)
            t[Ragdoll.elbow1] = P(x: -f * 6, y: 18); t[Ragdoll.hand1] = P(x: -f * 5, y: 25.5)
            t[Ragdoll.knee0] = P(x: f * 2.5, y: -9.6); t[Ragdoll.foot0] = P(x: f * (2 + k), y: -19.3)
            t[Ragdoll.knee1] = P(x: -f * 2, y: -9.7); t[Ragdoll.foot1] = P(x: -f * (2 + k), y: -19.5)
            return t
        }
        let w = clock * (calm ? 10 : 17)    // arms out, circling; feet reaching for the ground
        t[Ragdoll.elbow0] = P(x: f * 8, y: 14 + sin(w) * 2); t[Ragdoll.hand0] = P(x: f * (14 + cos(w) * 2), y: 18 + sin(w) * 3.5)
        t[Ragdoll.elbow1] = P(x: -f * 8, y: 14 + sin(w + 2) * 2); t[Ragdoll.hand1] = P(x: -f * (14 + cos(w + 2) * 2), y: 18 + sin(w + 2) * 3.5)
        t[Ragdoll.knee0] = P(x: f * 4, y: -8.6); t[Ragdoll.foot0] = P(x: f * 4.5, y: -17.6 + sin(w) * 1.2)
        t[Ragdoll.knee1] = P(x: -f * 3, y: -9.1); t[Ragdoll.foot1] = P(x: -f * 4, y: -18.2 + sin(w + 3) * 1.2)
        return t
    }

    /// Some part of him has hit a ledge. On his feet, staggering, or in a heap?
    var lastTouch = ""      // for the tests: why he landed the way he did
    private func touchDown(_ d: Ragdoll, speed impact: CGFloat) {
        let feet = d.hits.filter { $0.i == Ragdoll.foot0 || $0.i == Ragdoll.foot1 }
        let bad = d.hits.contains { $0.i == Ragdoll.head || $0.i == Ragdoll.neck || $0.i == Ragdoll.hip }
        let vx = vel.x, hadChute = chuteOn
        lastTouch = feet.isEmpty ? "not feet first" : bad ? "head or body too" : d.up.y >= -0.8 ? "leaning" :
            !(impact < p.hardLand || hadChute) ? "too fast" : abs(vx) >= 380 ? "too fast sideways" : "ok"
        if let h = feet.max(by: { $0.vy < $1.vy }), !bad, d.up.y < -0.8, impact < p.hardLand || hadChute, abs(vx) < 380,
           let L = world.ledges.first(where: { $0.owner == h.owner && abs($0.y - h.y) < 1
                                                && d.p[h.i].x >= $0.x0 - 14 && d.p[h.i].x <= $0.x1 + 14 }) {
            pos = P(x: clamp(d.p[Ragdoll.hip].x, L.x0 + 1, L.x1 - 1), y: L.y)
            support = L.owner
            supportOrigin = world.origin(of: L.owner)
            thrown = false
            if abs(vx) > 130 || (impact > p.softLand && !hadChute) {
                vel = P(x: abs(vx) > 60 ? vx : (chance(0.5) ? 1 : -1) * rnd(70, 120), y: 0)
                setMode(.stumble, blend: 0.1)
                say(.stumble, 0.3)
            } else {
                vel = .zero
                landDeep = impact > 450 ? 1.3 : 0.8
                landFor = impact > 450 ? 0.26 : 0.16
                setMode(.land, blend: 0.07)
            }
            return
        }
        // in a heap
        plan.removeAll()
        tumbleFor = rnd(0.9, 1.8) * p.lie
        settleT = 0
        offT = 0
        setMode(.tumble, blend: 0)
        if impact > 450 { say(.landHard, 0.6, force: thrown) }
        thrown = false
    }

    private func ledgeUnder(_ d: Ragdoll) -> Ledge? {
        let hip = d.p[Ragdoll.hip]
        // usually right under his hip; a little above it if he's draped half through a window top
        return world.ledges.filter { hip.y + 2 - $0.y > -9 && hip.y + 2 - $0.y < 20 && hip.x >= $0.x0 - 14 && hip.x <= $0.x1 + 14 }
            .min { abs($0.y - hip.y) < abs($1.y - hip.y) }
    }

    /// Flopping about on the ground until he comes to rest, then lying there a moment.
    private func tumble(_ dt: CGFloat) {
        guard var d = doll else {
            if modeT >= tumbleFor { setMode(.getUp, blend: 0.5) }
            return
        }
        slipT = max(0, slipT - dt)
        if settleT >= 0.35 && ledgeUnder(d) == nil {    // it went from under him, or he's hung up on its edge
            settleT = 0
            slipT = 0.5
        }
        if settleT < 0.35 {
            d.tone = max(0.02, d.tone - dt * 1.5)
            d.ghost = slipT > 0
            d.step(dt, world: world, collide: true, targets: nil, righting: 0, damp: 0.996)
            doll = d
            pos = d.p[Ragdoll.hip] + P(x: 0, y: 2)
            vel = d.meanVel
            if !pos.x.isFinite || !pos.y.isFinite || pos.y > world.lowest + 300 { respawn(); return }
            let owners = d.rest.compactMap { $0 }
            if owners.isEmpty {
                offT += dt
                if offT > 0.12 {            // slid off the edge
                    support = nil
                    wild = 0.4; airT = 0; chuteAsked = false
                    setMode(.air, blend: 0)
                    return
                }
            } else {
                offT = 0
                if support == nil || !owners.contains(support!) {
                    support = owners[0]
                    supportOrigin = world.origin(of: owners[0])
                }
            }
            settleT = d.maxSpeed < 7 ? settleT + dt : 0      // properly still, not just slowly folding up
        }
        if settleT >= 0.35 && modeT >= tumbleFor { rise(d) }
        else if modeT > tumbleFor + 6 {             // can't come to rest: get up if there's something under him, else slide off
            if ledgeUnder(d) != nil { rise(d) } else { slipT = 0.5 }
        }
    }

    private func rise(_ d: Ragdoll) {
        guard let L = ledgeUnder(d) else { settleT = 0; return }
        let hip = d.p[Ragdoll.hip]
        f = d.p[Ragdoll.head].x >= hip.x ? 1 : -1
        pos = P(x: clamp(hip.x, L.x0 + 1, L.x1 - 1), y: L.y)
        support = L.owner
        supportOrigin = world.origin(of: L.owner)
        vel = .zero
        setMode(.getUp, blend: 0.45)
    }

    /// Landed too fast to stop: a few running steps while he gets his balance.
    private func stumble(_ dt: CGFloat) {
        guard let s = support, let L = world.ledge(owner: s, x: pos.x, y: pos.y) else { return }
        vel.x *= exp(-2.4 * dt)
        let nx = pos.x + vel.x * dt
        if nx < L.x0 - 2 || nx > L.x1 + 2 {
            if L.floor { vel.x = 0 } else {                  // ran out of window
                plan.removeAll()
                pos.x = nx
                skel = pose()
                launch(P(x: vel.x, y: 0), wild: 0.5)
                say(.fall, 0.5)
                return
            }
        } else { pos.x = nx }
        phase += abs(vel.x) * dt / 5.5
        if abs(vel.x) < 24 { vel = .zero; setMode(.stand, blend: 0.22) }
    }

    private func startLeap(owner: Int, target: P, end: LeapEnd, dur: CGFloat? = nil, height: CGFloat? = nil) {
        let d = target - pos
        let dist = d.len
        leapFrom = pos
        leapOwner = owner
        leapRel = target - (world.origin(of: owner) ?? .zero)
        leapEnd = end
        leapDur = dur ?? clamp(dist / 340, 0.3, 0.85)
        leapH = height ?? (14 + dist * 0.08 + max(0, -d.y) * 0.3)
        leapDir = d.x >= 0 ? 1 : -1
        if abs(d.x) > 4 { f = leapDir }
        if case .ledge = end { leapFlip = dist > 90 && chance(p.flips) } else { leapFlip = false }
        support = nil
        energy = max(0, energy - 0.03)
        setMode(.leap, blend: 0.08)
    }

    private func leap(_ dt: CGFloat) {
        let u = min(1, modeT / leapDur)
        guard let o = world.origin(of: leapOwner) else { fall(covered: false); return }
        let target = o + leapRel
        let prev = pos
        pos = lerp(leapFrom, target, u) - P(x: 0, y: leapH * 4 * u * (1 - u))
        vel = (pos - prev) * (1 / max(dt, 0.001))
        guard u >= 1 else { return }
        switch leapEnd {
        case .ledge:
            if let L = world.ledge(owner: leapOwner, x: pos.x, y: target.y, slack: 6) {
                pos.y = L.y
                support = leapOwner
                supportOrigin = o
                vel = .zero
                setMode(.land, blend: 0.06)
            } else { vel = P(x: leapDir * 60, y: 0); fall(covered: false) }
        case .bar:
            if let B = world.bar(owner: leapOwner, x: pos.x, y: pos.y - hangDrop, slack: 6) {
                pos.y = B.y
                support = leapOwner
                supportOrigin = o
                vel = .zero
                setMode(.hang, blend: 0.08)
            } else { fall(covered: false) }
        case .wall(let out):
            if world.wall(owner: leapOwner, out: out, nearX: pos.x - out * 6, y: pos.y - Dim.hipH) != nil {
                support = leapOwner
                supportOrigin = o
                wallOut = out
                climbDir = -1
                vel = .zero
                setMode(.climb, blend: 0.08)
            } else { fall(covered: false) }
        }
    }

    private func climb(_ dt: CGFloat) {
        let hipY = pos.y - Dim.hipH
        guard let s = support, let w = world.wall(owner: s, out: wallOut, nearX: pos.x - wallOut * 6, y: hipY) else {
            if climbDir < 0 { say(.blocked, 0.4) }
            letGo(); return
        }
        f = -wallOut
        pos.x = w.x + wallOut * 6
        if climbPause > 0 {
            climbPause -= dt
            if climbPause <= 0 { climbDir = pauseThen; pauseThen = 1 }
            return
        }
        let prevY = pos.y
        let speed = p.climb * (climbDir > 0 ? 1.3 : 1)
        pos.y += climbDir * speed * dt
        phase += speed * dt / 5
        energy = max(0, energy - 0.02 * dt)

        if climbDir < 0 {
            if hipY - 16 <= w.y0 {
                if let L = world.ledgeAbove(w) {
                    pullOwner = L.owner
                    cornerRel = P(x: w.x, y: L.y) - (world.origin(of: s) ?? .zero)
                    setMode(.pullUp, blend: 0.1)
                } else { climbPause = rnd(0.8, 2); say(.blocked, 0.5) }
            } else if let stop = climbStop, hipY <= stop {
                climbStop = nil
                climbPause = rnd(1.5, 3.5)
            }
        } else {
            if let L = world.landing(x: pos.x, from: prevY, to: pos.y) {
                pos.y = L.y
                support = L.owner
                supportOrigin = world.origin(of: L.owner)
                setMode(.land, blend: 0.1)
            } else if hipY >= w.y1 - 6 {
                letGo()
            }
        }
    }

    private var corner: P? {
        guard let s = support, let o = world.origin(of: s) else { return nil }
        return o + cornerRel
    }

    private func finishPullUp() {
        guard let c = corner, let L = world.ledge(owner: pullOwner, x: c.x - wallOut * World.inset, y: c.y, slack: 8) else {
            fall(covered: false); return
        }
        pos = P(x: clamp(c.x - wallOut * World.inset, L.x0, L.x1), y: L.y)
        support = L.owner
        supportOrigin = world.origin(of: L.owner)
        f = -wallOut
        energy = max(0, energy - 0.04)
        setMode(.stand, blend: 0.1)
        say(.top, 0.35)
    }

    private func startClimbDown() {
        guard let c = corner else { fall(covered: false); return }
        pos = P(x: c.x + wallOut * 6, y: c.y + 20 + Dim.hipH)
        climbDir = 1
        climbPause = 0
        climbStop = nil
        setMode(.climb, blend: 0.05)
    }

    private func held(_ dt: CGFloat) {
        guard var d = doll, let pin = d.pinned else { return }
        d.pinFrom = d.p[pin]
        d.pinTo = grab
        d.tone = 0.12
        d.ghost = true                      // window tops don't get in the way while he's carried
        let floorY = world.ledges.filter { $0.floor && grab.x >= $0.x0 && grab.x <= $0.x1 }.map(\.y).min() ?? .greatestFiniteMagnitude
        var t = [P?](repeating: nil, count: Ragdoll.count)      // arms just dangle; legs kick a bit
        let w = clock * 9
        t[Ragdoll.knee0] = P(x: f * (3 + sin(w) * 3), y: -9.3); t[Ragdoll.foot0] = P(x: f * (2 + sin(w - 0.8) * 5), y: -18.5)
        t[Ragdoll.knee1] = P(x: -f * (2 + sin(w) * 3), y: -9.3); t[Ragdoll.foot1] = P(x: -f * (2 + sin(w - 0.8) * 5), y: -18.5)
        // A free hand catches hold of a window's edge as he's carried slowly past it, and he hangs on to it
        // until he's pulled further than he can reach.
        let give = 0.1 + p.grip * 0.02      // how far his arm will stretch before his fingers slip
        if let hh = handHold {
            // he keeps hold unless he's pulled further than he can reach, or jerked away
            if let o = world.origin(of: hh.owner), (grab - (o + hh.rel)).len <= Ragdoll.reach[pin][hh.i] * (1 + give),
               (grab - d.p[pin]).len < 600 * dt {
                d.holds = [(hh.i, o + hh.rel)]
            } else {
                handHold = nil
                d.holds = []
                d.slow(0.4)                 // (so his arm doesn't snap back like elastic)
                handSlips += 1
                noGrabUntil = clock + 1.5
                say(.slip, 0.5)
            }
        } else if clock > noGrabUntil {
            for h in [Ragdoll.hand0, Ragdoll.hand1] where h != pin && d.vel(h).len < 320 && (grab - d.p[pin]).len < 450 * dt {
                guard let e = edge(near: d.p[h]), let o = world.origin(of: e.owner) else { continue }
                noGrabUntil = clock + 0.7
                if chance(p.clingy) {
                    handHold = (h, e.owner, e.pt - o, e.kind, e.out)
                    d.holds = [(h, e.pt)]
                    handGrabs += 1
                    say(.cling, 0.5)
                }
                break
            }
        }
        let before = handHold != nil ? d : nil
        d.step(dt, world: world, collide: grab.y < floorY - 3, targets: t, righting: 0, damp: 0.996)
        if handHold != nil && d.stretch > give {                    // pulled out of his fingers
            handHold = nil
            if let b = before {             // take the moment again without the hold, so he's never drawn overstretched
                d = b
                d.holds = []
                d.slow(0.4)
                d.step(dt, world: world, collide: grab.y < floorY - 3, targets: t, righting: 0, damp: 0.996)
            }
            handSlips += 1
            noGrabUntil = clock + 1.5
            say(.slip, 0.5)
        }
        doll = d
        pos = d.p[Ragdoll.hip] + P(x: 0, y: Dim.hipH)
        vel = d.meanVel
    }

    /// The nearest point on a window's visible outline within a hand's reach of `pt`.
    private func edge(near pt: P) -> (pt: P, owner: Int, kind: Int, out: CGFloat)? {
        let r: CGFloat = 6
        if let B = world.bars.first(where: { abs($0.y - pt.y) < r && pt.x >= $0.x0 + 2 && pt.x <= $0.x1 - 2 }) { return (P(x: pt.x, y: B.y), B.owner, 0, 0) }
        if let w = world.walls.first(where: { abs($0.x - pt.x) < r && pt.y >= $0.y0 + 2 && pt.y <= $0.y1 - 2 }) { return (P(x: w.x, y: pt.y), w.owner, 1, w.out) }
        if let L = world.ledges.first(where: { !$0.floor && abs($0.y - pt.y) < r && pt.x >= $0.x0 + 2 && pt.x <= $0.x1 - 2 }) { return (P(x: pt.x, y: L.y), L.owner, 2, 0) }
        return nil
    }

    // MARK: - the hand

    func hit(_ g: P) -> Bool {
        if (skel.head - g).len < Dim.headR + 5 { return true }
        return skel.segments.contains { distToSegment(g, $0.0, $0.1) < 6 }
    }

    func grabbed(at g: P) {
        var d = doll ?? Ragdoll(skel, vel: .zero)
        var best = 0, bd = CGFloat.greatestFiniteMagnitude
        for i in 0..<Ragdoll.count {
            let dist = (d.p[i] - g).len - (i == Ragdoll.head ? 4 : 0)
            if dist < bd { bd = dist; best = i }
        }
        d.holds = []
        handHold = nil
        d.pinned = best
        d.pinFrom = d.p[best]
        d.pinTo = g
        d.rest = [Int?](repeating: nil, count: Ragdoll.count)
        doll = d
        grab = g
        support = nil
        plan.removeAll()
        thrown = false
        setMode(.held, blend: 0)
        say(.grab, 1, force: true)
    }

    func released(_ v: P) {
        var vv = v
        if v.len > 300 { thrownCount += 1 }
        if vv.len > 2200 { vv = vv * (2200 / vv.len) }
        guard var d = doll else { launch(vv); return }
        // let go of while he has hold of a window: he stays on it
        if let hh = handHold, let o = world.origin(of: hh.owner), vv.len < 500 {
            handHold = nil
            let at = o + hh.rel
            if hh.kind == 0, let B = world.bar(owner: hh.owner, x: at.x, y: at.y, slack: 4) {
                catchBar(B, x: at.x, keep: d); return
            }
            if hh.kind == 1, let w = world.walls.first(where: { $0.owner == hh.owner && $0.out == hh.out && abs($0.x - at.x) < 4 && $0.y1 - $0.y0 > 48
                                                               && at.y >= $0.y0 && at.y <= $0.y1 }) {
                catchWall(w, feetY: at.y + 6 + Dim.torso + Dim.hipH, keep: d); return
            }
            // a window's top edge: haul himself up onto it
            if hh.kind == 2, let L = world.ledge(owner: hh.owner, x: at.x, y: at.y, slack: 4) {
                let out: CGFloat = at.x - World.inset >= L.x0 ? 1 : -1
                if at.x - out * World.inset >= L.x0 - 8 && at.x - out * World.inset <= L.x1 + 8 {
                    support = L.owner
                    supportOrigin = o
                    pullOwner = L.owner
                    cornerRel = P(x: at.x, y: L.y) - o
                    wallOut = out
                    f = -out
                    pos = P(x: at.x + out * 6, y: L.y + 20 + Dim.hipH)
                    vel = .zero
                    plan = [.holdOn]
                    stage = 0; stepT = 0
                    thrown = false
                    catches += 1
                    caughtAt = clock
                    setMode(.pullUp, blend: 0.3)
                    return
                }
            }
        }
        handHold = nil
        d.holds = []
        catchy = true
        d.pinned = nil
        d.ghost = false
        d.carry(vv, 0.7)                    // most of his speed is the hand's; the rest is how he was swinging
        doll = d
        vel = vv
        thrown = vv.len > 450
        wild = thrown ? 0.9 / p.agile : 0.12
        airT = 0
        chuteAsked = false
        if abs(vv.x) > 120 { f = vv.x > 0 ? 1 : -1 }
        setMode(.air, blend: 0)
        say(thrown ? .thrown : .gentle, thrown ? 1 : 0.6, force: true)
    }

    func poke() {
        if mode == .sleep {
            plan.removeAll()
            setMode(.stand, blend: 0.3)
            say(.wake, 1, force: true)
            return
        }
        say(.poke, 1, force: true)
        if mode == .tumble, doll != nil {
            doll!.kick(P(x: rnd(-90, 90), y: -320))
            settleT = 0
        } else if groundModes.contains(mode) && mode != .getUp {
            plan.removeAll()
            launch(P(x: 0, y: -260))
        }
    }

    var isIdle: Bool { mode == .stand && support != nil }

    /// A window near him appeared, moved, came to the front or went away: stop and look, then maybe go and see.
    func notice(_ changes: [World.Change]) {
        guard clock - lastNotice > 6, support != nil,
              [.stand, .walk, .sitEdge, .sitFlat, .peek, .wave, .sleep].contains(mode) else { return }
        var best: (World.Change, CGRect, CGFloat)?
        for c in changes {
            guard let r = c.new ?? c.old else { continue }
            let dx = max(r.minX - pos.x, 0, pos.x - r.maxX), dy = max(r.minY - pos.y, 0, pos.y - r.maxY)
            let d = hypot(dx, dy)
            if d < 500 && (best == nil || d < best!.2) { best = (c, r, d) }
        }
        guard let (c, r, _) = best else { return }
        if c.raised && c.old != nil && c.new != nil && chance(0.6) { lastNotice = clock; return }   // only brought to the front: often not worth a look
        if mode == .sleep && chance(0.5) { lastNotice = clock; return }       // slept through it
        lastNotice = clock
        if c.new != nil { focus = c.id; focusUntil = clock + 25 }
        let corner = P(x: clamp(pos.x, r.minX, r.maxX), y: r.minY)
        gaze = corner
        if abs(corner.x - pos.x) > 4 { f = corner.x > pos.x ? 1 : -1 }
        plan = [.look(rnd(0.7, 1.4))]
        stage = 0
        stepT = 0
        if mode != .stand { setMode(.stand, blend: mode == .sleep ? 0.5 : 0.25) }
        let k: Say = c.old == nil ? .notice : (c.new == nil ? .gone : .moved)
        topic = c.id
        say(k, 0.5, force: clock - lastSay > 12)
    }

    // MARK: - speech

    func say(_ k: Say, _ prob: Double = 1, force: Bool = false) {
        guard Buddy.speech, chance(prob), force || clock - lastSay > 20 else { return }
        // most of the time, something about where he actually is: the app he's on, the hour, how many windows are open
        var line: String?
        let moments: [Say: Moment] = [.idle: .idle, .top: .arrive, .sit: .on, .notice: .opened, .gone: .closed, .moved: .moved,
                                      .wake: .wake, .spawn: .spawn, .hangOn: .hang, .reply: .reply]
        if let m = moments[k], chance(p.lines[k] == nil || k == .idle ? 1 : 0.7) {
            let about = [.opened, .closed, .moved].contains(m) ? topic : nil
            line = Quips.line(m, scene(about: about), voice: p.name == TWIG.name ? 1 : 0)
        }
        if line == nil {
            // one of his stock lines for the moment, but not one he's used lately
            let voice = p.name == TWIG.name ? 1 : 0
            let pool = (p.lines[k] ?? []) + (Quips.book["say \(k)"]?[voice] ?? [])
            let lately = said.suffix(14)
            line = pool.filter { !lately.contains($0) }.randomElement() ?? (force ? pool.randomElement() : nil)
        }
        guard let text = line else { return }
        if said.count > 60 { said.removeFirst(said.count - 60) }
        unprompted = false
        said.append(text)
        let size = (text as NSString).boundingRect(with: NSSize(width: 150, height: 400), options: [.usesLineFragmentOrigin],
                                                   attributes: [.font: Buddy.font]).size
        bubble = (text, size, 0, 2.2 + CGFloat(text.count) * 0.05)
        lastSay = clock
    }

    /// What he can see from where he is. `about` is the window a remark concerns, when it isn't the one he's on.
    func scene(about: Int? = nil) -> Scene {
        var s = Scene()
        var counts: [String: Int] = [:]
        for w in world.order { if let n = world.names[w] { counts[n, default: 0] += 1 } }
        if let id = about ?? support, id >= 0, let raw = world.names[id] {
            s.app = Quips.tidy(raw)
            s.kind = Quips.kind(of: raw)
            s.sameApp = counts[raw] ?? 0
            s.width = world.rect(id)?.width ?? 0
        }
        s.onFloor = (support ?? 0) < 0
        s.windows = world.order.count
        s.apps = counts.count
        if let best = counts.max(by: { $0.value < $1.value }), let n = Quips.tidy(best.key) { s.top = (n, best.value) }
        if let fr = world.front, let raw = world.names[fr] { s.front = Quips.tidy(raw) }
        s.screenWidth = world.area(at: pos).width
        s.height = (world.floors.first { $0.minX <= pos.x && pos.x <= $0.maxX }?.maxY ?? pos.y) - pos.y
        Quips.now(into: &s)
        s.away = world.userIdle
        s.battery = Quips.battery()
        s.screens = world.screens.count
        s.minutes = Int(Date().timeIntervalSince(Buddy.started) / 60)
        if let o = friend { s.other = (o.p.name, o.mode == .sleep) }
        s.ball = world.ball != nil
        s.thrown = thrownCount
        s.dark = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        return s
    }

    // MARK: - the ball

    private func ballAtFoot(_ ball: Ball, _ dir: CGFloat, slack: CGFloat) -> Bool {
        !ball.held && abs(ball.pos.x - (pos.x + dir * 9)) < slack && abs(ball.pos.y + Ball.r - pos.y) < 7 && ball.vel.len < 70
    }

    private func kicking() {
        if !kicked && modeT >= 0.2 {
            kicked = true
            if let ball = world.ball, ballAtFoot(ball, kickDir, slack: 20) {
                let power = 0.75 + 0.3 * p.agile
                ball.kick(P(x: kickDir * rnd(230, 380) * power, y: -rnd(240, 430) * power))
                kicks += 1
                lastKick = clock
                energy = max(0, energy - 0.01)
                say(.ball, 0.45)
            }
        }
        if modeT >= 0.46 { setMode(.stand, blend: 0.15) }
    }

    /// The ball has come his way. He heads it if he can; otherwise it bounces off him, and a hard one knocks him staggering.
    func meet(_ ball: Ball) {
        guard clock - ballHitAt > 0.3, mode != .held, mode != .rope else { return }
        let speed = ball.vel.len
        guard speed > 130 else { return }
        var near = skel.head, best = (ball.pos - skel.head).len - Dim.headR, head = true
        for (a, b) in skel.segments {
            let ab = b - a
            let t = clamp(((ball.pos.x - a.x) * ab.x + (ball.pos.y - a.y) * ab.y) / max(ab.x * ab.x + ab.y * ab.y, 0.01), 0, 1)
            let q = a + ab * t
            let d = (ball.pos - q).len - 1.5
            if d < best { best = d; near = q; head = false }
        }
        guard best < Ball.r + 1 else { return }
        ballHitAt = clock
        let onFeet = [.stand, .walk, .wave, .peek, .land].contains(mode) && support != nil
        if head && onFeet && ball.vel.y > -60 && speed < 900 && chance(0.45 + 0.25 * Double(p.agile)) {
            ball.kick(P(x: f * rnd(40, 170) + ball.vel.x * 0.2, y: -rnd(380, 520)))
            headers += 1
            lastKick = clock
            say(.ball, 0.35)
            return
        }
        var n = ball.pos - near
        n = n.len > 0.01 ? n.unit : P(x: 0, y: -1)
        let vn = ball.vel.x * n.x + ball.vel.y * n.y
        let incoming = ball.vel
        if vn < 0 { ball.kick((ball.vel - n * (1.55 * vn)) * 0.8) }
        if onFeet && (abs(incoming.x) > 420 || speed > 900) {       // a hard one from the side
            plan.removeAll()
            vel = P(x: (incoming.x >= 0 ? 1 : -1) * rnd(110, 190), y: 0)
            knocks += 1
            setMode(.stumble, blend: 0.08)
            say(.poke, 0.6)
        } else if mode == .sleep && speed > 250 {
            plan.removeAll()
            setMode(.stand, blend: 0.3)
            say(.wake, 0.8, force: true)
        }
    }

    // MARK: - the grappling hook

    /// Where the hook is caught: on a window's top or bottom edge, as long as that's still there.
    private func anchor() -> P? {
        guard let o = world.origin(of: hookOwner) else { return nil }
        let a = o + hookRel
        let there = hookKind == 0 ? world.ledge(owner: hookOwner, x: a.x, y: a.y, slack: 4) != nil
                                  : world.bar(owner: hookOwner, x: a.x, y: a.y, slack: 4) != nil
        return there ? a : nil
    }

    /// Twirl it, throw it, give it a tug; then onto the rope.
    private func grappling() {
        guard let a = anchor() else {
            hookAt = nil
            setMode(.stand, blend: 0.2)
            say(.blocked, 0.5)
            return
        }
        let wind: CGFloat = 0.6
        let hand = skel.hand[0]
        if modeT < wind {
            let turn = modeT * 24
            hookAt = hand + P(x: cos(turn) * 8, y: sin(turn) * 8)
            hookFrom = hand
        } else if modeT < wind + hookT {
            let u = (modeT - wind) / hookT
            hookAt = lerp(hookFrom, a, u) + P(x: 0, y: -sin(.pi * u) * hookArc)
        } else if modeT < wind + hookT + 0.3 {
            hookAt = a
        } else {
            let d = hand - a
            ropeLen = max(d.len, 12)
            ropeA = atan2(d.x, d.y)
            ropeW = 0
            ropeFloor = pos.y
            support = nil
            hookAt = a
            let keep = a
            setMode(.rope, blend: 0.25)
            hookAt = keep
        }
    }

    /// On the rope: he swings under the hook like a pendulum, and climbs hand over hand.
    private func roping(_ dt: CGFloat) {
        guard let a = anchor() else {           // the window's gone, or been covered: down he comes
            let v = P(x: ropeW * ropeLen * cos(ropeA), y: 0)
            plan.removeAll()
            launch(v)
            catchy = true
            say(.fall, 0.6)
            return
        }
        hookAt = a
        ropeW += (-(1500 / max(ropeLen, 24)) * sin(ropeA) - 1.3 * ropeW) * dt
        ropeA += ropeW * dt
        if modeT > 0.35 {
            let speed = p.climb * 1.5
            ropeLen -= speed * dt
            phase += speed * dt / 5
            energy = max(0, energy - 0.02 * dt)
        }
        let u = P(x: sin(ropeA), y: cos(ropeA))
        let hands = a + u * ropeLen
        pos = hands + u * (9 + Dim.torso + Dim.hipH)
        vel = .zero
        guard ropeLen <= 6 else { return }
        // at the top
        if hookKind == 0, let L = world.ledge(owner: hookOwner, x: a.x, y: a.y, slack: 4) {
            let out: CGFloat = a.x - World.inset >= L.x0 ? 1 : -1
            support = L.owner
            supportOrigin = world.origin(of: L.owner)
            pullOwner = L.owner
            cornerRel = hookRel
            wallOut = out
            f = -out
            pos = P(x: a.x + out * 6, y: L.y + 20 + Dim.hipH)
            setMode(.pullUp, blend: 0.3)
        } else if hookKind == 1, let B = world.bar(owner: hookOwner, x: a.x, y: a.y, slack: 4) {
            pos = P(x: a.x, y: B.y)
            support = B.owner
            supportOrigin = world.origin(of: B.owner)
            setMode(.hang, blend: 0.25)
        } else {
            fall(covered: false)
        }
    }

    // MARK: - deciding

    private func runPlan(_ dt: CGFloat) {
        guard planModes.contains(mode) else { return }
        if plan.isEmpty { decide() }
        guard let step = plan.first else { return }
        stepT += dt
        if tick(step, dt) || stepT > 40 {
            plan.removeFirst()
            stage = 0
            stepT = 0
        }
    }

    private func tick(_ st: Step, _ dt: CGFloat) -> Bool {
        switch st {
        case .idle(let d):
            if mode != .stand { setMode(.stand, blend: 0.2) }
            if (mouse - pos).len < 220, stepT > 0.4, (mouse.x - pos.x) * f < -10, chance(0.02) { f = -f }
            return stepT >= d

        case .walkTo(let x):
            guard let s = support, let L = world.ledge(owner: s, x: pos.x, y: pos.y) else { return true }
            let dx = clamp(x, L.x0 + 1, L.x1 - 1) - pos.x
            if abs(dx) < 1 {
                if mode == .walk { setMode(.stand, blend: 0.15) }
                return true
            }
            if mode != .walk { setMode(.walk, blend: 0.15) }
            f = dx > 0 ? 1 : -1
            let step = min(abs(dx), p.pace * dt)
            pos.x += f * step
            phase += step / 6.5
            energy = max(0, energy - 0.003 * dt)
            return false

        case .face(let d):
            f = d
            return true

        case .look(let d):
            if mode != .stand { setMode(.stand, blend: 0.2) }
            if stepT >= d { gaze = nil; return true }
            return false

        case .sitEdge(let d): return hold(.sitEdge, d, say: .sit, 0.25)
        case .sitFlat(let d): return hold(.sitFlat, d, say: .sit, 0.2)
        case .peek(let d): return hold(.peek, d, say: nil, 0)
        case .wave(let d): return hold(.wave, d, say: .wave, 0.7)
        case .sleep(let d):
            let done = hold(.sleep, d, say: .sleep, 0.5, blend: 0.6)
            if done { say(.wake, 0.25) }
            return done

        case .holdOn:
            return groundModes.contains(mode)

        case .kick(let dir):
            if stage == 0 {
                guard mode == .stand, let ball = world.ball, ballAtFoot(ball, dir, slack: 16) else { return true }
                stage = 1
                f = dir
                kickDir = dir
                kicked = false
                setMode(.kick, blend: 0.12)
                return false
            }
            return mode != .kick

        case .grapple(let owner, let rel, let kind):
            if stage == 0 {
                stage = 1
                hookOwner = owner; hookRel = rel; hookKind = kind
                guard mode == .stand, let a = anchor() else { return true }
                f = a.x >= pos.x ? 1 : -1
                let dist = (a - (pos + P(x: 0, y: -40))).len
                hookT = clamp(dist / 800, 0.25, 0.6)
                hookArc = dist * 0.12
                lastGrapple = clock
                grapples += 1
                setMode(.grapple, blend: 0.2)
                say(.grapple, 0.5)
                return false
            }
            return groundModes.contains(mode) || mode == .hang

        case .climbUp(let owner, let out, let wx):
            if stage == 0 {
                stage = 1
                guard let w = world.walls.first(where: { $0.owner == owner && $0.out == out && abs($0.x - wx) < 10
                                                         && $0.y0 < pos.y - 40 && $0.y1 >= pos.y - 80 }) else { return true }
                f = -out
                wallOut = out
                climbDir = -1
                climbPause = 0
                let hipY = pos.y - Dim.hipH
                let reachesTop = world.ledgeAbove(w) != nil
                climbStop = reachesTop ? nil : max(w.y0 + 20, hipY - rnd(80, 260))
                say(.climb, 0.3)
                if w.y1 >= hipY + 2 {
                    support = owner
                    supportOrigin = world.origin(of: owner)
                    pos.x = w.x + out * 6
                    setMode(.climb, blend: 0.2)
                } else {
                    startLeap(owner: owner, target: P(x: w.x + out * 6, y: w.y1 - 6 + Dim.hipH), end: .wall(out), dur: 0.32, height: 10)
                }
                return false
            }
            return groundModes.contains(mode)

        case .climbDown(let owner, let out, let wx):
            if stage == 0 {
                stage = 1
                guard let w = world.wall(owner: owner, out: out, nearX: wx, y: pos.y + 20), let o = world.origin(of: owner) else { return true }
                cornerRel = P(x: w.x, y: pos.y) - o
                support = owner
                supportOrigin = o
                wallOut = out
                f = -out
                say(.down, 0.25)
                setMode(.lowerDown, blend: 0.1)
                return false
            }
            return groundModes.contains(mode)

        case .jump(let owner, let rel):
            if stage == 0 { stage = 1; setMode(.crouch, blend: 0.1); return false }
            if stage == 1 {
                if modeT < 0.14 { return false }
                stage = 2
                guard let o = world.origin(of: owner) else { return true }
                say(.jump, 0.3)
                startLeap(owner: owner, target: o + rel, end: .ledge)
                return false
            }
            return groundModes.contains(mode)

        case .grabBar(let owner, let rel):
            if stage == 0 { stage = 1; setMode(.crouch, blend: 0.1); return false }
            if stage == 1 {
                if modeT < 0.14 { return false }
                stage = 2
                guard let o = world.origin(of: owner) else { return true }
                startLeap(owner: owner, target: o + rel + P(x: 0, y: hangDrop), end: .bar, dur: 0.3, height: 10)
                return false
            }
            return mode == .hang || groundModes.contains(mode)

        case .monkey(let x):
            guard mode == .hang, let s = support, let B = barUnder(s) else { return true }
            let dx = clamp(x, B.x0 + 2, B.x1 - 2) - pos.x
            if abs(dx) < 1 { return true }
            f = dx > 0 ? 1 : -1
            let step = min(abs(dx), p.climb * 1.1 * dt)
            pos.x += f * step
            phase += step / 5
            energy = max(0, energy - 0.02 * dt)
            return false

        case .letGoBar:
            if mode == .hang { letGoBar() }
            return true

        case .dangle(let d):
            return mode != .hang || stepT >= d

        case .swingOnto(let out):
            if stage == 0 {
                stage = 1
                guard mode == .hang, let s = support, let r = world.rect(s),
                      let w = world.wall(owner: s, out: out, nearX: out < 0 ? r.minX : r.maxX, y: pos.y - 30) else { return true }
                pos = P(x: w.x + out * 6, y: pos.y - 6)
                wallOut = out
                f = -out
                climbDir = -1
                climbPause = 0
                climbStop = nil
                setMode(.climb, blend: 0.45)
                return false
            }
            return groundModes.contains(mode)

        case .hop(let d):
            f = d
            say(.drop, 0.45)
            launch(P(x: d * rnd(70, 120), y: -rnd(170, 250)))
            return true
        }
    }

    /// Stay in a pose for a while.
    private func hold(_ m: Mode, _ d: CGFloat, say k: Say?, _ prob: Double, blend: CGFloat = 0.35) -> Bool {
        if stage == 0 {
            stage = 1
            setMode(m, blend: blend)
            if let k { say(k, prob) }
        }
        if stepT >= d {
            setMode(.stand, blend: blend)
            return true
        }
        return false
    }

    private func pick(_ opts: [(w: CGFloat, kind: String, steps: [Step])]) -> (kind: String, steps: [Step])? {
        let total = opts.reduce(0) { $0 + $1.w }
        guard total > 0 else { return nil }
        var r = rnd(0, total)
        for o in opts { r -= o.w; if r <= 0 { return (o.kind, o.steps) } }
        return opts.last.map { ($0.kind, $0.steps) }
    }

    /// Hanging from a window's bottom edge: along a bit and drop, or round the corner and up the side.
    private func decideHang() {
        guard let s = support, let B = barUnder(s) else { plan = [.letGoBar]; return }
        var opts: [(w: CGFloat, kind: String, steps: [Step])] = []
        let keen: CGFloat = s == focus ? 4 : 1
        let dropX = rnd(B.x0 + 4, B.x1 - 4)
        let h = (world.landing(x: dropX, from: B.y + hangDrop, to: .greatestFiniteMagnitude)?.y ?? world.lowest) - (B.y + hangDrop)
        opts.append(((energy < 0.3 ? 2 : 0.8) * (h < p.maxDrop ? 1 : 0.08), "drop", [.monkey(dropX), .letGoBar]))
        if let r = world.rect(s) {
            for out: CGFloat in [-1, 1] {
                let cx = out < 0 ? r.minX : r.maxX
                let endX = out < 0 ? B.x0 : B.x1
                guard abs(endX - (cx - out * World.inset)) < 3,
                      let w = world.wall(owner: s, out: out, nearX: cx, y: B.y - 30) else { continue }
                opts.append(((world.ledgeAbove(w) != nil ? 1.4 : 0.3) * keen, "swingUp", [.monkey(endX), .swingOnto(out)]))
            }
        }
        if let c = pick(opts) { plan = [.dangle(rnd(0.7, 2.2))] + c.steps; lastKind = c.kind } else { plan = [.letGoBar] }
    }

    private func decide() {
        stage = 0
        stepT = 0
        if mode == .hang { decideHang(); return }
        guard let s = support, let L = world.ledge(owner: s, x: pos.x, y: pos.y) else { plan = [.idle(0.5)]; return }
        let tired = energy < 0.35
        var opts: [(w: CGFloat, kind: String, steps: [Step])] = []
        func add(_ w: CGFloat, _ kind: String, _ steps: [Step]) {
            let w2 = w * (p.likes[kind] ?? 1) * (kind == lastKind ? 0.35 : 1)
            if w2 > 0 { opts.append((w2, kind, steps)) }
        }
        let lo = L.x0 + 3, hi = L.x1 - 3
        if clock > focusUntil { focus = nil }
        if let fo = focus, world.rect(fo) == nil { focus = nil }
        func keen(_ owner: Int) -> CGFloat { owner == focus ? 6 : 1 }

        add(1, "wander", [.walkTo(clamp(pos.x + rnd(-260, 260), lo, hi)), .idle(rnd(4, 12))])
        add(1.1, "idle", [.idle(rnd(6, 16))])
        if L.floor {
            add(tired ? 1.6 : 0.45, "sitFlat", [.sitFlat(rnd(10, 30))])
        } else {
            let left = chance(0.5)
            let end = left ? lo : hi, dir: CGFloat = left ? -1 : 1
            add(tired ? 2 : 0.9, "sitEdge", [.walkTo(end), .face(dir), .sitEdge(rnd(12, 35))])
            add(0.35, "peek", [.walkTo(end), .face(dir), .peek(rnd(1.5, 3))])
        }
        if energy < 0.55 { add(tired ? 1.8 : 0.25, "sleep", [.sleep(rnd(25, 70))]) }
        if (mouse - pos).len < 300 { add(0.35, "wave", [.face(mouse.x > pos.x ? 1 : -1), .wave(1.6)]) }

        // up the side of a window
        var ups: [(Wall, Bool)] = []
        for w in world.walls {
            let sx = w.x + w.out * 6
            guard sx > lo, sx < hi, w.y0 < pos.y - 70, w.y1 >= pos.y - 60 else { continue }
            ups.append((w, world.ledgeAbove(w) != nil))
        }
        let keenUps = ups.filter { $0.0.owner == focus }
        if let (w, top) = keenUps.filter({ $0.1 }).randomElement() ?? keenUps.randomElement()
                       ?? ups.filter({ $0.1 }).randomElement() ?? ups.randomElement() {
            add((tired ? 0.15 : 1.1) * (top ? 1 : 0.3) * (L.floor ? 1.4 : 1) * keen(w.owner), "climb",
                [.walkTo(w.x + w.out * 6), .face(-w.out), .climbUp(w.owner, w.out, w.x)])
        }

        // across to another window
        var jumps: [(owner: Int, take: CGFloat, land: P)] = []
        for L2 in world.ledges where !L2.floor && !(L2.owner == L.owner && L2.x0 == L.x0) {
            let dy = L2.y - L.y
            guard dy > -p.maxUp, dy < p.maxDrop else { continue }
            if L2.x0 >= L.x1 - 1 {
                let gap = L2.x0 - L.x1
                guard gap < p.maxGap, gap + abs(dy) > 14 else { continue }
                jumps.append((L2.owner, hi, P(x: min(L2.x0 + rnd(10, 40), L2.x1 - 4), y: L2.y)))
            } else if L2.x1 <= L.x0 + 1 {
                let gap = L.x0 - L2.x1
                guard gap < p.maxGap, gap + abs(dy) > 14 else { continue }
                jumps.append((L2.owner, lo, P(x: max(L2.x1 - rnd(10, 40), L2.x0 + 4), y: L2.y)))
            } else if dy < -20 {
                let a = max(L.x0, L2.x0) + 10, b = min(L.x1, L2.x1) - 10
                guard b > a else { continue }
                let x = clamp(pos.x, a, b)
                jumps.append((L2.owner, x, P(x: x, y: L2.y)))
            }
        }
        if let j = jumps.first(where: { $0.owner == focus }) ?? jumps.randomElement(), let o = world.origin(of: j.owner) {
            let dir: CGFloat = j.land.x >= j.take ? 1 : -1
            add((tired ? 0.1 : 0.9) * keen(j.owner), "jump", [.walkTo(j.take), .face(dir), .jump(j.owner, j.land - o)])
        }

        // up to a window's bottom edge, to hang from
        var grabs: [(Ledge, CGFloat)] = []
        for B in world.bars {
            let dy = L.y - B.y
            guard dy >= 52, dy <= p.reach else { continue }
            let a = max(lo, B.x0 + 8), b = min(hi, B.x1 - 8)
            guard b > a else { continue }
            grabs.append((B, clamp(pos.x, a, b)))
        }
        if let (B, x) = grabs.first(where: { $0.0.owner == focus }) ?? grabs.randomElement(), let o = world.origin(of: B.owner) {
            add((tired ? 0.1 : 0.9) * keen(B.owner), "monkey", [.walkTo(x), .face(f), .grabBar(B.owner, P(x: x, y: B.y) - o)])
        }

        // the ball, if it's lying on what he's standing on: go and kick it
        if let ball = world.ball, !ball.held, ball.vel.len < 40, ball.support == L.owner, abs(ball.pos.y + Ball.r - L.y) < 3,
           ball.pos.x > lo - 6, ball.pos.x < hi + 6 {
            var dir: CGFloat = ball.pos.x < (lo + hi) / 2 ? 1 : -1      // toward where there's room
            if chance(0.25) { dir = -dir }
            let fresh: CGFloat = clock - lastKick < 15 ? 0.3 : 1
            add((tired ? 0.3 : 2.4) * fresh, "ball", [.walkTo(clamp(ball.pos.x - dir * 9, lo, hi)), .face(dir), .kick(dir)])
        }

        // now and then, a grappling hook up to a window edge too high to reach any other way
        if clock - lastGrapple > 45 && !tired {
            var hooks: [(owner: Int, at: P, kind: Int)] = []
            func consider(_ E: Ledge, _ kind: Int) {
                let dy = pos.y - E.y
                guard dy > (kind == 1 ? max(p.reach + 25, 110) : 110), dy < 640 else { return }
                let a = max(E.x0 + 16, pos.x - dy * 0.4), b = min(E.x1 - 16, pos.x + dy * 0.4)
                guard b > a else { return }
                let at = P(x: rnd(a, b), y: E.y)
                // not through another window's top on the way up
                let mid = (at.x + pos.x) / 2
                if world.ledges.contains(where: { !$0.floor && $0.y > E.y + 6 && $0.y < pos.y - 6 && $0.x0 < max(mid, at.x) && $0.x1 > min(mid, at.x) }) { return }
                hooks.append((E.owner, at, kind))
            }
            for L2 in world.ledges where !L2.floor && L2.owner != L.owner { consider(L2, 0) }
            for B in world.bars where B.owner != L.owner { consider(B, 1) }
            if let h = hooks.first(where: { $0.owner == focus }) ?? hooks.randomElement(), let o = world.origin(of: h.owner) {
                var steps: [Step] = [.grapple(h.owner, h.at - o, h.kind)]
                if h.kind == 1 { steps.append(.dangle(rnd(1, 2.5))) }
                add(0.6 * keen(h.owner), "grapple", steps)
            }
        }

        // the window that caught his eye, if there's no way up it: go over and have a look anyway
        if let fo = focus, let r = world.rect(fo), keenUps.isEmpty, !jumps.contains(where: { $0.owner == fo }),
           !grabs.contains(where: { $0.0.owner == fo }) {
            let x = clamp(pos.x < r.midX ? r.minX + 20 : r.maxX - 20, lo, hi)
            if abs(x - pos.x) > 30 || r.maxY < pos.y - 60 {
                add(2.5, "approach", [.walkTo(x), .face(r.midX > x ? 1 : -1), .look(rnd(1, 2))])
            }
        }

        if !L.floor {
            // off the edge
            let left = chance(0.5)
            let end = left ? lo : hi, dir: CGFloat = left ? -1 : 1
            if let below = world.landing(x: end + dir * 16, from: L.y + 1, to: .greatestFiniteMagnitude) {
                let h = below.y - L.y
                let w: CGFloat = h < p.maxDrop * 0.5 ? 0.8 : (h < p.maxDrop * 1.4 ? 0.5 : 0)
                add(tired ? w * 0.3 : w, "drop", [.walkTo(end), .face(dir), .hop(dir)])
            }
            // down the side of the window, or down a divider inside one
            if let w = world.wallsDown(from: L).randomElement() {
                let sx = clamp(w.x - w.out * World.inset, lo, hi)
                add(tired ? 0.3 : 0.8, "down", [.walkTo(sx), .face(w.out), .climbDown(w.owner, w.out, w.x)])
            }
        }

        if let o = pick(opts) {
            do {
                plan = o.steps
                // a breather after anything energetic: they're company, not a floor show
                if ["climb", "jump", "monkey", "drop", "down", "approach"].contains(o.kind) { plan.append(.idle(rnd(3, 10))) }
                if o.kind == "ball" { plan.append(.idle(rnd(1.5, 4))) }
                if o.kind == "grapple", case .grapple(_, _, 0)? = o.steps.first { plan.append(.idle(rnd(3, 10))) }
                lastKind = o.kind
                if o.kind == "idle" || o.kind == "wander" { say(.idle, 0.05) }
                if o.kind == "approach" { gaze = world.rect(focus ?? 0).map { P(x: $0.midX, y: $0.minY) }; say(.cantReach, 0.35) }
                if o.kind == "climb" || o.kind == "jump" || o.kind == "monkey" { focus = nil }
                return
            }
        }
        plan = [.idle(1)]
    }

    // MARK: - poses

    func pose() -> Skel {
        let x = pos.x, y = pos.y, t = clock
        var s: Skel
        switch mode {
        case .kick:                         // a step back with one leg, then through the ball
            let u = min(1, modeT / 0.46)
            let off: CGFloat = u < 0.42 ? lerp(2, -8, u / 0.42) : lerp(-8, 13, ease((u - 0.42) / 0.26))
            let hip = P(x: x - f * 1.5, y: y - Dim.hipH + 1)
            let neck = P(x: hip.x + f * (u > 0.42 ? -2 : 2), y: hip.y - Dim.torso)
            let sh = lerp(neck, hip, 0.1)
            s = rig(hip: hip, neck: neck, hands: [sh + P(x: -f * 7, y: 9), sh + P(x: f * 6, y: 8)],
                    feet: [P(x: x + f * off, y: y - 2 - 5 * sin(.pi * u)), P(x: x - f * 3, y: y)], f: f)
        case .grapple:                      // one arm up, twirling the hook; then both on the rope
            s = standPose(crouch: 0)
            let sh = s.shoulder
            var reach = s.neck + P(x: f * 3, y: -13)
            if modeT >= 0.6, let h = hookAt { reach = sh + (h - sh).unit * 15 }
            let (e, h) = ik(sh, reach, Dim.upper, Dim.fore, f)
            s.elbow[0] = e; s.hand[0] = h
            if modeT >= 0.6 + hookT, let hk = hookAt {
                let (e2, h2) = ik(sh, sh + (hk - sh).unit * 10, Dim.upper, Dim.fore, f)
                s.elbow[1] = e2; s.hand[1] = h2
            }
        case .rope:                         // built hanging straight down from his hands, then swung to the rope's angle
            let top = hookAt ?? P(x: x, y: y - 100)
            let hands0 = top + P(x: sin(ropeA), y: cos(ropeA)) * ropeLen
            var hands: [P] = [], feet: [P] = []
            for k in 0..<2 {
                let a = phase + CGFloat(k) * .pi
                hands.append(hands0 + P(x: 0, y: 2 + sin(a) * 4))
                feet.append(hands0 + P(x: k == 0 ? 1.5 : -1.5, y: 9 + Dim.torso + 15 + cos(a) * 2.5))
            }
            let neck = hands0 + P(x: -f * 2.5, y: 9)
            let hip = neck + P(x: -f, y: Dim.torso)
            s = rig(hip: hip, neck: neck, hands: hands, feet: feet, f: f, legBend: f).rotated(around: hands0, by: -ropeA)
        case .getUp:                        // onto hands and knees, then up
            let k = kneelPose()
            s = modeT < 0.45 ? k : blend(k, standPose(crouch: 0.3), ease((modeT - 0.45) / 0.5))
        case .stumble: s = stumblePose()
        case .stand, .wave:
            s = standPose(crouch: 0)
            if mode == .wave {
                let sh = s.shoulder
                let (e, h) = ik(sh, s.neck + P(x: f * 7 + sin(t * 14) * 2.5, y: -11), Dim.upper, Dim.fore, f)
                s.elbow[0] = e; s.hand[0] = h
            }
        case .crouch: s = standPose(crouch: min(1, modeT / 0.12), armsBack: true)
        case .land: s = standPose(crouch: landDeep * (1 - modeT / landFor))
        case .walk:
            let bob = -abs(cos(phase)) * 1.2
            let hip = P(x: x, y: y - Dim.hipH + 0.8 + bob)
            let neck = P(x: x + f * 2.2, y: hip.y - Dim.torso)
            let sh = lerp(neck, hip, 0.1)
            var feet: [P] = [], hands: [P] = []
            for k in 0..<2 {
                let a = phase + CGFloat(k) * .pi
                feet.append(P(x: x + f * sin(a) * 6.5, y: y - max(0, cos(a)) * 3.5))
                hands.append(sh + P(x: -f * sin(a) * 5.5, y: 12.5))
            }
            s = rig(hip: hip, neck: neck, hands: hands, feet: feet, f: f)
        case .peek:
            let hip = P(x: x - f * 1, y: y - Dim.hipH + 2)
            let neck = hip + P(x: f * 8, y: -12)
            let head = neck + P(x: f * 6, y: -3.5)
            s = rig(hip: hip, neck: neck, head: head, hands: [hip + P(x: f * 6, y: 7), hip + P(x: f * 5, y: 8)],
                    feet: [P(x: x + f * 3, y: y), P(x: x - f * 2, y: y)], f: f)
        case .sitEdge:
            let hip = P(x: x - f * 1, y: y - 2.5)
            let neck = P(x: hip.x - f * 1.5, y: hip.y - Dim.torso)
            let feet = (0..<2).map { k in P(x: x + f * (7.5 + sin(t * 2.6 + CGFloat(k) * 1.7) * 2.2), y: y + 9.5) }
            s = rig(hip: hip, neck: neck, hands: [P(x: hip.x - f * 5, y: y - 0.5), P(x: hip.x - f * 7.5, y: y - 0.5)], feet: feet, f: f)
        case .sitFlat:
            let hip = P(x: x, y: y - 2.5)
            let neck = P(x: x - f * 1, y: hip.y - Dim.torso + sin(t * 2) * 0.3)
            s = rig(hip: hip, neck: neck, hands: [P(x: x + f * 8, y: y - 8), P(x: x + f * 7, y: y - 7)],
                    feet: [P(x: x + f * 11, y: y), P(x: x + f * 9.5, y: y)], f: f)
        case .tumble where doll != nil: s = doll!.skel(f: f)
        case .sleep, .tumble:
            let br = mode == .sleep ? sin(t * 1.4) * 0.6 : 0
            let hip = P(x: x, y: y - 2.5 - br * 0.3)
            let neck = P(x: x - f * 15, y: y - 3 - br)
            let head = P(x: x - f * 22, y: y - Dim.headR + 0.5)
            let hands = mode == .sleep ? [P(x: x - f * 6, y: y - 4 - br), P(x: x - f * 19, y: y - 9)]
                                       : [P(x: x - f * 13, y: y - 13), P(x: x - f * 4, y: y - 1)]
            s = rig(hip: hip, neck: neck, head: head, hands: hands,
                    feet: [P(x: x + f * 19, y: y - 1), P(x: x + f * 15, y: y - 6)], f: f, legBend: f)
        case .climb:
            let wx = pos.x - wallOut * 6
            let hip = P(x: x, y: y - Dim.hipH)
            let neck = P(x: x + f * 1.5, y: hip.y - Dim.torso)
            var hands: [P] = [], feet: [P] = []
            for k in 0..<2 {
                let a = phase + CGFloat(k) * .pi
                hands.append(P(x: wx + wallOut * 1, y: neck.y - 6 + sin(a) * 4))
                feet.append(P(x: wx + wallOut * 1.5, y: y - 3 + sin(a + .pi) * 4))
            }
            s = rig(hip: hip, neck: neck, hands: hands, feet: feet, f: f)
        case .hang:
            let sway = sin(t * 2.2) * 2
            var hands: [P] = []
            for k in 0..<2 {
                let a = phase + CGFloat(k) * .pi
                hands.append(P(x: x - f * 1.5 + (k == 0 ? 3 : -4) + sin(a) * 4, y: y + max(0, cos(a)) * 1.5))
            }
            let neck = P(x: x - f * 1.5 + sway * 0.3, y: y + 15)
            let hip = P(x: x - f * 0.5 + sway, y: y + 30)
            s = rig(hip: hip, neck: neck, head: neck + P(x: f * 5, y: -4.5), hands: hands,
                    feet: [hip + P(x: 2 + f * 2 + sway * 0.4, y: 18), hip + P(x: -2 + sway * 0.4, y: 18.3)], f: f)
        case .pullUp: s = hangPose(min(1, modeT / 0.75))
        case .lowerDown: s = hangPose(max(0, 1 - modeT / 0.7))
        case .leap:
            let hip = P(x: x, y: y - Dim.hipH)
            let neck = hip + P(x: f * 1.5, y: -Dim.torso)
            let sh = lerp(neck, hip, 0.1)
            s = rig(hip: hip, neck: neck, hands: [sh + P(x: f * 6, y: -9), sh + P(x: f * 3, y: -10)],
                    feet: [P(x: x + f * 4, y: y - 7), P(x: x - f * 1, y: y - 5)], f: f)
            if leapFlip { s = s.rotated(around: hip, by: leapDir * 2 * .pi * ease(modeT / leapDur)) }
        case .air, .held:
            s = doll?.skel(f: f) ?? standPose(crouch: 0)
        }

        // the face
        var lk = P(x: f * 0.5, y: 0)
        if [.stand, .sitEdge, .sitFlat, .wave, .walk].contains(mode), (mouse - skel.head).len < 260 {
            lk = (mouse - skel.head).unit
        }
        if mode == .climb { lk = climbPause > 0 ? P(x: wallOut * 0.9, y: sin(clock) * 0.4) : P(x: 0, y: climbDir < 0 ? -0.9 : 0.9) }
        if mode == .peek { lk = P(x: f * 0.6, y: 0.8) }
        if mode == .hang { lk = P(x: f * 0.8, y: 0.3) }
        if mode == .air { lk = chuteOn ? P(x: f * 0.3, y: 0.9) : (vel.len > 60 ? vel.unit : lk) }
        if mode == .getUp { lk = P(x: f * 0.5, y: 0.6) }
        if let g = gaze, [.stand, .walk].contains(mode) { lk = (g - skel.head).unit }
        if let b = world.ball, b.moving, [.stand, .walk, .sitEdge, .sitFlat, .wave, .kick].contains(mode), (b.pos - skel.head).len < 380 {
            lk = (b.pos - skel.head).unit       // can't take his eyes off it
        }
        if mode == .grapple || mode == .rope { lk = P(x: f * 0.2, y: -0.95) }
        s.look = lk
        switch mode {
        case .sleep: s.eyes = .shut
        case .tumble: s.eyes = .cross
        case .air where chuteOn: s.eyes = .open
        case .held, .air, .leap, .stumble: s.eyes = .wide
        default: s.eyes = clock.truncatingRemainder(dividingBy: 3.7) < 0.12 ? .shut : .open
        }
        s.mouth = (mode == .held || mode == .stumble || (mode == .air && !chuteOn && (vel.y > 300 || thrown)) || (mode == .leap && leapFlip)) ? 1 : 0
        return s
    }

    private func standPose(crouch c: CGFloat, armsBack: Bool = false) -> Skel {
        let x = pos.x, y = pos.y
        let breath = sin(clock * 2.2) * 0.5
        let hip = P(x: x - f * 0.5, y: y - Dim.hipH + 0.6 + c * 6)
        let neck = P(x: hip.x + f * (1.2 + c * 4), y: hip.y - Dim.torso + breath * 0.4 + c * 1.5)
        let sh = lerp(neck, hip, 0.1)
        let hands = armsBack ? [sh + P(x: -f * 8, y: 8), sh + P(x: -f * 9, y: 7)]
                             : [sh + P(x: f * 1.5, y: 13.5), sh + P(x: -f * 2, y: 13.5)]
        return rig(hip: hip, neck: neck, hands: hands, feet: [P(x: x + f * 3.2, y: y), P(x: x - f * 2.5, y: y)], f: f)
    }

    /// Hanging from a window's top corner (u = 0) to standing on top (u = 1).
    private func hangPose(_ u: CGFloat) -> Skel {
        let o = wallOut, fx = -o
        let c = corner ?? P(x: pos.x - o * 6, y: pos.y - 40)
        let grip = [P(x: c.x - o * 3, y: c.y - 0.5), P(x: c.x - o * 8, y: c.y - 0.5)]
        if u < 0.55 {
            let a = ease(u / 0.55)
            let hip = lerp(P(x: c.x + o * 6, y: c.y + 22), P(x: c.x + o * 4, y: c.y + 1), a)
            let neck = hip + P(x: -o * 3, y: -Dim.torso)
            return rig(hip: hip, neck: neck, hands: grip,
                       feet: [P(x: c.x + o * 2, y: hip.y + 17), P(x: c.x + o * 3, y: hip.y + 15)], f: fx)
        }
        let b = ease((u - 0.55) / 0.45)
        let hip = lerp(P(x: c.x + o * 4, y: c.y + 1), P(x: c.x - o * World.inset, y: c.y - Dim.hipH), b)
        let neck = hip + P(x: -o * 2 * (1 - b) + fx * 1.2 * b, y: -Dim.torso)
        let sh = lerp(neck, hip, 0.1)
        let feet = [lerp(P(x: c.x + o * 2, y: hip.y + 15), P(x: c.x - o * 15, y: c.y), b),
                    lerp(P(x: c.x + o * 3, y: hip.y + 14), P(x: c.x - o * 9, y: c.y), b)]
        let hands = [lerp(grip[0], sh + P(x: fx * 1.5, y: 13), b), lerp(grip[1], sh + P(x: -fx * 2, y: 13), b)]
        return rig(hip: hip, neck: neck, hands: hands, feet: feet, f: fx)
    }

    /// Too fast for his feet: leaning the way he's going, arms going round.
    private func stumblePose() -> Skel {
        let x = pos.x, y = pos.y
        let dir: CGFloat = vel.x >= 0 ? 1 : -1
        let k = min(1, abs(vel.x) / 220)
        let hip = P(x: x, y: y - Dim.hipH + 1.5 - abs(cos(phase)) * 1.5)
        let neck = P(x: x + dir * (2 + 8 * k), y: hip.y - Dim.torso + 2.5 * k)
        let sh = lerp(neck, hip, 0.1)
        var feet: [P] = [], hands: [P] = []
        for i in 0..<2 {
            let a = phase + CGFloat(i) * .pi
            feet.append(P(x: x + dir * sin(a) * 8, y: y - max(0, cos(a)) * 4.5))
            let b = phase * 1.4 + CGFloat(i) * 2.4
            hands.append(sh + P(x: cos(b) * 10, y: sin(b) * 9 - 3))
        }
        return rig(hip: hip, neck: neck, hands: hands, feet: feet, f: f)
    }

    /// On hands and knees, pushing himself up.
    private func kneelPose() -> Skel {
        let x = pos.x, y = pos.y
        let hip = P(x: x - f * 3, y: y - 9)
        let neck = P(x: hip.x + f * 13, y: hip.y - 6.5)
        return rig(hip: hip, neck: neck, head: neck + P(x: f * 6.5, y: -3),
                   hands: [P(x: neck.x + f * 2, y: y), P(x: neck.x - f * 2.5, y: y)],
                   feet: [P(x: hip.x - f * 9, y: y), P(x: hip.x - f * 6, y: y)], f: f)
    }

    // MARK: - drawing

    func bubbleRect() -> CGRect? {
        guard let b = bubble else { return nil }
        let w = ceil(b.size.width) + 16, h = ceil(b.size.height) + 8
        let topY = skel.points.map(\.y).min()! - Dim.headR - 4
        let sc = world.area(at: skel.hip)
        var r = CGRect(x: skel.head.x - w / 2, y: topY - 9 - h, width: w, height: h)
        r.origin.x = clamp(r.minX, sc.minX + 4, sc.maxX - w - 4)
        r.origin.y = max(r.minY, sc.minY + 4)
        return r
    }

    func bounds() -> CGRect {
        var r = skel.bounds
        if let b = bubbleRect() { r = r.union(b.insetBy(dx: -4, dy: -4)) }
        if mode == .sleep || mode == .tumble { r = r.union(CGRect(x: skel.head.x - 34, y: skel.head.y - 44, width: 68, height: 50)) }
        if chute > 0 { r = r.union(CGRect(x: canopy.x - 34, y: canopy.y - 8, width: 68, height: 34)) }
        if let h = hookAt {
            r = r.union(CGRect(x: h.x - 12, y: h.y - 12, width: 24, height: 24)).insetBy(dx: -14, dy: -14)
            if mode == .rope { r.size.height += 60; r = r.insetBy(dx: -30, dy: 0) }       // the slack end, hanging below him
        }
        return r
    }

    private func drawChute(_ c: CGContext) {
        guard chute > 0.02 else { return }
        let k = ease(min(1, chute * 1.2))
        let w = 4 + 23 * k, h = 4 + 14 * k                  // half its width, and its height
        let top = canopy
        let l = P(x: top.x - w, y: top.y + h), r = P(x: top.x + w, y: top.y + h)
        let hem = (0...3).map { lerp(l, r, CGFloat($0) / 3) }
        c.saveGState()
        c.setAlpha(chuteOn ? 1 : chute)
        c.setLineCap(.round); c.setLineJoin(.round)
        if chuteOn {                                        // the lines, to whichever hand is on that side
            let hands = skel.hand.sorted { $0.x < $1.x }
            let lines = [(hem[0], hands[0]), (hem[1], hands[0]), (hem[2], hands[1]), (hem[3], hands[1])]
            for (width, colour) in [(2.6, PAPER.copy(alpha: 0.75) ?? PAPER), (0.9, p.ink)] as [(CGFloat, CGColor)] {
                c.setStrokeColor(colour); c.setLineWidth(width)
                for (a, b) in lines { c.strokeLineSegments(between: [a, b]) }
            }
        }
        let dome = CGMutablePath()
        dome.move(to: l)
        dome.addCurve(to: r, control1: P(x: l.x, y: top.y - h * 0.33), control2: P(x: r.x, y: top.y - h * 0.33))
        for i in stride(from: 2, through: 0, by: -1) {      // a scalloped hem
            dome.addQuadCurve(to: hem[i], control: lerp(hem[i], hem[i + 1], 0.5) - P(x: 0, y: 4 * k))
        }
        dome.closeSubpath()
        c.setStrokeColor(PAPER); c.setLineWidth(5); c.addPath(dome); c.strokePath()
        c.setFillColor(PAPER); c.addPath(dome); c.fillPath()
        c.saveGState()                                      // the middle panel in his colour
        c.addPath(dome); c.clip()
        c.setFillColor(p.far)
        c.fill(CGRect(x: hem[1].x, y: top.y - 2, width: hem[2].x - hem[1].x, height: h + 4))
        c.restoreGState()
        c.setStrokeColor(p.ink); c.setLineWidth(1.8); c.addPath(dome); c.strokePath()
        c.restoreGState()
    }

    /// The rope, and the little grapnel on the end of it.
    private func drawRope(_ c: CGContext) {
        guard let h = hookAt, mode == .grapple || mode == .rope else { return }
        let hand = skel.hand[0]
        let rope = CGMutablePath()
        var point = P(x: 0, y: -1)              // which way the hook is facing
        if mode == .rope {
            let u = (skel.hip - h).unit, n = P(x: -u.y, y: u.x)
            rope.move(to: h)
            rope.addLine(to: hand)
            var end = skel.hip + u * 46 + n * (sin(clock * 3) * 3)      // the slack end, which lies on the ground till he's clear of it
            if end.y > ropeFloor - 1 { end = P(x: end.x + (end.y - ropeFloor) * f * 0.6, y: ropeFloor - 1) }
            rope.addQuadCurve(to: end, control: P(x: skel.hip.x + u.x * 20 + n.x * f * 5, y: min(skel.hip.y + u.y * 20 + n.y * f * 5, ropeFloor - 1)))
        } else if modeT < 0.6 {
            rope.move(to: hand + P(x: -f * 2, y: 16))       // the rest of it, coiled in his hand
            rope.addQuadCurve(to: hand, control: hand + P(x: -f * 7, y: 8))
            rope.addLine(to: h)
            point = (h - hand).unit
        } else {
            let taut = modeT >= 0.6 + hookT
            let mid = lerp(hand, h, 0.5) + P(x: 0, y: taut ? 0 : 12)
            rope.move(to: hand)
            rope.addQuadCurve(to: h, control: mid)
            if !taut { point = (h - mid).unit }
        }
        c.saveGState()
        c.setLineCap(.round); c.setLineJoin(.round)
        for (w, col) in [(3.6, PAPER.copy(alpha: 0.8) ?? PAPER), (1.4, hex("a9793b"))] as [(CGFloat, CGColor)] {
            c.setStrokeColor(col); c.setLineWidth(w); c.addPath(rope); c.strokePath()
        }
        let side = P(x: -point.y, y: point.x)
        for (w, col) in [(3.8, PAPER.copy(alpha: 0.88) ?? PAPER), (1.7, p.ink)] as [(CGFloat, CGColor)] {
            c.setStrokeColor(col); c.setLineWidth(w)
            for k: CGFloat in [-1, 1] {             // two prongs, curving back
                c.beginPath(); c.move(to: h)
                c.addQuadCurve(to: h + side * (k * 5) - point * 4.5, control: h + side * (k * 5.5) + point * 1.5)
                c.strokePath()
            }
            c.beginPath(); c.move(to: h + point * 1.5); c.addLine(to: h - point * 5); c.strokePath()
        }
        c.restoreGState()
    }

    func draw(_ c: CGContext) {
        drawChute(c)
        drawRope(c)
        drawSkel(skel, look, c)
        if mode == .sleep {
            for i in 0..<3 {
                let k = (clock * 0.45 + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
                let at = skel.head + P(x: f * -4 + k * 14 * -f, y: -10 - k * 26)
                let font = NSFont(descriptor: Buddy.font.fontDescriptor, size: 9 + k * 7) ?? Buddy.font
                ("z" as NSString).draw(at: at, withAttributes: [.font: font, .foregroundColor: NSColor(cgColor: p.ink)!.withAlphaComponent(sin(k * .pi))])
            }
        }
        if mode == .tumble {
            for i in 0..<3 {
                let a = clock * 6 + CGFloat(i) * 2 * .pi / 3
                let at = skel.head + P(x: cos(a) * 9, y: -9 + sin(a) * 3)
                c.setFillColor(TAPE); c.setStrokeColor(p.ink); c.setLineWidth(0.8)
                let rr = CGRect(x: at.x - 1.8, y: at.y - 1.8, width: 3.6, height: 3.6)
                c.fillEllipse(in: rr); c.strokeEllipse(in: rr)
            }
        }
        drawBubble(c)
    }

    private func drawBubble(_ c: CGContext) {
        guard let b = bubble, let r = bubbleRect() else { return }
        let alpha = min(1, b.age * 8, (b.dur - b.age) * 4)
        c.saveGState()
        c.setAlpha(alpha)
        let tipX = clamp(skel.head.x, r.minX + 12, r.maxX - 12)
        let tip = P(x: skel.head.x, y: skel.points.map(\.y).min()! - Dim.headR - 2)
        let path = CGMutablePath()
        path.addRoundedRect(in: r, cornerWidth: 9, cornerHeight: 9)
        let tail = CGMutablePath()
        tail.move(to: P(x: tipX - 5, y: r.maxY - 1))
        tail.addLine(to: P(x: tipX + 5, y: r.maxY - 1))
        tail.addLine(to: tip)
        tail.closeSubpath()
        // stroke both shapes thick, then fill them: the seam between them disappears
        c.setStrokeColor(p.ink); c.setLineWidth(3.2); c.setLineJoin(.round)
        c.addPath(path); c.addPath(tail); c.strokePath()
        c.setFillColor(PAPER)
        c.addPath(path); c.addPath(tail); c.fillPath()
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        (b.text as NSString).draw(with: r.insetBy(dx: 8, dy: 4), options: [.usesLineFragmentOrigin],
                                  attributes: [.font: Buddy.font, .foregroundColor: NSColor(cgColor: p.ink)!, .paragraphStyle: para])
        c.restoreGState()
    }
}

// A headless run on a made-up desktop: do they get about, and do they ever get stuck?
//   swiftc -swift-version 5 Sources/Geometry.swift Sources/World.swift Sources/Persona.swift \
//     Sources/Skeleton.swift Sources/Buddy.swift Tests/sim.swift -parse-as-library -o /tmp/sim && /tmp/sim
import AppKit

@MainActor func run() {
    let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)
    let floor = CGRect(x: 0, y: 39, width: 1800, height: 1081)
    var wins: [(Int, CGRect)] = [
        (1, CGRect(x: 200, y: 600, width: 700, height: 400)),     // front
        (2, CGRect(x: 700, y: 420, width: 700, height: 500)),     // behind 1, sticks up above it
        (3, CGRect(x: 1460, y: 700, width: 300, height: 420)),    // reaches the floor
        (4, CGRect(x: 1000, y: 160, width: 420, height: 200)),    // high up, floating
    ]
    let world = World()
    world.fake(screens: [screen], floors: [floor], wins: wins)
    Buddy.speech = false
    var failures = 0
    for persona in [STICK, TWIG] {
        let b = Buddy(persona, world: world)
        b.respawn()
        var seen: [String: Int] = [:]
        var last = "", sameFor: CGFloat = 0, maxSame: (CGFloat, String) = (0, "")
        var heights: Set<Int> = []
        var appeared: CGFloat?, noticed = 0, awake = 0, onNew: Set<Int> = []
        var busyFrames = 0, flyingFrames = 0, frames = 0
        let dt: CGFloat = 1 / 60
        for i in 0..<(60 * 60 * 20) {           // 20 minutes
            let t = CGFloat(i) * dt
            // at 5 minutes, drag window 2 sideways for a second; at 10, close window 1; at 15, bring it back
            if t > 300 && t < 301 { wins[1].1.origin.x += 4 }
            if abs(t - 600) < dt / 2 { wins.remove(at: 0) }
            if abs(t - 900) < dt / 2 { wins.insert((1, CGRect(x: 200, y: 600, width: 700, height: 400)), at: 0) }
            // every 40 s, a window turns up right next to him for 20 s
            let cycle = t.truncatingRemainder(dividingBy: 40)
            if abs(cycle - 20) < dt / 2, t > 30, !wins.contains(where: { $0.0 == 9 }), b.support != nil {
                let x = clamp(b.pos.x + (chance(0.5) ? 40 : -340), 10, 1480)
                wins.insert((9, CGRect(x: x, y: b.pos.y - 260, width: 300, height: 290)), at: 0)   // new windows open in front
                appeared = t
                // he only looks round when he's not busy with something (and may sleep through it)
                if [.stand, .walk, .sitEdge, .sitFlat, .peek, .wave].contains(b.mode) && b.clock - b.lastNotice > 6.5 { awake += 1 } else { appeared = nil }
            }
            if abs(cycle - 0) < dt / 2, let k = wins.firstIndex(where: { $0.0 == 9 }) { wins.remove(at: k) }
            if i % 2 == 0 {
                world.fake(screens: [screen], floors: [floor], wins: wins)
                if !world.changes.isEmpty { b.notice(world.changes) }
            }
            b.update(dt, mouse: P(x: -5000, y: -5000))
            if let a = appeared, b.gaze != nil, t - a < 1 { noticed += 1; appeared = nil }
            frames += 1; if b.flying { flyingFrames += 1 } else if b.busy { busyFrames += 1 }
            if b.mode == .stand, b.support == 9 { onNew.insert(Int(t / 40)) }
            let m = "\(b.mode)"
            if m != last { seen[m, default: 0] += 1; last = m; sameFor = 0 } else { sameFor += dt }
            if sameFor > maxSame.0 && !["stand", "sleep", "sitEdge", "sitFlat"].contains(m) { maxSame = (sameFor, m) }
            if b.mode == .stand, let s = b.support { heights.insert(s) }
            if !screen.insetBy(dx: -10, dy: -100).contains(b.pos) { print("  OUT OF BOUNDS at \(b.pos) in \(m)"); failures += 1; break }
            if b.pos.x.isNaN || b.pos.y.isNaN { print("  NaN"); failures += 1; break }
        }
        print("\(persona.name): \(seen.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))")
        print("  stood on: \(heights.sorted()), longest unbroken non-resting mode: \(maxSame.1) \(String(format: "%.1f", maxSame.0))s")
        print("  noticed \(noticed) of the \(awake) windows that opened beside him while he wasn't busy; got on top of \(onNew.count)")
        print("  moving \(busyFrames * 100 / frames)% of the time, physics running \(flyingFrames * 100 / frames)%, otherwise still")
        if noticed * 10 < awake * 8 { print("  missed new windows"); failures += 1 }
        if maxSame.0 > 40 { print("  STUCK?"); failures += 1 }
        if (seen["climb"] ?? 0) == 0 { print("  never climbed"); failures += 1 }
        if heights.count < 3 { print("  hardly went anywhere"); failures += 1 }
    }
    failures += maximised()
    failures += physics()
    failures += shaking()
    failures += catching()
    print(failures == 0 ? "ok" : "\(failures) problem(s)")
}

/// Like a real desktop: one maximised window with a toolbar and a sidebar (as Accessibility reports them),
/// and a smaller window in front whose bottom edge they can jump up and hang from.
@MainActor func maximised() -> Int {
    print("maximised window, with toolbar and sidebar edges:")
    let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)
    let floor = CGRect(x: 0, y: 39, width: 1800, height: 1081)
    let wins: [(Int, CGRect)] = [
        (20, CGRect(x: 900, y: 790, width: 600, height: 260)),     // in front, bottom 70px above the floor
        (21, CGRect(x: 0, y: 39, width: 1800, height: 1081)),      // maximised, top right under the menu bar
    ]
    var ui = UIEdges()
    ui.ledges = [(52, 0, 1800)]                                    // bottom of the toolbar
    ui.walls = [(260, 52, 1081, -1), (261, 52, 1081, 1)]           // the sidebar divider
    let world = World()
    world.fake(screens: [screen], floors: [floor], wins: wins, ui: ui.ledges.isEmpty ? [:] : [21: ui])
    Buddy.speech = false
    var failures = 0, hungAll = 0.0
    for persona in [STICK, TWIG] {
        let b = Buddy(persona, world: world)
        b.respawn()
        var shelf = 0.0, onTop = 0.0, hung = 0.0, swungUp = false, last = Mode.air
        let dt: CGFloat = 1 / 60
        for _ in 0..<(60 * 60 * 45) {
            world.fake(screens: [screen], floors: [floor], wins: wins, ui: [21: ui])
            b.update(dt, mouse: P(x: -5000, y: -5000))
            if b.mode == .stand && b.support == 21 && abs(b.pos.y - 91) < 1 { shelf += Double(dt) }
            if b.mode == .stand && b.support == 20 { onTop += Double(dt) }
            if b.mode == .hang { hung += Double(dt) }
            if last == .hang && b.mode == .climb { swungUp = true }
            last = b.mode
            if !screen.insetBy(dx: -10, dy: -100).contains(b.pos) { print("  OUT OF BOUNDS"); failures += 1; break }
        }
        print(String(format: "  %@: %.0fs standing on the toolbar shelf, %.0fs on the front window, %.0fs hanging, swung up a side: %@",
                     persona.name, shelf, onTop, hung, swungUp ? "yes" : "no"))
        if shelf < 1 { print("  never reached the toolbar"); failures += 1 }
        hungAll += hung
    }
    // whether either of them goes under the front window in 45 minutes is luck; that neither ever hangs from it would be a bug
    if hungAll < 1 { print("  neither ever hung from a window"); failures += 1 }
    return failures
}
@main struct Sim { static func main() { MainActor.assumeIsolated { run() } } }


/// Picked up, swung about, thrown, dropped from heights, hopping off windows: does the ragdoll hold together,
/// does he always end up back on his feet, and how does he land?
@MainActor func physics() -> Int {
    print("thrown, dropped and hopping:")
    let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)
    let floor = CGRect(x: 0, y: 39, width: 1800, height: 1081)
    let wins: [(Int, CGRect)] = [(30, CGRect(x: 300, y: 500, width: 500, height: 300)), (31, CGRect(x: 1000, y: 250, width: 400, height: 300)),
                                 (32, CGRect(x: 1450, y: 980, width: 250, height: 100))]
    let world = World()
    world.fake(screens: [screen], floors: [floor], wins: wins)
    Buddy.speech = false
    let dt: CGFloat = 1 / 60
    let off = P(x: -5000, y: -5000)
    var failures = 0

    for persona in [STICK, TWIG] {
        var frames = 0, long = 0, worst = "", strain: CGFloat = 0, heldStrain: CGFloat = 0, broke = false, why: [String: Int] = [:], shown = 0
        var through = 0, heaps = 0
        /// Run until he's standing again. Returns how he came down, or nil if he never got up.
        func settle(_ b: Buddy, limit: CGFloat = 25) -> String? {
            var how = "feet", t: CGFloat = 0, chute = false, hung = false, poked = false, lay = false
            while t < limit {
                b.update(dt, mouse: off); t += dt
                // lying still on a window: is any of him left inside it?
                if b.mode == .tumble, b.modeT > 2.5, let d = b.doll, let own = b.support,
                   let L = world.ledges.first(where: { $0.owner == own && !$0.floor && abs($0.y - b.pos.y) < 3 && b.pos.x >= $0.x0 && b.pos.x <= $0.x1 }) {
                    if !lay { lay = true; heaps += 1 }
                    if !poked && d.p.contains(where: { $0.y > L.y + 5 && $0.x >= L.x0 && $0.x <= L.x1 }) { poked = true; through += 1 }
                }
                if let d = b.doll { frames += 1; if d.stretch > 0.35 { long += 1 } }
                if let d = b.doll, d.stretch > strain { strain = d.stretch; worst = "\(b.mode) caught \(b.clock - b.caughtAt)s ago, catches \(b.catches), load \(b.load), chute \(b.chuteOn) wild \(b.wild) speed \(Int(b.vel.len)) hits \(d.hits.map { $0.i }) bonk \(Int(d.bonk)) at \(Int(b.pos.x)),\(Int(b.pos.y))" }
                if !b.pos.x.isFinite || !b.pos.y.isFinite || !screen.insetBy(dx: -40, dy: -200).contains(b.pos) {
                    if shown < 4 { shown += 1; print("    broke: \(b.mode) at \(b.pos) after \(t)s") }
                    broke = true; return nil
                }
                if b.chuteOn { chute = true }
                switch b.mode {
                case .tumble: if how != "heap" { why[b.lastTouch, default: 0] += 1 }; how = "heap"
                case .stumble: if how == "feet" { how = "stagger" }
                case .hang: hung = true
                default: break
                }
                if hung { return "caught a window" }
                if b.mode == .stand && t > 0.3 { return chute ? "parachute, " + how : how }
                b.plan = [.idle(100)]
            }
            if shown < 4 { shown += 1; print("    stuck: \(b.mode) at \(b.pos), settled \(b.settleT), mode for \(b.modeT)s, speed \(b.doll?.maxSpeed ?? -1)") }
            return nil
        }
        func report(_ name: String, _ out: [String: Int], _ lost: Int) {
            let total = out.values.reduce(0, +) + lost
            let parts = out.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value * 100 / max(total, 1))%" }
            print("  \(persona.name) \(name): " + parts.joined(separator: ", ") + (lost > 0 ? ", NEVER GOT UP \(lost)" : ""))
            if lost > 0 { failures += 1 }
        }

        // picked up by some part, swung about, thrown
        var out: [String: Int] = [:], lost = 0
        for _ in 0..<300 {
            let b = Buddy(persona, world: world)
            b.drop(at: P(x: rnd(150, 1650), y: 1100))
            _ = settle(b)
            var g = b.skel.points.randomElement()!
            b.grabbed(at: g)
            let a = rnd(0, 6.28), r = rnd(20, 160), w = rnd(4, 14)
            for i in 0..<Int(rnd(10, 60)) {
                let t = CGFloat(i) * dt
                g = P(x: clamp(g.x + cos(a + t * w) * r * w * dt, 20, 1780), y: clamp(g.y - 300 * dt + sin(a + t * w) * r * w * dt, 80, 1150))
                b.grab = g
                b.update(dt, mouse: g)
                if let d = b.doll { heldStrain = max(heldStrain, d.stretch) }
            }
            b.released(chance(0.25) ? P(x: rnd(-150, 150), y: rnd(-100, 100)) : P(x: rnd(-1900, 1900), y: rnd(-1900, 500)))
            if let how = settle(b) { out[how, default: 0] += 1 } else { lost += 1 }
        }
        report("thrown", out, lost)
        why = [:]

        // thrown up through windows stacked a title bar apart, so that he comes down astride their top edges
        let stacked: [(Int, CGRect)] = [(50, CGRect(x: 200, y: 600, width: 1400, height: 400)), (51, CGRect(x: 240, y: 628, width: 1400, height: 400)),
                                        (52, CGRect(x: 280, y: 656, width: 1400, height: 400))]
        world.fake(screens: [screen], floors: [floor], wins: stacked)
        out = [:]; lost = 0; through = 0; heaps = 0
        for _ in 0..<200 {
            let b = Buddy(persona, world: world)
            b.drop(at: P(x: rnd(400, 1400), y: 1100))
            _ = settle(b)
            b.grabbed(at: b.skel.points.randomElement()!)
            b.grab = P(x: b.pos.x, y: rnd(640, 760)); b.update(dt, mouse: b.grab)
            b.released(P(x: rnd(-300, 300), y: rnd(-900, 100)))
            if let how = settle(b) { out[how, default: 0] += 1 } else { lost += 1 }
        }
        report("thrown among stacked windows", out, lost)
        print("    lay on a window top \(heaps) times, with a limb left through it \(through)")
        if through * 20 > max(heaps, 20) { failures += 1; print("    LIMBS THROUGH WINDOW TOPS") }

        // dropped in at the top of the screen, as at launch, with window tops just under the menu bar
        world.fake(screens: [screen], floors: [floor], wins: [(60, CGRect(x: 60, y: 58, width: 1700, height: 1000)), (61, CGRect(x: 100, y: 80, width: 1700, height: 1000))])
        out = [:]; lost = 0; through = 0; heaps = 0
        for _ in 0..<80 {
            let b = Buddy(persona, world: world)
            b.respawn()
            if let how = settle(b) { out[how, default: 0] += 1 } else { lost += 1 }
        }
        report("dropped in over windows near the top", out, lost)
        if through > 0 || out["heap", default: 0] > 16 { failures += 1; print("    BAD DROP-IN: limbs through \(through)") }
        world.fake(screens: [screen], floors: [floor], wins: wins)
        why = [:]

        // let go of, upright, from a height
        for h in [80, 200, 350, 600, 950] as [CGFloat] {
            out = [:]; lost = 0
            for _ in 0..<80 {
                let b = Buddy(persona, world: world)
                b.drop(at: P(x: rnd(60, 250), y: 1120 - h))
                if let how = settle(b) { out[how, default: 0] += 1 } else { lost += 1 }
            }
            report("dropped \(Int(h)) px", out, lost)
            if !why.isEmpty { print("      heaps: \(why)"); why = [:] }
        }

        // hopping off the end of a window, the way he does on his own
        for (x, y, lo, hi, name) in [(1575, 960, 1465, 1685, "140 px"), (550, 480, 315, 785, "620 px")] as [(CGFloat, CGFloat, CGFloat, CGFloat, String)] {
            if persona.name == "Stick" && y < 900 { continue }       // he wouldn't
            out = [:]; lost = 0
            for i in 0..<80 {
                let b = Buddy(persona, world: world)
                b.drop(at: P(x: x, y: y))
                _ = settle(b)
                let d: CGFloat = i % 2 == 0 ? 1 : -1
                b.plan = [.walkTo(d > 0 ? hi : lo), .face(d), .hop(d)]
                var t: CGFloat = 0
                while b.mode != .air && t < 20 { b.update(dt, mouse: off); t += dt }
                if let how = settle(b) { out[how, default: 0] += 1 } else { lost += 1 }
            }
            report("hopped off a window \(name) up", out, lost)
            if !why.isEmpty { print("      heaps: \(why)"); why = [:] }
        }

        print(String(format: "  %@: most any limb stretched: %.0f%% while shaken about in the hand, %.0f%% otherwise; over 35%% in %d of %d frames",
                     persona.name, heldStrain * 100, strain * 100, long, frames))
        if strain > 0.5 { print("    worst: \(worst)") }
        if broke { print("  LEFT THE SCREEN or NaN"); failures += 1 }
        // a limb may snag for a frame as he goes past a window's edge, but it mustn't be something you'd see
        if heldStrain > 0.5 || long * 2000 > frames { print("  limbs stretch too far"); failures += 1 }
    }

    // what it costs
    let b = Buddy(TWIG, world: world)
    b.drop(at: P(x: 900, y: 200))
    let t0 = CFAbsoluteTimeGetCurrent()
    var n = 0
    for _ in 0..<200 { b.drop(at: P(x: 900, y: 200)); for _ in 0..<60 { b.update(dt, mouse: off); n += 1 } }
    print(String(format: "  one frame of ragdoll physics: %.1f µs", (CFAbsoluteTimeGetCurrent() - t0) / Double(n) * 1e6))
    return failures
}


/// Someone drags, then shakes, a window that one of them is hanging from or climbing: he should swing with a
/// gentle drag and stay on, and come off when it's shaken hard.
@MainActor func shaking() -> Int {
    print("hanging on while the window is moved:")
    let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169), floor = CGRect(x: 0, y: 39, width: 1800, height: 1081)
    let world = World()
    Buddy.speech = false
    let dt: CGFloat = 1 / 60, off = P(x: -5000, y: -5000)
    var failures = 0
    for persona in [STICK, TWIG] {
        for how in ["hanging", "climbing"] {
            var line = "  \(persona.name) \(how):"
            // amplitude (px), times a second: a slow drag, a brisk one, a shake, a hard shake
            for (amp, hz, name, mustStay, mustFall) in [(200, 0.3, "slow drag", true, false), (120, 0.8, "brisk drag", false, false),
                                                        (60, 2.5, "shake", false, false), (90, 4, "hard shake", false, true)] as [(CGFloat, CGFloat, String, Bool, Bool)] {
                var stayed = 0, sway: CGFloat = 0, why: [String: Int] = [:]
                let trials = 12
                for _ in 0..<trials {
                    var win = CGRect(x: 600, y: 730, width: 500, height: 320)       // its bottom edge 70 px above the floor
                    world.fake(screens: [screen], floors: [floor], wins: [(40, win)])
                    let b = Buddy(persona, world: world)
                    b.drop(at: P(x: how == "hanging" ? 850 : 1106, y: 1100))
                    for _ in 0..<200 { b.update(dt, mouse: off); b.plan = [.idle(100)] }
                    // get there the way he would himself
                    b.plan = how == "hanging" ? [.grabBar(40, P(x: 250, y: 320)), .dangle(100)] : [.walkTo(1106), .face(-1), .climbUp(40, 1, 1100)]
                    var t: CGFloat = 0
                    let want: Mode = how == "hanging" ? .hang : .climb
                    while b.mode != want && t < 6 { b.update(dt, mouse: off); t += dt }
                    for _ in 0..<40 { b.update(dt, mouse: off) }
                    guard b.mode == want else { print("    couldn't get \(how): \(b.mode) at \(b.pos)"); failures += 1; break }
                    if how == "climbing" { b.climbPause = 100 }      // stay put on the wall
                    else { b.plan = [.dangle(100)] }
                    var on = true
                    for i in 0..<(60 * 4) {
                        let tt = CGFloat(i) * dt
                        win.origin.x = 600 + amp * sin(2 * .pi * hz * tt)
                        if i % 2 == 0 { world.span = 1.0 / 30; world.fake(screens: [screen], floors: [floor], wins: [(40, win)]) }
                        b.update(dt, mouse: off)
                        if how == "hanging" { b.plan = [.dangle(100)] } else { b.climbPause = 100 }
                        if b.mode != want { on = false; why[b.mode == .air ? (b.lastTouch.hasPrefix("load") ? "load" : b.lastTouch) : "\(b.mode)", default: 0] += 1; break }
                        if let d = b.doll {
                            let hands = (d.p[Ragdoll.hand0] + d.p[Ragdoll.hand1]) * 0.5
                            sway = max(sway, abs(d.p[Ragdoll.hip].x - hands.x))
                        }
                        if !b.pos.x.isFinite { failures += 1; print("  NaN"); break }
                    }
                    if on { stayed += 1 }
                }
                line += String(format: "\n      %@: held on %d/%d, swung %.0f px", name, stayed, trials, sway) + (why.isEmpty ? "" : " \(why)")
                if mustStay && stayed < trials { failures += 1; line += " SHOULD HOLD ON;" }
                if mustFall && stayed > 0 { failures += 1; line += " SHOULD COME OFF;" }
                if mustStay && sway < 1.5 { failures += 1; line += " DIDN'T SWING;" }
            }
            print(line)
        }
    }
    return failures
}


/// Catching hold of window edges: falling past a window's side, and with a free hand while carried.
@MainActor func catching() -> Int {
    print("catching hold of window edges:")
    let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169), floor = CGRect(x: 0, y: 39, width: 1800, height: 1081)
    let win = CGRect(x: 600, y: 400, width: 500, height: 400)
    let world = World()
    world.fake(screens: [screen], floors: [floor], wins: [(40, win)])
    Buddy.speech = false
    let dt: CGFloat = 1 / 60, off = P(x: -5000, y: -5000)
    var failures = 0

    /// Pick him up by the head and carry it to `to` at `speed` px/s.
    func carry(_ b: Buddy, to: P, speed: CGFloat, strain: inout CGFloat) {
        while (b.grab - to).len > 0.5 {
            let d = to - b.grab
            b.grab = b.grab + d * min(1, speed * dt / d.len)
            b.update(dt, mouse: b.grab)
            if let doll = b.doll, b.handHold != nil { strain = max(strain, doll.stretch) }
        }
    }
    /// Run until he's on his feet somewhere. Returns where, or nil if he never is.
    func settle(_ b: Buddy, limit: CGFloat = 60) -> String? {
        var t: CGFloat = 0
        while t < limit {
            b.update(dt, mouse: off); t += dt
            if !b.pos.x.isFinite || !screen.insetBy(dx: -40, dy: -200).contains(b.pos) { return nil }
            if b.mode == .stand && t > 0.3 { return abs(b.pos.y - win.minY) < 3 ? "on top of the window" : b.pos.y > 1100 ? "on the floor" : "elsewhere" }
            if b.mode == .stand || b.mode == .walk { b.plan = [.idle(100)] }
        }
        return nil
    }

    for persona in [STICK, TWIG] {
        // let go of beside the window's right side, falling at different speeds
        for v0 in [0, 300, 600, 900] as [CGFloat] {
            var caught = 0, held = 0, out: [String: Int] = [:], lost = 0
            let trials = 60
            for _ in 0..<trials {
                let b = Buddy(persona, world: world)
                b.drop(at: P(x: 1300, y: 1100))
                _ = settle(b)
                b.grabbed(at: b.skel.head)
                b.noGrabUntil = b.clock + 1000
                var st: CGFloat = 0
                carry(b, to: P(x: win.maxX + rnd(11, 19), y: 330), speed: 900, strain: &st)
                for _ in 0..<50 { b.update(dt, mouse: b.grab) }
                b.noGrabUntil = 0
                let before = b.catches
                b.released(P(x: 0, y: v0))
                var t: CGFloat = 0, got = false
                while t < 2.5 { b.update(dt, mouse: off); t += dt; if b.catches > before { got = true }; if got && b.mode == .climb && b.doll == nil { break } }
                if got { caught += 1; if b.mode == .climb { held += 1 } }
                if let where_ = settle(b) { if got { out[where_, default: 0] += 1 } } else { lost += 1 }
            }
            print("  \(persona.name) dropped beside a window's side at \(Int(v0)) px/s: caught it \(caught)/\(trials), kept hold \(held); then ended \(out)" + (lost > 0 ? " NEVER GOT DOWN \(lost)" : ""))
            if lost > 0 { failures += 1 }
            if v0 == 0 && caught == 0 { failures += 1; print("    NEVER CATCHES") }
            if v0 == 0 && held * 2 < caught { failures += 1; print("    CAN'T KEEP HOLD") }
        }

        // flung sideways at the window's side, and tossed up past its bottom edge
        for (name, from, vel) in [("flung at its side at 500 px/s", P(x: 1190, y: 520), P(x: -500, y: -150)), ("flung at its side at 900 px/s", P(x: 1250, y: 520), P(x: -900, y: -150)),
                                  ("flung past under its bottom edge", P(x: 1250, y: 790), P(x: -700, y: -260)), ("tossed up past its bottom edge", P(x: 850, y: 860), P(x: 60, y: -700))] {
            var caught = 0, held = 0, lost = 0
            let trials = 60
            for _ in 0..<trials {
                let b = Buddy(persona, world: world)
                b.drop(at: P(x: 1300, y: 1100))
                _ = settle(b)
                b.grabbed(at: b.skel.head)
                b.noGrabUntil = b.clock + 1000
                var st: CGFloat = 0
                carry(b, to: from + P(x: rnd(-6, 6), y: rnd(-25, 25)), speed: 900, strain: &st)
                for _ in 0..<50 { b.update(dt, mouse: b.grab) }
                b.noGrabUntil = 0
                let before = b.catches
                b.released(vel)
                var t: CGFloat = 0, got = false
                while t < 2.5 { b.update(dt, mouse: off); t += dt; if b.catches > before { got = true }; if got && b.doll == nil { break } }
                if got { caught += 1; if b.mode == .climb || b.mode == .hang || b.mode == .pullUp { held += 1 } }
                if settle(b) == nil { lost += 1 }
            }
            print("  \(persona.name) \(name): caught it \(caught)/\(trials), kept hold \(held)" + (lost > 0 ? " NEVER GOT DOWN \(lost)" : ""))
            if lost > 0 { failures += 1 }
        }

        // carried by the head, slowly, across each edge of the window; then pulled on past it
        for (name, from, to) in [("its side", P(x: 1160, y: 600), P(x: 1040, y: 600)), ("its bottom edge", P(x: 850, y: 870), P(x: 850, y: 740)),
                                 ("its top edge", P(x: 850, y: 340), P(x: 850, y: 420))] {
            var grabs = 0, slips = 0, pulled = 0, strain: CGFloat = 0, stayed: [String: Int] = [:], lost = 0
            let trials = 60
            for _ in 0..<trials {
                let b = Buddy(persona, world: world)
                b.drop(at: P(x: 1300, y: 1100))
                _ = settle(b)
                b.grabbed(at: b.skel.head)
                b.noGrabUntil = b.clock + 1000
                var st: CGFloat = 0
                carry(b, to: from, speed: 900, strain: &st)
                for _ in 0..<40 { b.update(dt, mouse: b.grab) }
                b.noGrabUntil = 0
                // across the edge, stopping as soon as a hand has it
                while (b.grab - to).len > 0.5 && b.handHold == nil {
                    let d = to - b.grab
                    b.grab = b.grab + d * min(1, 120 * dt / d.len)
                    b.update(dt, mouse: b.grab)
                }
                guard b.handHold != nil else { b.released(.zero); if settle(b) == nil { lost += 1 }; continue }
                grabs += 1
                if grabs % 2 == 0 {
                    pulled += 1
                    // keep pulling: he should stretch out, then lose it
                    let away = (to - from).unit
                    carry(b, to: b.grab + away * 140, speed: 160, strain: &strain)
                    if b.handHold == nil { slips += 1 }
                    b.released(.zero)
                    if settle(b) == nil { lost += 1 }
                } else {
                    // let go of him: he should stay on the window
                    for _ in 0..<20 { b.update(dt, mouse: b.grab) }
                    b.released(.zero)
                    var t: CGFloat = 0, m = "fell"
                    var hauled = false
                    while t < 1.2 { b.update(dt, mouse: off); t += dt; if b.mode == .pullUp { hauled = true } }
                    if b.mode == .hang { m = "hanging" } else if b.mode == .climb { m = "on its side" }
                    let end = settle(b)
                    if hauled { m = end == "on top of the window" ? "pulled himself up" : "pull-up failed"; if end != "on top of the window" { failures += 1 } }
                    stayed[m, default: 0] += 1
                    if end == nil { lost += 1 }
                }
            }
            print(String(format: "  %@ carried across %@: a hand caught it %d/%d; pulled on, it slipped %d/%d (most stretch %.0f%%); let go of: %@",
                         persona.name, name, grabs, trials, slips, pulled, strain * 100, "\(stayed)") + (lost > 0 ? " NEVER GOT DOWN \(lost)" : ""))
            if lost > 0 { failures += 1 }
            if grabs == 0 { failures += 1; print("    NEVER GRABS") }
            if slips < pulled { failures += 1; print("    WON'T LET GO") }
            if strain > 0.5 { failures += 1; print("    STRETCHED TOO FAR") }
        }
    }
    return failures
}

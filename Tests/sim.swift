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
    var hooks = 0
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
        print("  used the grappling hook \(b.grapples) times")
        hooks += b.grapples
        if noticed * 10 < awake * 8 { print("  missed new windows"); failures += 1 }
        if maxSame.0 > 40 { print("  STUCK?"); failures += 1 }
        if (seen["climb"] ?? 0) == 0 { print("  never climbed"); failures += 1 }
        if heights.count < 3 { print("  hardly went anywhere"); failures += 1 }
    }
    if hooks == 0 { print("  neither ever used the grappling hook"); failures += 1 }
    failures += maximised()
    failures += physics()
    failures += shaking()
    failures += catching()
    failures += grappling()
    failures += ballGames()
    failures += quips()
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


/// The grappling hook: thrown up to a window's top or bottom edge, then up the rope.
@MainActor func grappling() -> Int {
    print("grappling hook:")
    let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169), floor = CGRect(x: 0, y: 39, width: 1800, height: 1081)
    let win = CGRect(x: 500, y: 700, width: 700, height: 300)       // top 420 px above the floor, bottom 120
    let world = World()
    Buddy.speech = false
    let dt: CGFloat = 1 / 60, off = P(x: -5000, y: -5000)
    var failures = 0
    func ready(_ persona: Persona) -> Buddy {
        world.fake(screens: [screen], floors: [floor], wins: [(40, win)])
        let b = Buddy(persona, world: world)
        b.drop(at: P(x: rnd(780, 1000), y: 1100))
        for _ in 0..<600 { b.update(dt, mouse: off); b.plan = [.idle(100)]; if b.mode == .stand { break } }
        for _ in 0..<20 { b.update(dt, mouse: off); b.plan = [.idle(100)] }
        return b
    }
    for persona in [STICK, TWIG] {
        for (name, kind, at) in [("top edge", 0, P(x: 900, y: 700)), ("bottom edge", 1, P(x: 900, y: 1000))] {
            var made = 0, time: CGFloat = 0, swing: CGFloat = 0
            let trials = 20
            for _ in 0..<trials {
                let b = ready(persona)
                b.plan = [.grapple(40, at - P(x: win.minX, y: win.minY), kind)]
                var t: CGFloat = 0, roped = false
                while t < 40 {
                    b.update(dt, mouse: off); t += dt
                    if b.mode == .rope { roped = true; swing = max(swing, abs(b.ropeA)) }
                    if !b.pos.x.isFinite { break }
                    if roped && (kind == 0 ? (b.mode == .stand && abs(b.pos.y - win.minY) < 2) : b.mode == .hang) { made += 1; time += t; break }
                }
            }
            print(String(format: "  %@ to a window's %@: got there %d/%d, in %.1f s on average, swinging up to %.0f°", persona.name, name, made, trials,
                         time / CGFloat(max(made, 1)), swing * 180 / .pi))
            if made < trials { failures += 1; print("    DIDN'T GET THERE") }
        }
        // the window goes while he's half way up, or is dragged about
        var fell = 0, rode = 0
        for k in 0..<20 {
            let b = ready(persona)
            b.plan = [.grapple(40, P(x: 400, y: 0), 0)]
            var t: CGFloat = 0, w = win, done = false
            while t < 60 {
                b.update(dt, mouse: off); t += dt
                if b.mode == .rope && b.ropeLen < 200 && !done {
                    if k % 2 == 0 { world.fake(screens: [screen], floors: [floor], wins: []); done = true }
                    else { w.origin.x += 60 * dt; world.span = 1.0 / 60; world.fake(screens: [screen], floors: [floor], wins: [(40, w)]) }
                }
                if k % 2 == 0, done, b.mode == .stand, b.pos.y > 1100 { fell += 1; break }
                if k % 2 == 1, b.mode == .stand, abs(b.pos.y - win.minY) < 2 { rode += 1; break }
                if b.mode == .stand || b.mode == .walk { if done || k % 2 == 1 { b.plan = [.idle(100)] } }
            }
        }
        print("  \(persona.name): window closed under the hook, he came down and got up \(fell)/10; window dragged along, he still got to the top \(rode)/10")
        if fell < 10 || rode < 10 { failures += 1; print("    LOST HIM") }
    }
    return failures
}

/// The ball: does it bounce and come to rest, go with its window, and do they play with it?
@MainActor func ballGames() -> Int {
    print("the ball:")
    let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169), floor = CGRect(x: 0, y: 39, width: 1800, height: 1081)
    var win = CGRect(x: 500, y: 700, width: 700, height: 300)
    let world = World()
    world.fake(screens: [screen], floors: [floor], wins: [(40, win)])
    Buddy.speech = false
    let dt: CGFloat = 1 / 60, off = P(x: -5000, y: -5000)
    var failures = 0
    func bad(_ why: String) { failures += 1; print("    \(why)") }

    // dropped from a height: a few bounces, then still
    var ball = Ball(world: world, at: P(x: 250, y: 600))
    ball.kick(P(x: 110, y: 0))
    var bounces = 0, t: CGFloat = 0, was: CGFloat = 0
    while !ball.asleep && t < 20 { ball.update(dt); t += dt; if was > 0 && ball.vel.y < 0 { bounces += 1 }; was = ball.vel.y }
    print(String(format: "  dropped 500 px: %d bounces, at rest after %.1f s on the floor: %@", bounces, t, abs(ball.pos.y + Ball.r - 1120) < 0.5 ? "yes" : "NO"))
    if !ball.asleep || bounces < 3 || abs(ball.pos.y + Ball.r - 1120) > 0.5 { bad("BAD BOUNCE") }

    // on a window: it goes with the window, is thrown off by a jerk, and falls when the window closes
    ball = Ball(world: world, at: P(x: 850, y: 600))
    t = 0
    while !ball.asleep && t < 20 { ball.update(dt); t += dt }
    let onTop = abs(ball.pos.y + Ball.r - win.minY) < 0.5
    let x0 = ball.pos.x
    for _ in 0..<120 { win.origin.x += 100 * dt; world.span = 1.0 / 60; world.fake(screens: [screen], floors: [floor], wins: [(40, win)]); ball.update(dt) }
    let rode = ball.asleep && abs(ball.pos.x - x0 - 200) < 1
    win.origin.x -= 160; world.fake(screens: [screen], floors: [floor], wins: [(40, win)]); ball.update(dt)
    let jolted = !ball.asleep
    t = 0
    while !ball.asleep && t < 20 { ball.update(dt); t += dt }
    world.fake(screens: [screen], floors: [floor], wins: [])
    t = 0
    ball.update(dt)
    while !ball.asleep && t < 20 { ball.update(dt); t += dt }
    let down = ball.asleep && abs(ball.pos.y + Ball.r - 1120) < 0.5
    print("  on a window: came to rest on top \(onTop ? "yes" : "NO"), went with it when dragged \(rode ? "yes" : "NO"), knocked loose by a jerk \(jolted ? "yes" : "NO"), fell to the floor when it closed \(down ? "yes" : "NO")")
    if !(onTop && rode && jolted && down) { bad("BALL AND WINDOW") }

    for persona in [STICK, TWIG] {
        // ten minutes on the floor with the ball
        world.fake(screens: [screen], floors: [floor], wins: [(40, CGRect(x: 500, y: 700, width: 700, height: 300))])
        let b = Buddy(persona, world: world)
        b.drop(at: P(x: 300, y: 1100))
        ball = Ball(world: world, at: P(x: 420, y: 900))
        world.ball = ball
        var stuck: CGFloat = 0, worst: CGFloat = 0, awake = 0, frames = 0, lost = false
        for _ in 0..<(60 * 60 * 10) {
            ball.update(dt)
            b.update(dt, mouse: off)
            if ball.moving { b.meet(ball); awake += 1 }
            frames += 1
            if !ball.pos.x.isFinite || !screen.insetBy(dx: -5, dy: -5).contains(ball.pos) || !b.pos.x.isFinite { lost = true; break }
            if b.mode == .kick { stuck += dt; worst = max(worst, stuck) } else { stuck = 0 }
        }
        print("  \(persona.name), ten minutes with it: \(b.kicks) kicks, \(b.headers) headers, knocked staggering \(b.knocks) times; the ball was moving \(awake * 100 / max(frames, 1))% of the time")
        if lost { bad("LOST THE BALL OR HIM") }
        if b.kicks == 0 { bad("NEVER KICKED IT") }
        if worst > 1 { bad("STUCK KICKING") }

        // thrown hard at him: it should bounce off and send him staggering; lobbed onto his head: he should head it
        var knocked = 0, headed = 0, up = 0
        for k in 0..<40 {
            let c = Buddy(persona, world: world)
            c.drop(at: P(x: 300, y: 1100))
            for _ in 0..<600 { c.update(dt, mouse: off); c.plan = [.idle(100)]; if c.mode == .stand { break } }
            for _ in 0..<20 { c.update(dt, mouse: off); c.plan = [.idle(100)] }
            let lob = k % 2 == 1
            ball = Ball(world: world, at: lob ? P(x: c.skel.head.x, y: c.skel.head.y - 120) : P(x: c.pos.x - 220, y: c.pos.y - 28))
            world.ball = ball
            ball.kick(lob ? P(x: 0, y: 50) : P(x: 900, y: -60))
            var tt: CGFloat = 0
            while tt < 12 {
                ball.update(dt); c.update(dt, mouse: off); if ball.moving { c.meet(ball) }; tt += dt
                if c.mode == .stand || c.mode == .walk { c.plan = [.idle(100)] }
                if tt > 4 && c.mode == .stand { break }
            }
            if c.knocks > 0 && !lob { knocked += 1 }
            if c.headers > 0 { headed += 1 }
            if c.support != nil && ![.tumble, .stumble, .getUp, .air, .held].contains(c.mode) { up += 1 }
        }
        print("  \(persona.name): thrown hard at him, knocked staggering \(knocked)/20; lobbed onto his head, headed it \(headed)/20; on his feet again afterwards \(up)/40")
        if knocked < 10 { bad("BALL GOES THROUGH HIM") }
        if headed == 0 { bad("NEVER HEADS IT") }
        if up < 40 { bad("DIDN'T GET UP") }
    }
    world.ball = nil
    return failures
}


/// What they say: is every line sayable, do app names sort into the right kind, and over half an hour on a desktop
/// of named windows do they talk about what's there, without repeating themselves or talking all the time?
@MainActor func quips() -> Int {
    print("quips:")
    var failures = 0
    func bad(_ why: String) { failures += 1; print("    \(why)") }

    // the book
    var total = 0, longest = ""
    let known = ["app", "n", "n1", "wins", "apps", "top", "topn", "front", "time", "day", "part", "pct", "screens", "hours", "other", "throws"]
    for (pool, voices) in Quips.book {
        for (v, lines) in voices.enumerated() {
            if lines.isEmpty { bad("NOTHING FOR \(v == 0 ? "Stick" : "Twig") IN '\(pool)'") }
            total += lines.count
            for l in lines {
                if l.count > longest.count { longest = l }
                var rest = l[...]
                while let a = rest.firstIndex(of: "{") {
                    guard let b = rest[a...].firstIndex(of: "}") else { bad("UNCLOSED { IN '\(l)'"); break }
                    if !known.contains(String(rest[rest.index(after: a)..<b])) { bad("UNKNOWN PLACEHOLDER IN '\(l)'") }
                    rest = rest[rest.index(after: b)...]
                }
            }
        }
    }
    for (kind, _) in Quips.kinds where Quips.book["on " + kind] == nil { bad("NO LINES FOR \(kind) APPS") }
    print("  \(total) lines in \(Quips.book.count) pools; the longest is \(longest.count) characters")
    if longest.count > 66 { bad("TOO LONG FOR A BUBBLE: \(longest)") }

    // app names
    let apps: [(String, String, String?)] = [
        ("Google Chrome", "browser", "Chrome"), ("Safari", "browser", "Safari"), ("Arc", "browser", "Arc"), ("Search", "any", "Search"), ("Monarch", "any", "Monarch"),
        ("Code", "code", "VS Code"), ("Xcode", "code", "Xcode"), ("Cursor", "code", "Cursor"), ("iTerm2", "terminal", "iTerm"), ("Terminal", "terminal", "Terminal"),
        ("Microsoft Teams", "call", "Teams"), ("zoom.us", "call", "Zoom"), ("Slack", "chat", "Slack"), ("Messages", "chat", "Messages"), ("Mail", "mail", "Mail"),
        ("Microsoft Outlook", "mail", "Outlook"), ("Music", "music", "Music"), ("Spotify", "music", "Spotify"), ("TV", "video", "TV"), ("Finder", "files", "Finder"),
        ("Claude", "ai", "Claude"), ("ChatGPT", "ai", "ChatGPT"), ("Adobe Photoshop 2025", "design", "Photoshop"), ("Figma", "design", "Figma"),
        ("System Settings", "settings", "System Settings"), ("Activity Monitor", "monitor", "Activity Monitor"), ("Microsoft Excel", "sheets", "Excel"),
        ("Numbers", "sheets", "Numbers"), ("Keynote", "slides", "Keynote"), ("Pages", "docs", "Pages"), ("Notes", "notes", "Notes"), ("Calendar", "calendar", "Calendar"),
        ("Things", "tasks", "Things"), ("Linear", "tasks", "Linear"), ("Preview", "preview", "Preview"), ("1Password", "passwords", "1Password"),
        ("Calculator", "calc", "Calculator"), ("Maps", "maps", "Maps"), ("Photos", "photos", "Photos"), ("GitHub Desktop", "git", "GitHub"),
        ("Some Extremely Long Application Name Here", "any", nil), ("Mailchimp", "any", "Mailchimp"),
    ]
    var wrong = 0
    for (name, kind, said) in apps where Quips.kind(of: name) != kind || Quips.tidy(name) != said {
        wrong += 1
        print("    \(name): sorted as \(Quips.kind(of: name)), called \(Quips.tidy(name) ?? "nothing"); wanted \(kind), \(said ?? "nothing")")
    }
    print("  \(apps.count - wrong)/\(apps.count) app names sorted and tidied as expected")
    if wrong > 0 { bad("APP NAMES") }

    // particular moments
    var s = Scene()
    s.app = "Chrome"; s.kind = "browser"; s.sameApp = 6; s.windows = 11; s.apps = 7; s.top = ("Chrome", 6); s.front = "Xcode"
    s.hour = 23; s.weekday = 6; s.time = "11:40"; s.day = "Friday"; s.battery = (12, false); s.other = ("Twig", true); s.ball = true
    s.thrown = 9; s.minutes = 200; s.height = 600; s.screens = 2; s.width = 900; s.screenWidth = 1800
    Quips.recent = []
    var seen = Set<String>()
    for m in [Moment.idle, .on, .arrive, .hang, .opened, .closed, .moved, .wake, .spawn, .reply] {
        for v in 0..<2 {
            guard let l = Quips.line(m, s, voice: v) else { bad("NOTHING TO SAY FOR \(m) (\(v))"); continue }
            if l.contains("{") || l.contains("}") { bad("UNFILLED: \(l)") }
            if m == .idle || m == .opened || m == .hang { print("    \(m.rawValue), \(v == 0 ? "Stick" : "Twig"): \(l)") }
        }
    }
    // late on a Friday with the battery nearly flat and eleven windows: does he mention any of that?
    Quips.recent = []
    for _ in 0..<60 { if let l = Quips.line(.idle, s, voice: 0) { seen.insert(l) } }
    let aware = seen.filter { $0.contains("12%") || $0.contains("11:40") || $0.contains("Friday") || $0.contains("11 windows") || $0.contains("Chrome") || $0.contains("Twig") }
    print("  late on a Friday, 12% battery, 11 windows: \(seen.count) different remarks in 60, \(aware.count) of them about exactly that")
    if seen.count < 30 || aware.count < 10 { bad("NOT VERY OBSERVANT") }
    // with no app and nothing special, there is still something to say
    Quips.recent = []
    if Quips.line(.idle, Scene(), voice: 1) == nil { bad("SPEECHLESS ON AN EMPTY DESKTOP") }
    if Quips.line(.opened, Scene(), voice: 1) != nil { bad("NAMED AN APP HE CAN'T KNOW") }

    // half an hour on a desktop of named windows
    let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169), floor = CGRect(x: 0, y: 39, width: 1800, height: 1081)
    let wins: [(Int, CGRect)] = [(1, CGRect(x: 200, y: 600, width: 700, height: 400)), (2, CGRect(x: 700, y: 420, width: 700, height: 500)),
                                 (3, CGRect(x: 1460, y: 700, width: 300, height: 420)), (4, CGRect(x: 60, y: 300, width: 420, height: 240))]
    let names = [1: "Google Chrome", 2: "Xcode", 3: "Slack", 4: "Music"]
    let dt: CGFloat = 1 / 60, off = P(x: -5000, y: -5000)
    for persona in [STICK, TWIG] {
        let world = World()
        world.fake(screens: [screen], floors: [floor], wins: wins, names: names)
        Buddy.speech = true
        Quips.recent = []
        let b = Buddy(persona, world: world)
        b.drop(at: P(x: 400, y: 1100))
        var talking = 0, frames = 0, overflow = 0
        var lines: [String] = [], last = ""
        for _ in 0..<(60 * 60 * 30) {
            b.update(dt, mouse: off); frames += 1
            if let t = b.bubble?.text, t != last { lines.append(t) }
            last = b.bubble?.text ?? ""
            if let bub = b.bubble { talking += 1; if bub.size.height > 80 { overflow += 1 } }
        }
        let named = lines.filter { l in ["Chrome", "Xcode", "Slack", "Music"].contains { l.contains($0) } }.count
        var repeats = 0
        for (i, l) in lines.enumerated() where lines[max(0, i - 12)..<i].contains(l) { repeats += 1 }
        print("  \(persona.name), half an hour on Chrome, Xcode, Slack and Music: spoke \(lines.count) times (\(b.remarks) unprompted), \(Set(lines).count) different lines, \(named) naming an app; a bubble was up \(talking * 100 / frames)% of the time; repeated within 12 lines: \(repeats)")
        for l in lines.prefix(6) { print("      \(l)") }
        if lines.contains(where: { $0.contains("{") }) { bad("UNFILLED LINE") }
        if b.remarks < 10 || b.remarks > 40 { bad("TALKS TOO LITTLE OR TOO MUCH") }
        if named < 5 { bad("NEVER MENTIONS THE APPS") }
        if repeats > 2 { bad("REPEATS HIMSELF") }
        if talking * 100 / frames > 15 { bad("NEVER SHUTS UP") }
        if overflow > 0 { bad("A BUBBLE TOO TALL") }
    }
    Buddy.speech = false
    return failures
}

import AppKit

/// Something horizontal: the visible part of a window's top edge, a screen's floor, a shelf inside a
/// window (the bottom of a toolbar, the top of a pane), or, in `World.bars`, a window's bottom edge to hang from.
struct Ledge {
    var y: CGFloat
    var x0: CGFloat
    var x1: CGFloat
    var owner: Int      // window number, or -(screen index + 1) for a floor
    var floor: Bool
    var inner = false   // inside a window, found through Accessibility
}

/// Something to climb: the visible part of a window's side, or a divider inside a window.
struct Wall {
    var x: CGFloat
    var y0: CGFloat     // top of the visible stretch
    var y1: CGFloat     // bottom of it
    var owner: Int
    var out: CGFloat    // -1: the climber hangs on the left of the edge, +1: on the right
    var inner = false
}

/// Edges inside one window, relative to its top left corner.
struct UIEdges {
    var ledges: [(y: CGFloat, x0: CGFloat, x1: CGFloat)] = []
    var walls: [(x: CGFloat, y0: CGFloat, y1: CGFloat, out: CGFloat)] = []
}

/// The desktop as the buddies see it. Global coordinates, origin at the top left
/// of the main display, y pointing down (the same as CGWindowList).
@MainActor
final class World {
    static let inset: CGFloat = 12          // keep off the rounded window corners

    struct Change {
        let id: Int
        let old: CGRect?     // nil: it just appeared
        let new: CGRect?     // nil: it closed, minimised or left this Space
        let raised: Bool     // it came to the front
    }

    private(set) var rects: [Int: CGRect] = [:]
    private(set) var pids: [Int: pid_t] = [:]
    private(set) var order: [Int] = []              // window numbers, front to back
    /// What changed in the last refresh: windows that appeared, moved, resized, came to the front or went away.
    private(set) var changes: [Change] = []
    private(set) var front: Int?
    /// Seconds between the last two refreshes: how long a window had to move as far as it did.
    var span: CGFloat = 1.0 / 30
    /// Which app each window belongs to, by window number. The app's name is all that is read: never a window's title or what is in it.
    /// Names of windows that have closed are kept a while, so they can remark on what just went.
    private(set) var names: [Int: String] = [:]
    /// Seconds since the mouse or keyboard was last touched, and whether one of them is talking (so they don't talk over each other).
    var userIdle: Double = 0
    var talking = false
    /// The ball, if there is one out.
    var ball: Ball?
    private var built = false

    private(set) var ledges: [Ledge] = []
    private(set) var bars: [Ledge] = []
    private(set) var walls: [Wall] = []
    private(set) var screens: [CGRect] = []
    private(set) var floors: [CGRect] = []
    private(set) var primaryH: CGFloat = 0
    /// Edges inside windows, from the Accessibility scanner, keyed by window number.
    var ui: [Int: UIEdges] = [:]
    private let me = Int(getpid())

    init() { refreshScreens(); refresh() }

    func refreshScreens() {
        let all = NSScreen.screens
        guard let primary = all.first else { return }
        primaryH = primary.frame.height
        screens = all.map { cg($0.frame) }
        floors = all.map { cg($0.visibleFrame) }
    }

    func cg(_ r: NSRect) -> CGRect { CGRect(x: r.minX, y: primaryH - r.maxY, width: r.width, height: r.height) }
    func cg(_ p: NSPoint) -> P { P(x: p.x, y: primaryH - p.y) }

    func refresh() {
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { return }

        // Ordinary app windows, front to back.
        var wins: [(Int, CGRect)] = []
        var ps: [Int: pid_t] = [:]
        var ns: [Int: String] = [:]
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? Int, pid != me,
                  let id = w[kCGWindowNumber as String] as? Int,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd as CFDictionary) else { continue }
            if let a = w[kCGWindowAlpha as String] as? Double, a < 0.2 { continue }
            if r.width < 140 || r.height < 70 { continue }
            wins.append((id, r))
            ps[id] = pid_t(pid)
            if let n = w[kCGWindowOwnerName as String] as? String { ns[id] = n }
        }
        pids = ps
        if names.count > 300 { names = ns } else { names.merge(ns) { _, new in new } }
        build(wins)
    }

    /// For tests: a made-up desktop.
    func fake(screens: [CGRect], floors: [CGRect], wins: [(Int, CGRect)], ui: [Int: UIEdges] = [:], names: [Int: String] = [:]) {
        self.names.merge(names) { _, new in new }
        self.screens = screens
        self.floors = floors
        self.ui = ui
        build(wins)
    }

    /// Work out ledges, bars and walls from windows listed front to back.
    private func build(_ wins: [(Int, CGRect)]) {
        var rs: [Int: CGRect] = [:]
        var ls: [Ledge] = [], bs: [Ledge] = [], ws: [Wall] = []
        for (i, f) in floors.enumerated() {
            ls.append(Ledge(y: f.maxY, x0: f.minX + 8, x1: f.maxX - 8, owner: -(i + 1), floor: true))
        }

        for (i, (id, r)) in wins.enumerated() {
            rs[id] = r
            let front = wins[0..<i].map { $0.1 }

            // a horizontal edge at y, minus whatever in front covers the line just above it
            func shelf(_ y: CGFloat, _ x0: CGFloat, _ x1: CGFloat, inner: Bool) {
                guard let s = screens.first(where: { $0.minY <= y && y < $0.maxY && $0.maxX > x0 && $0.minX < x1 }),
                      let fl = floors.first(where: { $0.intersects(s) }),
                      y >= s.minY + 46, y <= fl.maxY - 30 else { return }
                var ivs: [(CGFloat, CGFloat)] = [(max(x0, s.minX + 4), min(x1, s.maxX - 4))]
                for q in front where q.minY < y - 1 && q.maxY > y - 1 { ivs = cut(ivs, q.minX - 2, q.maxX + 2) }
                for (a, b) in ivs where b - a >= 26 { ls.append(Ledge(y: y, x0: a, x1: b, owner: id, floor: false, inner: inner)) }
            }
            // a vertical edge at x, minus whatever in front covers it or the climber beside it
            func side(_ x: CGFloat, _ y0: CGFloat, _ y1: CGFloat, _ out: CGFloat, inner: Bool) {
                guard screens.contains(where: { x > $0.minX + 4 && x < $0.maxX - 4 }) else { return }
                let lo = out < 0 ? x - 9 : x - 3, hi = out < 0 ? x + 3 : x + 9
                var vs: [(CGFloat, CGFloat)] = [(y0, y1)]
                for q in front where q.maxX > lo && q.minX < hi { vs = cut(vs, q.minY - 4, q.maxY + 4) }
                for (a, b) in vs where b - a >= 30 { ws.append(Wall(x: x, y0: a, y1: b, owner: id, out: out, inner: inner)) }
            }

            shelf(r.minY, r.minX + Self.inset, r.maxX - Self.inset, inner: false)
            side(r.minX, r.minY + 10, r.maxY - 10, -1, inner: false)
            side(r.maxX, r.minY + 10, r.maxY - 10, 1, inner: false)

            // the bottom edge, to hang from: needs room underneath for a dangling body
            let by = r.maxY
            if let s = screens.first(where: { $0.minY <= by && by < $0.maxY && $0.maxX > r.minX && $0.minX < r.maxX }),
               let fl = floors.first(where: { $0.intersects(s) }), by >= s.minY + 60, by <= fl.maxY - 55 {
                var ivs: [(CGFloat, CGFloat)] = [(max(r.minX, s.minX) + Self.inset, min(r.maxX, s.maxX) - Self.inset)]
                for q in front where q.minY < by + 2 && q.maxY > by - 2 { ivs = cut(ivs, q.minX - 2, q.maxX + 2) }
                for (a, b) in ivs where b - a >= 30 { bs.append(Ledge(y: by, x0: a, x1: b, owner: id, floor: false)) }
            }

            // edges inside the window, if Accessibility has told us about them
            if let e = ui[id] {
                for l in e.ledges where l.y > 24 && l.y < r.height - 30 {
                    shelf(r.minY + l.y, r.minX + max(l.x0, 6), r.minX + min(l.x1, r.width - 6), inner: true)
                }
                for w in e.walls where w.x > 16 && w.x < r.width - 16 {
                    let y0 = max(w.y0, 24), y1 = min(w.y1, r.height - 4)
                    if y1 - y0 > 40 { side(r.minX + w.x, r.minY + y0, r.minY + y1, w.out, inner: true) }
                }
            }
        }

        var ch: [Change] = []
        if built {
            let newFront = wins.first?.0
            for (id, r) in wins {
                let raised = id == newFront && newFront != front
                if let o = rects[id] {
                    let moved = abs(o.minX - r.minX) > 3 || abs(o.minY - r.minY) > 3 || abs(o.width - r.width) > 3 || abs(o.height - r.height) > 3
                    if moved || raised { ch.append(Change(id: id, old: o, new: r, raised: raised)) }
                } else {
                    ch.append(Change(id: id, old: nil, new: r, raised: raised))
                }
            }
            for (id, o) in rects where rs[id] == nil { ch.append(Change(id: id, old: o, new: nil, raised: false)) }
        }
        built = true
        front = wins.first?.0
        order = wins.map { $0.0 }
        for id in ui.keys where rs[id] == nil { ui[id] = nil }
        changes = ch
        rects = rs
        ledges = ls
        bars = bs
        walls = ws
    }

    /// A reference point that moves with the owner, for riding along.
    func origin(of owner: Int) -> P? {
        if owner < 0 {
            let i = -owner - 1
            return i < floors.count ? P(x: 0, y: floors[i].maxY) : nil
        }
        return rects[owner]?.origin
    }

    func rect(_ owner: Int) -> CGRect? { owner >= 0 ? rects[owner] : nil }

    func ledge(owner: Int, x: CGFloat, y: CGFloat, slack: CGFloat = 3) -> Ledge? {
        ledges.first { $0.owner == owner && abs($0.y - y) < 2.5 && x >= $0.x0 - slack && x <= $0.x1 + slack }
    }

    func bar(owner: Int, x: CGFloat, y: CGFloat, slack: CGFloat = 3) -> Ledge? {
        bars.first { $0.owner == owner && abs($0.y - y) < 2.5 && x >= $0.x0 - slack && x <= $0.x1 + slack }
    }

    /// The wall of `owner` on side `out`, close to x, covering height y.
    func wall(owner: Int, out: CGFloat, nearX x: CGFloat, y: CGFloat) -> Wall? {
        walls.first { $0.owner == owner && $0.out == out && abs($0.x - x) < 10 && y >= $0.y0 - 3 && y <= $0.y1 + 3 }
    }

    /// The ledge to pull up onto at the top of a wall: one crossing its top, with room to stand beside it.
    func ledgeAbove(_ w: Wall) -> Ledge? {
        let sx = w.x - w.out * Self.inset
        return ledges.filter { !$0.floor && $0.y >= w.y0 - 16 && $0.y <= w.y0 + 4 && sx >= $0.x0 - 3 && sx <= $0.x1 + 3 }
            .min { $0.y < $1.y }
    }

    /// Walls he could lower himself down from ledge L: their top is at L's height and he can stand beside it on L.
    func wallsDown(from L: Ledge) -> [Wall] {
        guard !L.floor else { return [] }
        return walls.filter { w in
            let sx = w.x - w.out * Self.inset
            return w.y0 >= L.y - 4 && w.y0 <= L.y + 16 && w.y1 - w.y0 > 40 && sx >= L.x0 - 3 && sx <= L.x1 + 3
        }
    }

    /// The highest ledge under x whose height lies between a and b.
    func landing(x: CGFloat, from a: CGFloat, to b: CGFloat) -> Ledge? {
        var best: Ledge?
        for l in ledges where x >= l.x0 - 2 && x <= l.x1 + 2 && l.y >= a - 0.5 && l.y <= b {
            if best == nil || l.y < best!.y { best = l }
        }
        return best
    }

    /// The screen a point is on, or the nearest one.
    func area(at p: P) -> CGRect {
        if let s = screens.first(where: { $0.contains(p) }) { return s }
        if let s = screens.first(where: { p.x >= $0.minX && p.x < $0.maxX }) { return s }
        return screens.min(by: { abs($0.midX - p.x) < abs($1.midX - p.x) }) ?? CGRect(x: 0, y: 0, width: 800, height: 600)
    }

    var lowest: CGFloat { screens.map { $0.maxY }.max() ?? 1000 }
}

import AppKit
import ApplicationServices

/// Finds hard edges inside other apps' windows through the Accessibility API: the bottom of a toolbar
/// becomes a shelf, a split-view divider or the side of a sidebar becomes a wall.
/// Needs the Accessibility permission (System Settings → Privacy & Security → Accessibility).
@MainActor
final class UIScanner {
    private let queue = DispatchQueue(label: "deskbuddy.accessibility", qos: .utility)
    private var busy = false
    private var last: [Int: (at: CFTimeInterval, size: CGSize)] = [:]
    /// What the last look at each window found: nil edges if it couldn't be read at all.
    private(set) var found: [Int: (edges: Int?, nodes: Int)] = [:]
    /// Set to a file to have every scan described in it (roles and sizes only), for working out why an app gives nothing.
    var log: URL?

    /// One line for the menu, so it's plain whether this is doing anything.
    func status(world: World) -> String {
        let seen = found.filter { world.rects[$0.key] != nil }
        if seen.isEmpty { return "Nothing looked at yet: it reads windows near them" }
        let edges = seen.values.reduce(0) { $0 + ($1.edges ?? 0) }
        let with = seen.values.filter { ($0.edges ?? 0) > 0 }.count
        let unread = seen.values.filter { $0.edges == nil }.count
        var s = edges == 0 ? "No edges found in \(seen.count) window\(seen.count == 1 ? "" : "s") nearby"
                           : "\(edges) edge\(edges == 1 ? "" : "s") found, in \(with) of \(seen.count) window\(seen.count == 1 ? "" : "s") nearby"
        if unread > 0 { s += " (\(unread) unreadable)" }
        return s
    }

    static var trusted: Bool { AXIsProcessTrusted() }

    /// Shows the system's "allow Desk Buddy to use accessibility features" prompt, if it hasn't been allowed.
    static func ask() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Scan at most one window at a time, the one most overdue: never scanned, resized, or not for a few seconds.
    func tick(world: World, near points: [P]) {
        guard !busy, !points.isEmpty else { return }
        let now = CACurrentMediaTime()
        let area = { (r: CGRect) in points.contains { r.insetBy(dx: -500, dy: -500).contains($0) } }
        var due: (id: Int, pid: pid_t, rect: CGRect, at: CFTimeInterval)?
        for id in world.order.prefix(10) {
            guard let r = world.rects[id], let pid = world.pids[id], area(r) else { continue }
            let l = last[id]
            let stale = l == nil || now - l!.at > 3 || abs(l!.size.width - r.width) > 2 || abs(l!.size.height - r.height) > 2
            if stale && (due == nil || (l?.at ?? 0) < due!.at) { due = (id, pid, r, l?.at ?? 0) }
        }
        guard let d = due else { return }
        busy = true
        last[d.id] = (now, d.rect.size)
        for id in last.keys where world.rects[id] == nil { last[id] = nil; found[id] = nil }
        let log = self.log
        queue.async {
            var nodes = 0, roles: [String: Int] = [:]
            let edges = UIScanner.scan(pid: d.pid, rect: d.rect, nodes: &nodes, roles: &roles)
            if let log {
                let app = NSRunningApplication(processIdentifier: d.pid)?.localizedName ?? "pid \(d.pid)"
                let what = edges.map { "\($0.ledges.count) shelves, \($0.walls.count) walls" } ?? "COULD NOT BE READ"
                let top = roles.sorted { $0.value > $1.value }.prefix(14).map { "\($0.key) \($0.value)" }.joined(separator: ", ")
                let line = "\(app), window \(Int(d.rect.width))x\(Int(d.rect.height)): \(nodes) elements read, \(what). \(top)\n"
                if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
                else { try? line.write(to: log, atomically: true, encoding: .utf8) }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.busy = false
                    self.found[d.id] = (edges.map { $0.ledges.count + $0.walls.count }, nodes)
                    if let e = edges { world.ui[d.id] = e }
                }
            }
        }
    }

    func forgetAll(world: World) {
        last.removeAll()
        found.removeAll()
        world.ui.removeAll()
    }

    // MARK: - reading another app's window (runs on the background queue)

    nonisolated private static func value(_ e: AXUIElement, _ attr: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success ? v : nil
    }

    nonisolated private static func frame(_ pos: AnyObject?, _ size: AnyObject?) -> CGRect? {
        guard let pos, let size, CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard AXValueGetValue(pos as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }

    /// The edges inside the window of `pid` whose frame is `rect`, relative to its top left corner.
    /// nil if the window couldn't be read at all.
    nonisolated static func scan(pid: pid_t, rect: CGRect) -> UIEdges? {
        var n = 0, r: [String: Int] = [:]
        return scan(pid: pid, rect: rect, nodes: &n, roles: &r)
    }

    nonisolated static func scan(pid: pid_t, rect: CGRect, nodes: inout Int, roles: inout [String: Int]) -> UIEdges? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let wins = value(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        guard let win = wins.first(where: { w in
            guard let f = frame(value(w, kAXPositionAttribute), value(w, kAXSizeAttribute)) else { return false }
            return abs(f.minX - rect.minX) < 4 && abs(f.minY - rect.minY) < 4 && abs(f.width - rect.width) < 4
        }) else { return nil }

        var e = UIEdges()
        let W = rect.width, H = rect.height
        let attrs = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute] as CFArray
        var todo: [(AXUIElement, Int)] = [(win, 0)]
        var seen = 0
        while !todo.isEmpty && seen < 700 {
            let (el, depth) = todo.removeFirst()
            seen += 1
            var out: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(el, attrs, [], &out) == .success,
                  let vals = out as? [AnyObject], vals.count == 4 else { continue }
            let role = vals[0] as? String ?? ""
            nodes += 1
            roles[role.isEmpty ? "(no role)" : role, default: 0] += 1
            if depth > 0, let f = frame(vals[1], vals[2]) {
                let r = f.offsetBy(dx: -rect.minX, dy: -rect.minY).intersection(CGRect(x: 0, y: 0, width: W, height: H))
                if !r.isNull && r.width > 0 && r.height > 0 {
                    switch role {
                    case "AXToolbar", "AXTabGroup":
                        if r.width > 120 && r.maxY > 30 && r.maxY < H - 40 { e.ledges.append((r.maxY, r.minX, r.maxX)) }
                    case "AXSplitter":
                        if r.height > r.width && r.height > 60 {
                            e.walls.append((r.minX, r.minY, r.maxY, -1))
                            e.walls.append((r.maxX, r.minY, r.maxY, 1))
                        } else if r.width > 100 {
                            e.ledges.append((r.minY, r.minX, r.maxX))
                        }
                    case "AXScrollArea":
                        if r.width > 100 && r.height > 80 {
                            if r.minY > 30 { e.ledges.append((r.minY, r.minX, r.maxX)) }
                            if r.minX > 20 { e.walls.append((r.minX, r.minY, r.maxY, -1)) }
                            if r.maxX < W - 20 { e.walls.append((r.maxX, r.minY, r.maxY, 1)) }
                        }
                    default: break
                    }
                }
            }
            // don't wander into web pages or the contents of lists: plenty of nodes, no useful edges
            if ["AXWebArea", "AXTable", "AXOutline", "AXList", "AXBrowser", "AXTextArea", "AXCollection"].contains(role) || depth >= 10 { continue }
            if let kids = vals[3] as? [AXUIElement] { for k in kids.prefix(80) { todo.append((k, depth + 1)) } }
        }
        return merged(e)
    }

    /// Join edges that are really the same line (nested panes report the same boundary several times).
    nonisolated private static func merged(_ e: UIEdges) -> UIEdges {
        var out = UIEdges()
        for l in e.ledges.sorted(by: { $0.y < $1.y }) {
            if let i = out.ledges.firstIndex(where: { abs($0.y - l.y) < 4 && $0.x0 < l.x1 + 4 && l.x0 < $0.x1 + 4 }) {
                out.ledges[i] = (out.ledges[i].y, min(out.ledges[i].x0, l.x0), max(out.ledges[i].x1, l.x1))
            } else { out.ledges.append(l) }
        }
        for w in e.walls.sorted(by: { $0.x < $1.x }) {
            if let i = out.walls.firstIndex(where: { $0.out == w.out && abs($0.x - w.x) < 4 && $0.y0 < w.y1 + 4 && w.y0 < $0.y1 + 4 }) {
                out.walls[i] = (out.walls[i].x, min(out.walls[i].y0, w.y0), max(out.walls[i].y1, w.y1), w.out)
            } else { out.walls.append(w) }
        }
        return out
    }
}

import AppKit

typealias P = CGPoint

extension CGPoint {
    static func + (a: P, b: P) -> P { P(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: P, b: P) -> P { P(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: P, k: CGFloat) -> P { P(x: a.x * k, y: a.y * k) }
    var len: CGFloat { hypot(x, y) }
    var unit: P { let l = max(len, 0.0001); return P(x: x / l, y: y / l) }
}

func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
func lerp(_ a: P, _ b: P, _ t: CGFloat) -> P { P(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t)) }
func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { min(max(v, lo), hi) }
func ease(_ t: CGFloat) -> CGFloat { let u = clamp(t, 0, 1); return u * u * (3 - 2 * u) }
func rnd(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a < b ? CGFloat.random(in: a...b) : a }
func chance(_ p: Double) -> Bool { Double.random(in: 0..<1) < p }

func normAngle(_ a: CGFloat) -> CGFloat {
    var x = a.truncatingRemainder(dividingBy: 2 * .pi)
    if x > .pi { x -= 2 * .pi }
    if x < -.pi { x += 2 * .pi }
    return x
}

/// Distance from point p to the segment a–b.
func distToSegment(_ p: P, _ a: P, _ b: P) -> CGFloat {
    let ab = b - a, ap = p - a
    let t = clamp((ap.x * ab.x + ap.y * ab.y) / max(ab.x * ab.x + ab.y * ab.y, 0.0001), 0, 1)
    return (p - (a + ab * t)).len
}

/// Remove the span [c0, c1] from a list of intervals.
func cut(_ ivs: [(CGFloat, CGFloat)], _ c0: CGFloat, _ c1: CGFloat) -> [(CGFloat, CGFloat)] {
    var out: [(CGFloat, CGFloat)] = []
    for (a, b) in ivs {
        if c1 <= a || c0 >= b { out.append((a, b)); continue }
        if c0 > a { out.append((a, c0)) }
        if c1 < b { out.append((c1, b)) }
    }
    return out
}

func hex(_ s: String, _ alpha: CGFloat = 1) -> CGColor {
    var v: UInt64 = 0
    Scanner(string: s.replacingOccurrences(of: "#", with: "")).scanHexInt64(&v)
    return CGColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                   blue: CGFloat(v & 0xff) / 255, alpha: alpha)
}

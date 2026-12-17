import AppKit

enum Dim {
    static let headR: CGFloat = 6
    static let torso: CGFloat = 15
    static let thigh: CGFloat = 10
    static let shin: CGFloat = 10
    static let upper: CGFloat = 8
    static let fore: CGFloat = 7.5
    static let hipH: CGFloat = 19       // hip above the feet when standing
}

let PAPER = hex("fffaf0")
let TAPE = hex("f4bd22")

enum Eyes { case open, wide, shut, cross }

/// One pose of a stick figure, in global coordinates. Index 0 is the near limb, 1 the far one.
struct Skel {
    var hip = P.zero, neck = P.zero, head = P.zero
    var elbow = [P.zero, P.zero], hand = [P.zero, P.zero]
    var knee = [P.zero, P.zero], foot = [P.zero, P.zero], toe = [P.zero, P.zero]
    var f: CGFloat = 1
    var look = P.zero
    var eyes = Eyes.open
    var mouth: CGFloat = 0

    var shoulder: P { lerp(neck, hip, 0.1) }

    func map(_ t: (P) -> P) -> Skel {
        var s = self
        s.hip = t(hip); s.neck = t(neck); s.head = t(head)
        s.elbow = elbow.map(t); s.hand = hand.map(t)
        s.knee = knee.map(t); s.foot = foot.map(t); s.toe = toe.map(t)
        return s
    }

    func rotated(around c: P, by a: CGFloat) -> Skel {
        guard a != 0 else { return self }
        let cs = cos(a), sn = sin(a)
        return map { p in let d = p - c; return P(x: c.x + d.x * cs - d.y * sn, y: c.y + d.x * sn + d.y * cs) }
    }

    var points: [P] { [hip, neck, head] + elbow + hand + knee + foot + toe }

    var bounds: CGRect {
        let ps = points
        let xs = ps.map(\.x), ys = ps.map(\.y)
        let m = Dim.headR + 5
        return CGRect(x: xs.min()! - m, y: ys.min()! - m, width: xs.max()! - xs.min()! + 2 * m, height: ys.max()! - ys.min()! + 2 * m)
    }

    var segments: [(P, P)] {
        var s: [(P, P)] = [(hip, neck)]
        for k in 0..<2 { s += [(shoulder, elbow[k]), (elbow[k], hand[k]), (hip, knee[k]), (knee[k], foot[k])] }
        return s
    }
}

func blend(_ a: Skel, _ b: Skel, _ t: CGFloat) -> Skel {
    var s = b
    s.hip = lerp(a.hip, b.hip, t); s.neck = lerp(a.neck, b.neck, t); s.head = lerp(a.head, b.head, t)
    for k in 0..<2 {
        s.elbow[k] = lerp(a.elbow[k], b.elbow[k], t); s.hand[k] = lerp(a.hand[k], b.hand[k], t)
        s.knee[k] = lerp(a.knee[k], b.knee[k], t); s.foot[k] = lerp(a.foot[k], b.foot[k], t)
        s.toe[k] = lerp(a.toe[k], b.toe[k], t)
    }
    return s
}

/// Two-bone reach: where the middle joint and the end go when a limb rooted at `a` reaches for `t`.
/// `bend` (+1 or -1) picks which side the joint bows out to.
func ik(_ a: P, _ t: P, _ l1: CGFloat, _ l2: CGFloat, _ bend: CGFloat) -> (P, P) {
    var d = t - a
    var L = d.len
    if L < 0.001 { d = P(x: 0, y: 1); L = 1 }
    let maxL = l1 + l2 - 0.01
    let dist = min(L, maxL)
    let u = P(x: d.x / L, y: d.y / L)
    let end = a + u * dist
    let along = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
    let h = sqrt(max(0, l1 * l1 - along * along))
    let n = P(x: -u.y, y: u.x)
    return (a + u * along + n * (h * bend), end)
}

/// Build a skeleton from where the body is and where the hands and feet want to be.
func rig(hip: P, neck: P, head: P? = nil, hands: [P], feet: [P], f: CGFloat,
         armBend: CGFloat? = nil, legBend: CGFloat? = nil, toes: Bool = true) -> Skel {
    var s = Skel()
    s.hip = hip; s.neck = neck; s.f = f
    s.head = head ?? neck + (neck - hip).unit * (Dim.headR + 1.5)
    let sh = s.shoulder
    for k in 0..<2 {
        let (e, h) = ik(sh, hands[k], Dim.upper, Dim.fore, armBend ?? f)
        s.elbow[k] = e; s.hand[k] = h
        let (kn, ft) = ik(hip, feet[k], Dim.thigh, Dim.shin, legBend ?? -f)
        s.knee[k] = kn; s.foot[k] = ft
        // the foot points the way the shin would kick
        let shin = (ft - kn).unit
        let side = P(x: -shin.y, y: shin.x) * (-f)
        s.toe[k] = toes ? ft + side * 3.2 : ft
    }
    return s
}

struct Look {
    let ink: CGColor
    let far: CGColor
    let tuft: Bool
}

func drawSkel(_ s: Skel, _ look: Look, _ c: CGContext) {
    c.setLineCap(.round)
    c.setLineJoin(.round)
    let halo = PAPER.copy(alpha: 0.88)!
    let pad: CGFloat = 3.2

    func line(_ pts: [P], _ w: CGFloat, _ col: CGColor) {
        c.setStrokeColor(col); c.setLineWidth(w)
        c.beginPath(); c.move(to: pts[0]); for p in pts.dropFirst() { c.addLine(to: p) }; c.strokePath()
    }
    // a limb with a softly rounded middle joint, as in the toybox
    func limb(_ a: P, _ b: P, _ e: P, _ w: CGFloat, _ col: CGColor) {
        let r: CGFloat = 0.24
        let p = lerp(b, a, r), q = lerp(b, e, r)
        c.setStrokeColor(col); c.setLineWidth(w)
        c.beginPath(); c.move(to: a); c.addLine(to: p); c.addQuadCurve(to: q, control: b); c.addLine(to: e); c.strokePath()
    }
    func dot(_ p: P, _ r: CGFloat, _ col: CGColor) {
        c.setFillColor(col); c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
    }
    let sh = s.shoulder
    let up = (s.head - s.neck).unit
    let side = P(x: -up.y, y: up.x)               // screen-right when he's upright

    func tuft(_ w: CGFloat, _ col: CGColor) {
        guard look.tuft else { return }
        let top = s.head + up * (Dim.headR - 0.5)
        for a: CGFloat in [-0.55, 0, 0.5] {
            let d = P(x: up.x * cos(a) - up.y * sin(a), y: up.x * sin(a) + up.y * cos(a))
            line([top, top + d * 4.5 + side * (s.f * 0.8)], w, col)
        }
    }

    // a pale outline so they show up on dark windows as well as light ones
    for k in 0..<2 {
        limb(sh, s.elbow[k], s.hand[k], 2.5 + pad, halo)
        limb(s.hip, s.knee[k], s.foot[k], 2.7 + pad, halo)
        line([s.foot[k], s.toe[k]], 2.5 + pad, halo)
    }
    line([s.hip, s.neck, s.head], 2.9 + pad, halo)
    dot(s.head, Dim.headR + 1 + pad / 2, halo)
    tuft(1.8 + pad, halo)

    // far limbs, body, near leg, head, near arm
    limb(sh, s.elbow[1], s.hand[1], 2.5, look.far)
    dot(s.hand[1], 1.5, look.far)
    limb(s.hip, s.knee[1], s.foot[1], 2.7, look.far)
    line([s.foot[1], s.toe[1]], 2.5, look.far)
    line([s.hip, s.neck], 2.9, look.ink)
    limb(s.hip, s.knee[0], s.foot[0], 2.7, look.ink)
    line([s.foot[0], s.toe[0]], 2.5, look.ink)

    tuft(1.8, look.ink)
    dot(s.head, Dim.headR, PAPER)
    c.setStrokeColor(look.ink); c.setLineWidth(2)
    c.strokeEllipse(in: CGRect(x: s.head.x - Dim.headR, y: s.head.y - Dim.headR, width: 2 * Dim.headR, height: 2 * Dim.headR))

    // the face
    let eyeC = s.head + up * 0.7 + side * (s.f * 1.5) + s.look * 1.1
    for i: CGFloat in [-1, 1] {
        let e = eyeC + side * (i * 1.9)
        switch s.eyes {
        case .open: dot(e, 1.05, look.ink)
        case .wide: dot(e, 1.4, look.ink)
        case .shut: line([e - side * 0.9, e + side * 0.9], 1, look.ink)
        case .cross:
            let a = P(x: 0.9, y: 0.9), b = P(x: 0.9, y: -0.9)
            line([e - a, e + a], 0.9, look.ink); line([e - b, e + b], 0.9, look.ink)
        }
    }
    let m = s.head - up * 2.7 + side * (s.f * 1.4) + s.look * 0.5
    if s.mouth > 0.5 { dot(m, 1.4, look.ink) } else { line([m - side * 1.1, m + side * 1.1], 1, look.ink) }

    limb(sh, s.elbow[0], s.hand[0], 2.5, look.ink)
    dot(s.hand[0], 1.5, look.ink)
}

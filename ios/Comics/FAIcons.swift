import SwiftUI

// MARK: - KHFAIcon: the web's Font Awesome glyphs, natively
//
// Renders a KHFAIconDef (FAIconPaths.swift) as a native
// SwiftUI Path, filled (the fa-in set) or stroked (the web's
// 24x24 stroke glyphs), scaled to the given height with the
// icon's own aspect ratio — the way the web sizes .fa-in svg
// (height set, width by viewBox ratio).

struct KHFAIcon: View {
    let def: KHFAIconDef
    var height: CGFloat = 16

    var body: some View {
        let w = height * CGFloat(def.viewW / def.viewH)
        ZStack {
            if def.stroke {
                khFAPath(def, in: CGRect(x: 0, y: 0, width: w, height: height))
                    .stroke(style: StrokeStyle(lineWidth: CGFloat(def.strokeWidth) * height / CGFloat(def.viewH),
                                               lineCap: .round, lineJoin: .round))
            } else {
                khFAPath(def, in: CGRect(x: 0, y: 0, width: w, height: height))
                    .fill()
            }
        }
        .frame(width: w, height: height)
    }
}

private func khFAPath(_ def: KHFAIconDef, in rect: CGRect) -> Path {
    var path = Path()
    let sx = Double(rect.width) / def.viewW
    let sy = Double(rect.height) / def.viewH
    func pt(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: rect.minX + CGFloat(x * sx), y: rect.minY + CGFloat(y * sy))
    }
    for cmd in KHPathParser.parse(def.path) {
        switch cmd {
        case .move(let x, let y):
            path.move(to: pt(x, y))
        case .line(let x, let y):
            path.addLine(to: pt(x, y))
        case .cubic(let a, let b, let c, let d, let x, let y):
            path.addCurve(to: pt(x, y), control1: pt(a, b), control2: pt(c, d))
        case .quad(let a, let b, let x, let y):
            path.addQuadCurve(to: pt(x, y), control: pt(a, b))
        case .arc(let cx, let cy, let rx, let ry, let start, let delta):
            // The FA arcs are circular (rx == ry); addArc covers
            // them exactly. (Elliptical arcs would need a
            // transform; none of the web's icons use one.)
            let end = start + delta
            if abs(rx - ry) < 0.01 {
                path.addArc(center: pt(cx, cy), radius: CGFloat(rx * sx),
                            startAngle: .degrees(start), endAngle: .degrees(end),
                            clockwise: delta < 0)
            } else {
                // Fallback: sample the ellipse.
                let steps = 24
                for i in 1...steps {
                    let t = start + delta * Double(i) / Double(steps)
                    let r = t * .pi / 180
                    path.addLine(to: pt(cx + rx * cos(r), cy + ry * sin(r)))
                }
            }
        case .close:
            path.closeSubpath()
        }
    }
    return path
}

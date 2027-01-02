import SwiftUI

enum AvatarShape: String, Codable, CaseIterable, Sendable {
    case circle, pebble, squircle, diamond, clover, heart, flower, drop, capsule, triangle, shield, star, hexagon
}

/// Hermes's own avatar outlines, drawn in a unit square.
struct AvatarOutline: Shape {
    let kind: AvatarShape

    func path(in rect: CGRect) -> Path {
        let unit = rect.width
        let center = CGPoint(x: rect.midX, y: rect.midY)

        func polygon(_ points: Int, radius: CGFloat, rotation: CGFloat = -.pi / 2, inner: CGFloat? = nil) -> [CGPoint] {
            let total = inner == nil ? points : points * 2
            return (0..<total).map { index in
                let angle = rotation + CGFloat(index) * 2 * .pi / CGFloat(total)
                let length = (inner != nil && index % 2 == 1) ? inner! : radius
                return CGPoint(x: center.x + cos(angle) * length * unit, y: center.y + sin(angle) * length * unit)
            }
        }

        /// Rounds corners by running each edge through its midpoint.
        func rounded(_ points: [CGPoint]) -> Path {
            var path = Path()
            func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
            path.move(to: middle(points[points.count - 1], points[0]))
            for index in points.indices {
                let next = points[(index + 1) % points.count]
                path.addArc(tangent1End: points[index], tangent2End: middle(points[index], next), radius: unit * 0.12)
            }
            path.closeSubpath()
            return path
        }

        func lobes(_ count: Int, distance: CGFloat, radius: CGFloat) -> Path {
            var path = Path()
            path.addEllipse(in: CGRect(x: center.x - distance * unit, y: center.y - distance * unit,
                                       width: distance * 2 * unit, height: distance * 2 * unit))
            for point in polygon(count, radius: distance) {
                path.addEllipse(in: CGRect(x: point.x - radius * unit, y: point.y - radius * unit,
                                           width: radius * 2 * unit, height: radius * 2 * unit))
            }
            return path
        }

        switch kind {
        case .circle:
            return Path(ellipseIn: rect.insetBy(dx: unit * 0.04, dy: unit * 0.04))
        case .pebble:
            return Path(ellipseIn: rect.insetBy(dx: unit * 0.02, dy: unit * 0.14))
                .applying(rotationTransform(-0.2, around: center))
        case .squircle:
            return Path(roundedRect: rect.insetBy(dx: unit * 0.1, dy: unit * 0.1), cornerRadius: unit * 0.24, style: .continuous)
                .applying(rotationTransform(0.14, around: center))
        case .diamond:
            return rounded(polygon(4, radius: 0.52))
        case .clover:
            return lobes(4, distance: 0.22, radius: 0.24)
        case .heart:
            var path = Path()
            path.move(to: CGPoint(x: center.x, y: rect.maxY - unit * 0.06))
            path.addCurve(to: CGPoint(x: center.x, y: rect.minY + unit * 0.24),
                          control1: CGPoint(x: rect.minX - unit * 0.1, y: rect.midY + unit * 0.06),
                          control2: CGPoint(x: rect.minX + unit * 0.24, y: rect.minY - unit * 0.1))
            path.addCurve(to: CGPoint(x: center.x, y: rect.maxY - unit * 0.06),
                          control1: CGPoint(x: rect.maxX - unit * 0.24, y: rect.minY - unit * 0.1),
                          control2: CGPoint(x: rect.maxX + unit * 0.1, y: rect.midY + unit * 0.06))
            return path
        case .flower:
            return lobes(6, distance: 0.26, radius: 0.2)
        case .drop:
            var path = Path()
            path.move(to: CGPoint(x: center.x, y: rect.minY + unit * 0.02))
            path.addCurve(to: CGPoint(x: center.x, y: rect.maxY - unit * 0.03),
                          control1: CGPoint(x: rect.maxX + unit * 0.1, y: rect.midY - unit * 0.04),
                          control2: CGPoint(x: rect.maxX - unit * 0.04, y: rect.maxY - unit * 0.03))
            path.addCurve(to: CGPoint(x: center.x, y: rect.minY + unit * 0.02),
                          control1: CGPoint(x: rect.minX + unit * 0.04, y: rect.maxY - unit * 0.03),
                          control2: CGPoint(x: rect.minX - unit * 0.1, y: rect.midY - unit * 0.04))
            return path
        case .capsule:
            return Path(roundedRect: rect.insetBy(dx: 0, dy: unit * 0.2), cornerRadius: unit * 0.3, style: .continuous)
                .applying(rotationTransform(-0.14, around: center))
        case .triangle:
            return rounded(polygon(3, radius: 0.58, rotation: -.pi / 2 + 0.3))
        case .shield:
            return rounded([CGPoint(x: rect.minX + unit * 0.1, y: rect.minY + unit * 0.08),
                            CGPoint(x: rect.maxX - unit * 0.1, y: rect.minY + unit * 0.08),
                            CGPoint(x: rect.maxX - unit * 0.1, y: rect.midY + unit * 0.1),
                            CGPoint(x: center.x, y: rect.maxY),
                            CGPoint(x: rect.minX + unit * 0.1, y: rect.midY + unit * 0.1)])
        case .star:
            return rounded(polygon(5, radius: 0.62, inner: 0.34))
        case .hexagon:
            return rounded(polygon(6, radius: 0.54, rotation: 0.26))
        }
    }

    private func rotationTransform(_ angle: CGFloat, around point: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: point.x, y: point.y).rotated(by: angle).translatedBy(x: -point.x, y: -point.y)
    }
}

/// Three feathers: Hermes's winged-sandal mark, in place of a face.
struct WingMark: View {
    let size: CGFloat
    var body: some View {
        VStack(alignment: .trailing, spacing: size * 0.075) {
            ForEach([0.46, 0.34, 0.22], id: \.self) { width in
                Capsule().frame(width: size * width, height: size * 0.085)
            }
        }
        .rotationEffect(.degrees(-16))
    }
}

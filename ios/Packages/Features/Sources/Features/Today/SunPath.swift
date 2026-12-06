import SwiftUI

/// The sun's path (design §4): progress through the items Today shows, not the clock. The travelled part is in
/// `accent`, which carries the meaning; the sun (a moon in dark mode) only marks the position. When everything
/// is resolved the sun reaches the end and the whole path is solid.
struct SunPath: View {
    /// 0...1.
    let progress: Double
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 30

    var body: some View {
        let progress = min(1, max(0, progress))
        let done = progress >= 1
        GeometryReader { geometry in
            let bead = height * 0.42
            let arc = Arc(inset: bead / 2 + 2)
            ZStack {
                arc.stroke(done ? Palette.accent : Palette.separator,
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: done ? [] : [2, 5]))
                arc.trim(from: 0, to: progress)
                    .stroke(Palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                ZStack {
                    // A halo in the background colour, so the path doesn't run through the bead.
                    Circle().fill(Palette.background).padding(-3)
                    if colorScheme == .dark {
                        Crescent().fill(Palette.sun)
                    } else {
                        Circle().fill(Palette.sun)
                    }
                }
                .frame(width: bead, height: bead)
                .position(arc.point(at: progress, in: CGRect(origin: .zero, size: geometry.size)))
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: progress)
    }
}

/// A shallow arc across the width: a quadratic curve that peaks at the top.
private struct Arc: Shape {
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let (start, control, end) = points(in: rect)
        var path = Path()
        path.move(to: start)
        path.addQuadCurve(to: end, control: control)
        return path
    }

    func points(in rect: CGRect) -> (CGPoint, CGPoint, CGPoint) {
        let bottom = rect.maxY - inset
        // The control point sits above the frame, so the curve's peak touches its top inset.
        let peak = rect.minY + inset
        return (
            CGPoint(x: rect.minX + inset, y: bottom),
            CGPoint(x: rect.midX, y: 2 * peak - bottom),
            CGPoint(x: rect.maxX - inset, y: bottom)
        )
    }

    /// The point on the curve at `t`. Close enough to `trim(to: t)` on a shallow, symmetric curve.
    func point(at t: Double, in rect: CGRect) -> CGPoint {
        let (p0, p1, p2) = points(in: rect)
        let u = 1 - t
        return CGPoint(
            x: u * u * p0.x + 2 * u * t * p1.x + t * t * p2.x,
            y: u * u * p0.y + 2 * u * t * p1.y + t * t * p2.y
        )
    }
}

/// The moon glyph's crescent (09 §4, `brand/icons/glyphs/moon.svg`): a disc with a smaller one taken out
/// toward the upper right.
private struct Crescent: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let disc = Path(ellipseIn: CGRect(x: rect.midX - r, y: rect.midY - r, width: 2 * r, height: 2 * r))
        let cut = 0.83 * r
        let center = CGPoint(x: rect.midX + 0.55 * r, y: rect.midY - 0.55 * r)
        let bite = Path(ellipseIn: CGRect(x: center.x - cut, y: center.y - cut, width: 2 * cut, height: 2 * cut))
        return disc.subtracting(bite)
    }
}

import CoreGraphics
import Foundation

/// Digits drawn as centre lines, then stroked with round caps and joins, so
/// the line weight stays even at any height.
///
/// Every value is in design points. A digit's centre line fills a box of
/// `digitWidth` x `height` (half as wide for 1); stroking adds half the line
/// thickness on every side.
struct StretchNumerals: Equatable, Sendable {
    let size: CGFloat
    /// 0.36 x size.
    let digitWidth: CGFloat
    /// 0.72 x size x height factor, clamped so the stroked clock fits.
    let height: CGFloat
    /// digit width x (0.13 + 0.0036 x thickness).
    let lineThickness: CGFloat
    /// line thickness + 0.26 x digit width, between centre-line boxes.
    let gap: CGFloat

    /// - Parameters:
    ///   - heightFactor: 1 to 3.
    ///   - thickness: 0 to 100.
    ///   - maxTotalHeight: 386 in the compact view, 300 in the full view.
    init(size: CGFloat, heightFactor: CGFloat, thickness: CGFloat, maxTotalHeight: CGFloat) {
        self.size = size
        digitWidth = 0.36 * size
        lineThickness = digitWidth * (0.13 + 0.0036 * thickness)
        gap = lineThickness + 0.26 * digitWidth
        let natural = 0.72 * size * heightFactor
        height = max(min(natural, maxTotalHeight - lineThickness), lineThickness)
    }

    /// Horizontal radius of every curve.
    var radiusX: CGFloat { digitWidth / 2 }
    /// Vertical radius: the smaller of the horizontal radius and a quarter of
    /// the height.
    var radiusY: CGFloat { min(radiusX, height / 4) }

    /// The stroked height of the whole clock.
    var totalHeight: CGFloat { height + lineThickness }

    func boxWidth(of digit: Int) -> CGFloat {
        digit == 1 ? digitWidth / 2 : digitWidth
    }

    // MARK: Whole clock

    /// The stroked outline of a time such as "10:08", with its top-left
    /// corner at the origin.
    func outline(for text: String) -> (path: CGPath, size: CGSize) {
        let centre = CGMutablePath()
        var x = lineThickness / 2
        var first = true
        for character in text {
            if !first { x += gap }
            first = false
            if character == ":" {
                addColon(to: centre, x: x)
            } else if let digit = character.wholeNumberValue {
                centre.addPath(centreLine(for: digit), transform: CGAffineTransform(translationX: x, y: lineThickness / 2))
                x += boxWidth(of: digit)
            }
        }
        let stroked = centre.copy(
            strokingWithWidth: lineThickness, lineCap: .round, lineJoin: .round, miterLimit: 10
        ).normalized()
        let width = x + lineThickness / 2
        return (stroked, CGSize(width: width, height: totalHeight))
    }

    private func addColon(to path: CGMutablePath, x: CGFloat) {
        let top = lineThickness / 2
        for fraction in [0.32, 0.72] {
            let y = top + height * fraction
            // A zero-length line strokes to a round dot.
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x, y: y))
        }
    }

    // MARK: Digits

    /// The centre line of one digit in its own box, origin top left, y down.
    func centreLine(for digit: Int) -> CGPath {
        let w = digitWidth
        let h = height
        let rx = radiusX
        let ry = radiusY
        let mid = h / 2
        let path = CGMutablePath()

        switch digit {
        case 0:
            addStadium(to: path, top: 0, bottom: h)

        case 1:
            let w1 = w / 2
            path.move(to: CGPoint(x: 0, y: min(w1, h * 0.2)))
            path.addLine(to: CGPoint(x: w1, y: 0))
            path.addLine(to: CGPoint(x: w1, y: h))

        case 2:
            path.move(to: CGPoint(x: 0, y: ry))
            arc(path, center: CGPoint(x: rx, y: ry), start: 180, sweep: 180)
            path.addLine(to: CGPoint(x: 0, y: h))
            path.addLine(to: CGPoint(x: w, y: h))

        case 3:
            path.move(to: CGPoint(x: 0, y: ry))
            arc(path, center: CGPoint(x: rx, y: ry), start: 180, sweep: 180)
            path.addLine(to: CGPoint(x: w, y: mid - ry))
            arc(path, center: CGPoint(x: rx, y: mid - ry), start: 0, sweep: 90)
            arc(path, center: CGPoint(x: rx, y: mid + ry), start: 270, sweep: 90)
            path.addLine(to: CGPoint(x: w, y: h - ry))
            arc(path, center: CGPoint(x: rx, y: h - ry), start: 0, sweep: 180)

        case 4:
            let stem = w * 0.75
            let bar = h * 0.68
            path.move(to: CGPoint(x: stem, y: h))
            path.addLine(to: CGPoint(x: stem, y: 0))
            path.addLine(to: CGPoint(x: 0, y: bar))
            path.addLine(to: CGPoint(x: w, y: bar))

        case 5:
            let shoulder = h * 0.42
            path.move(to: CGPoint(x: w, y: 0))
            path.addLine(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: 0, y: shoulder))
            path.addLine(to: CGPoint(x: rx, y: shoulder))
            arc(path, center: CGPoint(x: rx, y: shoulder + ry), start: 270, sweep: 90)
            path.addLine(to: CGPoint(x: w, y: h - ry))
            arc(path, center: CGPoint(x: rx, y: h - ry), start: 0, sweep: 180)

        case 6:
            addSix(to: path)

        case 7:
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: w, y: 0))
            path.addLine(to: CGPoint(x: w * 0.3, y: h))

        case 8:
            addStadium(to: path, top: 0, bottom: mid)
            addStadium(to: path, top: mid, bottom: h)

        case 9:
            // A 6 turned half a turn.
            let six = CGMutablePath()
            addSix(to: six)
            let turn = CGAffineTransform(translationX: w, y: h).rotated(by: .pi)
            path.addPath(six, transform: turn)

        default:
            break
        }
        return path
    }

    private var bowlHeight: CGFloat { max(2 * radiusY, height * 0.55) }

    private func addSix(to path: CGMutablePath) {
        let rx = radiusX
        let ry = radiusY
        let bowlTop = height - bowlHeight
        addStadium(to: path, top: bowlTop, bottom: height)
        path.move(to: CGPoint(x: 0, y: bowlTop + ry))
        path.addLine(to: CGPoint(x: 0, y: ry))
        arc(path, center: CGPoint(x: rx, y: ry), start: 180, sweep: 150)
    }

    /// A rounded loop the full digit width wide.
    private func addStadium(to path: CGMutablePath, top: CGFloat, bottom: CGFloat) {
        // radiusY is at most a quarter of the height, so it always fits.
        let rx = radiusX
        let ry = radiusY
        path.move(to: CGPoint(x: 0, y: top + ry))
        arc(path, center: CGPoint(x: rx, y: top + ry), start: 180, sweep: 180)
        path.addLine(to: CGPoint(x: digitWidth, y: bottom - ry))
        arc(path, center: CGPoint(x: rx, y: bottom - ry), start: 0, sweep: 180)
        path.closeSubpath()
    }

    /// An elliptical arc. Angles in degrees, y down: 0 is right, 90 is down.
    private func arc(_ path: CGMutablePath, center: CGPoint, start: CGFloat, sweep: CGFloat) {
        let transform = CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: radiusX, y: radiusY)
        path.addRelativeArc(
            center: .zero,
            radius: 1,
            startAngle: start * .pi / 180,
            delta: sweep * .pi / 180,
            transform: transform
        )
    }
}

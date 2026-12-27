import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Lockie

struct DepthTests {
    // MARK: Placement

    @Test func fillCropsAroundTheCentre() {
        let wide = WallpaperScaling.fill.frame(imageSize: CGSize(width: 4000, height: 1000), in: CGSize(width: 1000, height: 500), backingScale: 2)
        #expect(wide == CGRect(x: -500, y: 0, width: 2000, height: 500))
        let tall = WallpaperScaling.fill.frame(imageSize: CGSize(width: 1000, height: 1000), in: CGSize(width: 1000, height: 500), backingScale: 2)
        #expect(tall == CGRect(x: 0, y: -250, width: 1000, height: 1000))
    }

    @Test func otherScalings() {
        let image = CGSize(width: 1000, height: 1000), screen = CGSize(width: 1000, height: 500)
        #expect(WallpaperScaling.fit.frame(imageSize: image, in: screen, backingScale: 2) == CGRect(x: 250, y: 0, width: 500, height: 500))
        #expect(WallpaperScaling.stretch.frame(imageSize: image, in: screen, backingScale: 2) == CGRect(origin: .zero, size: screen))
        #expect(WallpaperScaling.center.frame(imageSize: image, in: screen, backingScale: 2) == CGRect(x: 250, y: 0, width: 500, height: 500))
    }

    // MARK: Coverage

    private let block = ClockGlyphs(path: Path(CGRect(x: 0, y: 0, width: 200, height: 100)), size: CGSize(width: 200, height: 100))
    private let clock = CGRect(x: 100, y: 100, width: 200, height: 100)
    private let picture = CGRect(x: 0, y: 0, width: 400, height: 400)

    /// A 40 x 40 mask, 10 points a cell, filled from a row down.
    private func grid(from row: Int) -> DepthGrid {
        DepthGrid(width: 40, height: 40, values: (0..<1600).map { $0 / 40 >= row ? 255 : 0 })
    }

    @Test func coverageMeasuresTheLowerPart() {
        #expect(ClockDepth.coverage(of: block, clock: clock, by: grid(from: 30), picture: picture) == 0)
        #expect(abs(ClockDepth.coverage(of: block, clock: clock, by: grid(from: 17), picture: picture) - 0.3) < 0.02)
        #expect(ClockDepth.coverage(of: block, clock: clock, by: grid(from: 0), picture: picture) == 1)
    }

    @Test func coverageIgnoresGapsBetweenNumerals() {
        // Ink only in the top half, subject only over the bottom half.
        let top = ClockGlyphs(path: Path(CGRect(x: 0, y: 0, width: 200, height: 50)), size: CGSize(width: 200, height: 100))
        #expect(ClockDepth.coverage(of: top, clock: clock, by: grid(from: 15), picture: picture) == 0)
    }

    @Test func coverageOutsideThePictureIsZero() {
        let away = CGRect(x: 1000, y: 1000, width: 400, height: 400)
        #expect(ClockDepth.coverage(of: block, clock: clock, by: grid(from: 0), picture: away) == 0)
    }

    // MARK: Cut-out

    private func context(_ width: Int, _ height: Int, gray: Bool) -> CGContext {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: gray ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: gray ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
        )!
    }

    /// Red above blue, 400 x 200.
    private var image: CGImage {
        let canvas = context(400, 200, gray: false)
        canvas.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: 400, height: 100))
        canvas.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 100, width: 400, height: 100))
        return canvas.makeImage()!
    }

    private func mask(_ rect: CGRect?) -> CGImage {
        let canvas = context(400, 200, gray: true)
        canvas.setFillColor(gray: 1, alpha: 1)
        if let rect { canvas.fill(rect) }
        return canvas.makeImage()!
    }

    @Test func cutOutKeepsPlaceAndColour() throws {
        // Counted from the bottom: the subject is in the upper, red half.
        let subject = try #require(DepthCutter.cut(image, mask: mask(CGRect(x: 100, y: 120, width: 80, height: 60))))
        let bounds = CGRect(
            x: subject.bounds.minX * 400, y: subject.bounds.minY * 200,
            width: subject.bounds.width * 400, height: subject.bounds.height * 200
        )
        #expect(bounds.contains(CGRect(x: 100, y: 20, width: 80, height: 60)))
        #expect(bounds.width < 95 && bounds.height < 75)
        #expect(subject.cutout.width == Int(bounds.width.rounded()))

        // Put it back where it came from and look at two points.
        let canvas = context(400, 200, gray: false)
        canvas.draw(subject.cutout, in: CGRect(x: bounds.minX, y: 200 - bounds.maxY, width: bounds.width, height: bounds.height))
        let bytes = canvas.data!.assumingMemoryBound(to: UInt8.self)
        func pixel(_ x: Int, _ y: Int) -> [UInt8] { (0..<4).map { bytes[y * canvas.bytesPerRow + x * 4 + $0] } }
        #expect(pixel(140, 50) == [255, 0, 0, 255])
        #expect(pixel(102, 22) == [255, 0, 0, 255])
        #expect(pixel(97, 50)[3] == 0)
        #expect(pixel(140, 83)[3] == 0)
    }

    @Test func emptyMaskHasNoSubject() {
        #expect(DepthCutter.cut(image, mask: mask(nil)) == nil)
    }

    @Test func remembersThatThereIsNoSubject() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = try #require(DepthCutter.name(for: image))
        try Data().write(to: folder.appendingPathComponent(name))
        #expect(DepthCutter(folder: folder).subject(in: image) == nil)
    }

    // MARK: Settings

    @Test func oldSettingsGetDepth() throws {
        let old = try JSONDecoder().decode(ClockSettings.self, from: Data(#"{"size":200}"#.utf8))
        #expect(old.showsDepth)
        var off = old
        off.showsDepth = false
        #expect(try JSONDecoder().decode(ClockSettings.self, from: JSONEncoder().encode(off)).showsDepth == false)
    }
}

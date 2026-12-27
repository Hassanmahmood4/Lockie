import Accelerate
import CryptoKit
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers
import Vision

/// The wallpaper's subject, cut out so it can sit in front of the clock.
struct DepthSubject: Sendable {
    /// The picture it was cut from.
    let source: CGImage
    /// Only the part of the picture that holds the subject.
    let cutout: CGImage
    /// Where the cut-out sits in the picture, from 0 to 1, top-left origin.
    let bounds: CGRect
    /// The whole picture's mask, small, for measuring how much is covered.
    let grid: DepthGrid
}

/// A small copy of the mask. 255 is the subject, 0 the background.
struct DepthGrid: Sendable, Equatable {
    let width: Int
    let height: Int
    /// Rows from the top.
    let values: [UInt8]

    /// The rectangle around the subject, from 0 to 1, with a small margin.
    var subjectBounds: CGRect? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where values[y * width + x] > 0 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        // Averaging can round a thin edge down to nothing.
        let margin = 2
        let left = max(minX - margin, 0), top = max(minY - margin, 0)
        let right = min(maxX + 1 + margin, width), bottom = min(maxY + 1 + margin, height)
        return CGRect(
            x: CGFloat(left) / CGFloat(width),
            y: CGFloat(top) / CGFloat(height),
            width: CGFloat(right - left) / CGFloat(width),
            height: CGFloat(bottom - top) / CGFloat(height)
        )
    }
}

enum DepthResult: Sendable {
    /// Not looked at yet, or still looking.
    case unknown
    case noSubject
    case subject(DepthSubject)
}

@MainActor
protocol DepthServicing: AnyObject, Observable {
    /// The result for this picture. Never one from an older wallpaper.
    func result(for image: CGImage?) -> DepthResult
    /// Looks for the subject, once per picture.
    func prepare(_ image: CGImage?)
}

/// Finds the wallpaper's subject with Vision, once per picture and size, off
/// the main thread. The mask is kept in Caches, so later launches skip Vision.
@MainActor
@Observable
final class DepthService: DepthServicing {
    private var current: CGImage?
    private var result = DepthResult.unknown

    func result(for image: CGImage?) -> DepthResult {
        guard let image, image === current else { return .unknown }
        return result
    }

    func prepare(_ image: CGImage?) {
        guard let image, image !== current else { return }
        current = image
        result = .unknown
        Task {
            let found = await Task.detached(priority: .utility) {
                DepthCutter().subject(in: image)
            }.value
            guard self.current === image else { return }
            self.result = found.map(DepthResult.subject) ?? .noSubject
        }
    }
}

/// The work itself: mask, cache and cut-out.
struct DepthCutter: Sendable {
    var folder = URL.cachesDirectory
        .appendingPathComponent("io.github.hassanmahmood4.lockie/Depth", isDirectory: true)
    /// As many as `WallpaperCopies` keeps.
    var limit = WallpaperCopies.standardLimit

    private static let gridWidth = 256

    func subject(in image: CGImage) -> DepthSubject? {
        guard let mask = cachedMask(for: image) else { return nil }
        return Self.cut(image, mask: mask)
    }

    // MARK: Mask

    /// Vision's soft edge carries some background with it. Values below the
    /// first limit become clear, and above the second solid.
    private static let edge: ClosedRange<Float> = 0.4...0.8

    /// Nil when there is no subject.
    static func findMask(in image: CGImage) throws -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        try handler.perform([request])
        guard let observation = request.results?.first, !observation.allInstances.isEmpty else { return nil }
        let buffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
        return grayImage(from: buffer)
    }

    private static func grayImage(from buffer: CVPixelBuffer) -> CGImage? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        guard let context = grayContext(width: width, height: height), let output = context.data else { return nil }
        var source = vImage_Buffer(
            data: CVPixelBufferGetBaseAddress(buffer),
            height: vImagePixelCount(height),
            width: vImagePixelCount(width),
            rowBytes: CVPixelBufferGetBytesPerRow(buffer)
        )
        var destination = vImage_Buffer(
            data: output,
            height: vImagePixelCount(height),
            width: vImagePixelCount(width),
            rowBytes: context.bytesPerRow
        )
        guard vImageConvert_PlanarFtoPlanar8(&source, &destination, edge.upperBound, edge.lowerBound, vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return nil }
        return context.makeImage()
    }

    private static func grayContext(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        )
    }

    // MARK: Cut-out

    /// `mask` is grey and the same shape as `image`: white is the subject.
    static func cut(_ image: CGImage, mask: CGImage) -> DepthSubject? {
        guard let grid = grid(from: mask), let unit = grid.subjectBounds else { return nil }
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        // Whole pixels, so the cut-out lines up with the picture exactly.
        let crop = CGRect(
            x: unit.minX * whole.width,
            y: unit.minY * whole.height,
            width: unit.width * whole.width,
            height: unit.height * whole.height
        ).integral.intersection(whole)

        // The picture's own colours, or the cut-out would not match it.
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: Int(crop.width), height: Int(crop.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        // Core Graphics counts from the bottom.
        let frame = CGRect(x: -crop.minX, y: crop.maxY - whole.height, width: whole.width, height: whole.height)
        context.interpolationQuality = .none
        context.clip(to: frame, mask: mask)
        context.draw(image, in: frame)
        guard let cutout = context.makeImage() else { return nil }

        return DepthSubject(
            source: image,
            cutout: cutout,
            bounds: CGRect(
                x: crop.minX / whole.width,
                y: crop.minY / whole.height,
                width: crop.width / whole.width,
                height: crop.height / whole.height
            ),
            grid: grid
        )
    }

    static func grid(from mask: CGImage) -> DepthGrid? {
        let width = min(gridWidth, mask.width)
        let height = max(1, Int((Double(width) * Double(mask.height) / Double(mask.width)).rounded()))
        guard let context = grayContext(width: width, height: height) else { return nil }
        context.interpolationQuality = .medium
        context.draw(mask, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        var values: [UInt8] = []
        values.reserveCapacity(width * height)
        for row in 0..<height {
            values.append(contentsOf: UnsafeBufferPointer(start: bytes + row * context.bytesPerRow, count: width))
        }
        return DepthGrid(width: width, height: height, values: values)
    }

    // MARK: Cache

    /// An empty file means the picture has no subject.
    private func cachedMask(for image: CGImage) -> CGImage? {
        guard let name = Self.name(for: image) else { return try? Self.findMask(in: image) }
        let url = folder.appendingPathComponent(name)
        if let data = try? Data(contentsOf: url) {
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: url.path)
            if data.isEmpty { return nil }
            if let source = CGImageSourceCreateWithData(data as CFData, nil),
               let mask = CGImageSourceCreateImageAtIndex(source, 0, nil)?.copy(colorSpace: CGColorSpaceCreateDeviceGray()),
               mask.width == image.width, mask.height == image.height {
                return mask
            }
        }
        let mask: CGImage
        do {
            guard let found = try Self.findMask(in: image) else {
                save(Data(), to: url)
                return nil
            }
            mask = found
        } catch {
            // A failure is not an answer, so it is not saved.
            return nil
        }
        let data = NSMutableData()
        if let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(destination, mask, nil)
            if CGImageDestinationFinalize(destination) { save(data as Data, to: url) }
        }
        return mask
    }

    /// Named after what the picture looks like, as its file may be gone and a
    /// copy or a capture used in its place.
    static func name(for image: CGImage) -> String? {
        let side = 64
        guard let context = grayContext(width: side, height: side), let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var hash = SHA256()
        hash.update(data: Data("1|\(image.width)x\(image.height)|".utf8))
        hash.update(data: Data(bytes: data, count: context.bytesPerRow * side))
        return hash.finalize().map { String(format: "%02x", $0) }.joined() + ".png"
    }

    private func save(_ data: Data, to url: URL) {
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        guard let saved = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let newestFirst = saved.sorted { Self.modified($0) > Self.modified($1) }
        for old in newestFirst.dropFirst(limit) { try? files.removeItem(at: old) }
    }

    private static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}

#if DEBUG
/// No subject, for previews.
@MainActor
@Observable
final class FakeDepthService: DepthServicing {
    func result(for image: CGImage?) -> DepthResult { .noSubject }
    func prepare(_ image: CGImage?) {}
}
#endif

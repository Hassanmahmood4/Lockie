import AppKit
import ImageIO

/// A light, readable tint from the artwork's most colourful pixels.
enum ArtworkTint {
    struct RGB: Equatable, Sendable {
        var red: Double
        var green: Double
        var blue: Double
    }

    static func tint(from data: Data) -> RGB? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 32,
              ] as CFDictionary)
        else { return nil }
        return tint(from: image)
    }

    static func tint(from image: CGImage) -> RGB? {
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        // Average, weighted towards colourful, bright pixels.
        var red = 0.0, green = 0.0, blue = 0.0, total = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[index]) / 255
            let g = Double(pixels[index + 1]) / 255
            let b = Double(pixels[index + 2]) / 255
            let high = max(r, g, b)
            let low = min(r, g, b)
            let saturation = high > 0 ? (high - low) / high : 0
            let weight = 0.05 + saturation * high
            red += r * weight
            green += g * weight
            blue += b * weight
            total += weight
        }
        guard total > 0 else { return nil }

        let average = NSColor(srgbRed: red / total, green: green / total, blue: blue / total, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)

        // Light enough to read over the darkened background.
        let light = NSColor(hue: hue, saturation: min(saturation, 0.45), brightness: 0.97, alpha: 1)
        guard let srgb = light.usingColorSpace(.sRGB) else { return nil }
        return RGB(red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent)
    }

    /// The cover's dominant colour, taken from real pixels: colourful pixels
    /// are grouped by hue, the group covering the most of the cover wins, and
    /// its pixels are averaged. Unlike an average of the whole cover, this
    /// never invents a colour (red and blue never become purple). Nil when
    /// the cover has almost no colour, such as black and white artwork.
    static func accent(from data: Data) -> RGB? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 64,
              ] as CFDictionary)
        else { return nil }
        return accent(from: image)
    }

    static func accent(from image: CGImage) -> RGB? {
        let side = 40
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        let bins = 24
        var weight = [Double](repeating: 0, count: bins)
        var sums = [(r: Double, g: Double, b: Double)](repeating: (0, 0, 0), count: bins)
        var colourful = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[index]) / 255
            let g = Double(pixels[index + 1]) / 255
            let b = Double(pixels[index + 2]) / 255
            let high = max(r, g, b), low = min(r, g, b)
            let saturation = high > 0 ? (high - low) / high : 0
            // Skip greys, near-black and washed-out pixels.
            guard saturation >= 0.22, high >= 0.18 else { continue }
            colourful += 1
            let hue = Self.hue(r, g, b, high: high, low: low)
            let bin = min(Int(hue * Double(bins)), bins - 1)
            // Area first, nudged towards vivid pixels.
            let w = 0.5 + saturation * high
            weight[bin] += w
            sums[bin].r += r * w
            sums[bin].g += g * w
            sums[bin].b += b * w
        }
        // Needs at least about 3% of the cover to be colourful.
        guard colourful >= side * side * 3 / 100 else { return nil }

        // A hue sitting on a bin edge counts with its neighbours.
        func around(_ i: Int) -> Double {
            weight[(i + bins - 1) % bins] + weight[i] + weight[(i + 1) % bins]
        }
        let best = (0..<bins).max { around($0) < around($1) } ?? 0
        var r = 0.0, g = 0.0, b = 0.0, total = 0.0
        for i in [(best + bins - 1) % bins, best, (best + 1) % bins] {
            r += sums[i].r; g += sums[i].g; b += sums[i].b; total += weight[i]
        }
        guard total > 0 else { return nil }
        return RGB(red: r / total, green: g / total, blue: b / total)
    }

    private static func hue(_ r: Double, _ g: Double, _ b: Double, high: Double, low: Double) -> Double {
        let delta = high - low
        guard delta > 0 else { return 0 }
        var hue: Double
        if high == r { hue = (g - b) / delta }
        else if high == g { hue = (b - r) / delta + 2 }
        else { hue = (r - g) / delta + 4 }
        hue /= 6
        return hue < 0 ? hue + 1 : hue
    }
}

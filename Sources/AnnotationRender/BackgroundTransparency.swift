import CoreGraphics

public enum BackgroundTransparency {
    /// Pixel coordinates use the same top-left origin as the document.
    public static func remove(from image: CGImage, at point: CGPoint, tolerance: UInt8) -> CGImage? {
        let width = image.width
        let height = image.height
        guard point.x >= 0, point.y >= 0, point.x < CGFloat(width), point.y < CGFloat(height),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let seed = Int(point.y) * width + Int(point.x)
        guard pixels[seed * 4 + 3] != 0 else { return nil }

        func component(_ index: Int, _ channel: Int) -> Int {
            let alpha = Int(pixels[index * 4 + 3])
            return (Int(pixels[index * 4 + channel]) * 255 + alpha / 2) / alpha
        }
        let target = (0..<3).map { component(seed, $0) }
        func matches(_ index: Int) -> Bool {
            guard pixels[index * 4 + 3] != 0 else { return false }
            return (0..<3).allSatisfy { abs(component(index, $0) - target[$0]) <= Int(tolerance) }
        }

        // Clear each horizontal run as soon as it is discovered. Alpha doubles
        // as the visited flag, including at the maximum color tolerance.
        var pending: [Range<Int>] = []
        func clearRun(at index: Int) -> Int {
            let row = index / width * width
            var left = index
            var right = index + 1
            while left > row && matches(left - 1) { left -= 1 }
            while right < row + width && matches(right) { right += 1 }
            pixels.advanced(by: left * 4).update(repeating: 0, count: (right - left) * 4)
            pending.append(left..<right)
            return right
        }
        _ = clearRun(at: seed)
        while let run = pending.popLast() {
            for offset in [-width, width] {
                var index = run.lowerBound + offset
                let end = run.upperBound + offset
                guard index >= 0, end <= width * height else { continue }
                while index < end {
                    index = matches(index) ? clearRun(at: index) : index + 1
                }
            }
        }
        return context.makeImage()
    }
}

import XCTest
import CoreGraphics
import UniformTypeIdentifiers
@testable import AnnotationModel
@testable import AnnotationRender

final class AnnotationRenderTests: XCTestCase {

    private func solidImage(_ size: CGSize, color: (Double, Double, Double)) -> CGImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                            bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1)
        ctx.fill(CGRect(origin: .zero, size: size))
        return ctx.makeImage()!
    }

    func testThinOutlineAtCanvasEdgeAndPartialOpacity() throws {
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 80, height: 40))
        let color = RGBAColor(r: 1, g: 1, b: 1, a: 0.5)
        let line = SegmentElement(start: CGPoint(x: 0, y: 1), end: CGPoint(x: 80, y: 1),
                                  color: color, width: 2, hasOutline: true)
        doc.add(.line(line))
        let base = solidImage(doc.canvasSize, color: (1, 0, 0))
        for scale: CGFloat in [1, 2] {
            let image = try XCTUnwrap(Renderer.flatten(doc, baseImage: base, scale: scale))
            let ink = samplePixel(image, x: 40, y: 0)
            let edge = samplePixel(image, x: 40, y: Int(2 * scale))
            XCTAssertGreaterThan(ink.r, 200)
            XCTAssertEqual(ink.g, 128, accuracy: 2)
            XCTAssertLessThan(edge.r, 140)
            XCTAssertGreaterThan(edge.r, 75)
            XCTAssertEqual(edge.g, 0)
        }
    }

    func testOutlinedShapesPreserveInkAndAddWhiteEdges() throws {
        let size = CGSize(width: 160, height: 120)
        let base = solidImage(size, color: (0, 0, 0))
        let segment = SegmentElement(start: CGPoint(x: 20, y: 60), end: CGPoint(x: 140, y: 60), width: 12)
        let shape = ShapeElement(rect: CGRect(x: 30, y: 30, width: 100, height: 60), width: 12)
        for var annotation in [Annotation.line(segment), .arrow(segment), .rectangle(shape), .ellipse(shape)] {
            var doc = Document(baseImage: .pngData(Data()), canvasSize: size)
            doc.add(annotation)
            let plain = try XCTUnwrap(Renderer.flatten(doc, baseImage: base))
            annotation.outlineEnabled = true
            doc.elements[0] = annotation
            let image = try XCTUnwrap(Renderer.flatten(doc, baseImage: base))
            let edge = shape.id == annotation.id ? 22 : 52
            let y: Int
            if case .arrow = annotation { y = 54 } else { y = edge }
            XCTAssertLessThan(samplePixel(plain, x: 80, y: y).g, 100)
            XCTAssertGreaterThan(samplePixel(image, x: 80, y: y).g, 200)
            let center = samplePixel(image, x: 80, y: shape.id == annotation.id ? 30 : 60)
            XCTAssertGreaterThan(center.r, 200)
            XCTAssertLessThan(center.g, 100)
        }
    }

    func testCommittedTextPreservesSRGBColor() throws {
        let size = CGSize(width: 100, height: 100)
        let base = solidImage(size, color: (1, 1, 1))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: size)
        let color = RGBAColor(r: 211 / 255, g: 62 / 255, b: 64 / 255)
        let text = TextElement(origin: .zero, size: size, string: "H", font: FontSpec(pointSize: 64), color: color)
        doc.add(.text(text))
        let image = try XCTUnwrap(Renderer.flatten(doc, baseImage: base))
        let bytes = try XCTUnwrap(image.dataProvider?.data as Data?)
        // On white, the darkest green channel identifies fully covered glyph pixels.
        let offsets = (0..<image.height).flatMap { row in
            (0..<image.width).map { row * image.bytesPerRow + $0 * 4 }
        }
        let ink = try XCTUnwrap(offsets.min { bytes[$0 + 1] < bytes[$1 + 1] })
        XCTAssertEqual(Int(bytes[ink]), 211, accuracy: 1)
        XCTAssertEqual(Int(bytes[ink + 1]), 62, accuracy: 1)
        XCTAssertEqual(Int(bytes[ink + 2]), 64, accuracy: 1)
    }

    func testTextOutlineColorsAndLayout() throws {
        for color in [RGBAColor.blue, .pink, .red, .black] {
            XCTAssertEqual(TextEffects(color: color, pointSize: 40).outline, .white)
        }
        for color in [RGBAColor.white, .yellow] {
            XCTAssertEqual(TextEffects(color: color, pointSize: 40).outline, .black)
        }
        let size = CGSize(width: 240, height: 180)
        let base = solidImage(size, color: (0.5, 0.5, 0.5))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: size)
        var text = TextElement(origin: CGPoint(x: 20, y: 20), string: "あいう\nABC", font: FontSpec(pointSize: 40), color: .blue)
        text.size = Renderer.suggestedSize(for: text)
        doc.add(.text(text))
        let plain = try XCTUnwrap(Renderer.flatten(doc, baseImage: base))
        text.hasOutlineAndShadow = true
        XCTAssertEqual(Renderer.suggestedSize(for: text), text.size)
        doc.elements[0] = .text(text)
        let decorated = try XCTUnwrap(Renderer.flatten(doc, baseImage: base))
        XCTAssertNotEqual(pixelHash(plain), pixelHash(decorated))
    }

    func testFlattenProducesFullCanvasImage() {
        let base = solidImage(CGSize(width: 100, height: 80), color: (0, 0, 1))
        let doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 100, height: 80))
        let out = Renderer.flatten(doc, baseImage: base, scale: 1)
        XCTAssertNotNil(out)
        XCTAssertEqual(out?.width, 100)
        XCTAssertEqual(out?.height, 80)
    }

    func testFlattenHonorsCrop() {
        let base = solidImage(CGSize(width: 100, height: 80), color: (0, 0, 1))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 100, height: 80))
        doc.crop = CGRect(x: 10, y: 10, width: 40, height: 20)
        let out = Renderer.flatten(doc, baseImage: base, scale: 1)
        XCTAssertEqual(out?.width, 40)
        XCTAssertEqual(out?.height, 20)
    }

    func testFlattenScale() {
        let base = solidImage(CGSize(width: 50, height: 50), color: (1, 0, 0))
        let doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 50, height: 50))
        let out = Renderer.flatten(doc, baseImage: base, scale: 2)
        XCTAssertEqual(out?.width, 100)
        XCTAssertEqual(out?.height, 100)
    }

    func testPNGEncodeRoundTrips() {
        let base = solidImage(CGSize(width: 20, height: 20), color: (0, 1, 0))
        let doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 20, height: 20))
        let img = Renderer.flatten(doc, baseImage: base, scale: 1)!
        let png = Renderer.encode(img, as: .png)
        XCTAssertNotNil(png)
        XCTAssertGreaterThan(png!.count, 8)
        // PNG magic number.
        XCTAssertEqual(Array(png!.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
    }

    /// Top-red / bottom-blue base image must come out of `flatten` with red
    /// still on top (model space and CGImage row order are both top-down).
    private func topRedBottomBlueImage(_ size: CGSize) -> CGImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let w = Int(size.width), h = Int(size.height)
        let ctx = CGContext(data: nil, width: w, height: h,
                            bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // CGBitmapContext is y-up: the upper half is y >= h/2.
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h / 2))
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: h / 2, width: w, height: h - h / 2))
        return ctx.makeImage()!
    }

    func testFlattenPreservesBaseImageOrientation() {
        let base = topRedBottomBlueImage(CGSize(width: 40, height: 40))
        let doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 40, height: 40))
        let out = Renderer.flatten(doc, baseImage: base, scale: 1)!
        let top = samplePixel(out, x: 20, y: 5)
        let bottom = samplePixel(out, x: 20, y: 35)
        XCTAssertGreaterThan(top.r, 200, "top of flattened image should be red")
        XCTAssertLessThan(top.b, 50)
        XCTAssertGreaterThan(bottom.b, 200, "bottom of flattened image should be blue")
        XCTAssertLessThan(bottom.r, 50)
    }

    /// An annotation near the model-space top must land near the top of the
    /// output, on top of the red half.
    func testElementPositionMatchesBaseImageOrientation() {
        let base = topRedBottomBlueImage(CGSize(width: 40, height: 40))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 40, height: 40))
        doc.add(.rectangle(ShapeElement(rect: CGRect(x: 2, y: 2, width: 36, height: 8),
                                        color: .black, width: 2, fill: .black)))
        let out = Renderer.flatten(doc, baseImage: base, scale: 1)!
        let inked = samplePixel(out, x: 20, y: 6)
        XCTAssertLessThan(inked.r + inked.g + inked.b, 90, "rect at model top should ink the output top")
        let bottom = samplePixel(out, x: 20, y: 35)
        XCTAssertGreaterThan(bottom.b, 200, "bottom half should remain blue")
    }

    func testArrowChangesPixels() {
        let base = solidImage(CGSize(width: 100, height: 100), color: (1, 1, 1))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 100, height: 100))
        let plain = Renderer.flatten(doc, baseImage: base, scale: 1)!
        doc.add(.arrow(SegmentElement(start: CGPoint(x: 10, y: 50), end: CGPoint(x: 90, y: 50), color: .red, width: 8)))
        let annotated = Renderer.flatten(doc, baseImage: base, scale: 1)!
        XCTAssertNotEqual(pixelHash(plain), pixelHash(annotated))
    }

    // MARK: - Drop shadows

    /// A stroke on white leaves a neutral dark band below it, not above it.
    func testStrokedElementsCastShadowBelow() {
        let base = solidImage(CGSize(width: 100, height: 100), color: (1, 1, 1))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 100, height: 100))
        doc.add(.line(SegmentElement(start: CGPoint(x: 20, y: 30), end: CGPoint(x: 80, y: 30), color: .red, width: 6)))
        let out = Renderer.flatten(doc, baseImage: base, scale: 1)!

        let below = samplePixel(out, x: 50, y: 36)
        XCTAssertLessThan(below.r + below.g + below.b, 720, "expected a shadow band below the stroke")
        XCTAssertEqual(below.r, below.g, accuracy: 3, "shadow should be neutral, not tinted")

        let above = samplePixel(out, x: 50, y: 18)
        XCTAssertEqual(above.r + above.g + above.b, 765, "no shadow expected well above the stroke")
    }

    /// The same model-space shadow point should look similar in a 2x export.
    func testShadowScalesWithExportScale() {
        let base = solidImage(CGSize(width: 100, height: 100), color: (1, 1, 1))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 100, height: 100))
        doc.add(.line(SegmentElement(start: CGPoint(x: 20, y: 30), end: CGPoint(x: 80, y: 30), color: .red, width: 6)))
        let one = Renderer.flatten(doc, baseImage: base, scale: 1)!
        let two = Renderer.flatten(doc, baseImage: base, scale: 2)!

        let at1 = samplePixel(one, x: 50, y: 36)
        let at2 = samplePixel(two, x: 100, y: 72)
        XCTAssertEqual(at1.r, at2.r, accuracy: 12)
        XCTAssertLessThan(at2.r + at2.g + at2.b, 720)
    }

    func testShadowIsPresentOnAllStrokedKinds() {
        let base = solidImage(CGSize(width: 100, height: 100), color: (1, 1, 1))
        let kinds: [(String, Annotation)] = [
            ("arrow", .arrow(SegmentElement(start: CGPoint(x: 10, y: 30), end: CGPoint(x: 90, y: 30), color: .red, width: 6))),
            ("rectangle", .rectangle(ShapeElement(rect: CGRect(x: 20, y: 10, width: 60, height: 20), color: .red, width: 6))),
            ("ellipse", .ellipse(ShapeElement(rect: CGRect(x: 20, y: 10, width: 60, height: 20), color: .red, width: 6))),
        ]
        for (name, element) in kinds {
            var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 100, height: 100))
            doc.add(element)
            let out = Renderer.flatten(doc, baseImage: base, scale: 1)!
            let shadowed = (34...42).contains { y in
                let p = samplePixel(out, x: 50, y: y)
                return p.r + p.g + p.b < 740 && abs(p.r - p.g) <= 3
            }
            XCTAssertTrue(shadowed, "\(name) should cast a shadow below its bottom edge")
        }
    }

    // MARK: - Redaction render cache

    /// Per-pixel gradient: unlike a solid or two-band image, every pixelate
    /// block size produces distinct output (a straight color boundary can
    /// align with the block grid and pixellate back to itself).
    private func gradientImage(_ size: CGSize) -> CGImage {
        let w = Int(size.width), h = Int(size.height)
        var buf = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                buf[i] = UInt8((x * 7) % 256)
                buf[i + 1] = UInt8((y * 13) % 256)
                buf[i + 2] = UInt8((x + y) % 256)
            }
        }
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8,
                            bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }

    func testRedactionRepeatFlattenIsStable() {
        let base = gradientImage(CGSize(width: 100, height: 100))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 100, height: 100))
        doc.add(.pixelate(RedactionElement(rect: CGRect(x: 20, y: 20, width: 60, height: 60), amount: 12)))
        let first = Renderer.flatten(doc, baseImage: base, scale: 1)!
        let second = Renderer.flatten(doc, baseImage: base, scale: 1)!
        XCTAssertEqual(pixelHash(first), pixelHash(second),
                       "a cached redaction must blit the same pixels a fresh render produces")
    }

    func testRedactionAmountChangeChangesPixels() {
        let base = gradientImage(CGSize(width: 100, height: 100))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 100, height: 100))
        doc.add(.pixelate(RedactionElement(rect: CGRect(x: 20, y: 20, width: 60, height: 60), amount: 6)))
        let fine = Renderer.flatten(doc, baseImage: base, scale: 1)!
        doc.elements[0].pixelateAmount = 34
        let coarse = Renderer.flatten(doc, baseImage: base, scale: 1)!
        XCTAssertNotEqual(pixelHash(fine), pixelHash(coarse),
                          "a changed amount must not be served stale pixels from the cache")
    }

    func testRedactionFollowsBaseImageSwap() {
        let size = CGSize(width: 100, height: 100)
        var doc = Document(baseImage: .pngData(Data()), canvasSize: size)
        doc.add(.pixelate(RedactionElement(rect: CGRect(x: 20, y: 20, width: 60, height: 60), amount: 12)))
        _ = Renderer.flatten(doc, baseImage: solidImage(size, color: (1, 0, 0)), scale: 1)!
        let out = Renderer.flatten(doc, baseImage: solidImage(size, color: (0, 0, 1)), scale: 1)!
        let px = samplePixel(out, x: 50, y: 50)
        XCTAssertGreaterThan(px.b, 200, "a new base image must not be served the old image's pixels")
        XCTAssertLessThan(px.r, 50)
    }

    // MARK: - Export bounds

    func testFourConnectedSeedRelativeToleranceAndCorners() throws {
        let reds: [UInt8] = [100, 120, 121, 100, 80, 79, 100, 121]
        let data = Data(reds.flatMap { [$0, 0, 0, 255] })
        let base = try XCTUnwrap(CGImage(width: 4, height: 2, bitsPerComponent: 8, bitsPerPixel: 32,
                                         bytesPerRow: 16, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                         provider: CGDataProvider(data: data as CFData)!, decode: nil,
                                         shouldInterpolate: false, intent: .defaultIntent))
        let result = try XCTUnwrap(BackgroundTransparency.remove(from: base, at: .zero, tolerance: 20))
        let alphas = reds.indices.map { samplePixel(result, x: $0 % 4, y: $0 / 4).a }
        XCTAssertEqual(alphas, [0, 0, 255, 255, 0, 255, 255, 255])
        for point in [CGPoint.zero, CGPoint(x: -0.1, y: 1), CGPoint(x: 4, y: 0), CGPoint(x: 0, y: 2)] {
            XCTAssertNil(BackgroundTransparency.remove(from: result, at: point, tolerance: 255))
        }
        for point in [CGPoint(x: 3, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 3, y: 1)] {
            let cleared = try XCTUnwrap(BackgroundTransparency.remove(from: base, at: point, tolerance: 255))
            for index in reds.indices {
                let pixel = samplePixel(cleared, x: index % 4, y: index / 4)
                XCTAssertEqual([pixel.r, pixel.g, pixel.b, pixel.a], [0, 0, 0, 0])
            }
        }
    }

    func testFlattenExpandToFitExpandsCanvas() {
        let base = solidImage(CGSize(width: 50, height: 50), color: (0, 0, 1))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 50, height: 50))
        doc.add(.arrow(SegmentElement(start: CGPoint(x: 40, y: 25),
                                      end: CGPoint(x: 100, y: 25), width: 6)))
        let out = Renderer.flatten(doc, baseImage: base, scale: 1, bounds: .expandToFit)!
        XCTAssertGreaterThan(out.width, 50)
    }

    func testFlattenExpandToFitPreservesTransparency() {
        let base = solidImage(CGSize(width: 50, height: 50), color: (0, 0, 1))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 50, height: 50))
        doc.add(.arrow(SegmentElement(start: CGPoint(x: 40, y: 25),
                                      end: CGPoint(x: 100, y: 25), width: 6)))
        let out = Renderer.flatten(doc, baseImage: base, scale: 1, bounds: .expandToFit)!
        let px = samplePixel(out, x: out.width - 1, y: 1)
        XCTAssertEqual(px.a, 0)
    }

    func testFlattenClipToImagePreservesSize() {
        let base = solidImage(CGSize(width: 50, height: 50), color: (0, 0, 1))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 50, height: 50))
        doc.add(.arrow(SegmentElement(start: CGPoint(x: 40, y: 25),
                                      end: CGPoint(x: 100, y: 25), width: 6)))
        let out = Renderer.flatten(doc, baseImage: base, scale: 1, bounds: .clipToImage)!
        XCTAssertEqual(out.width, 50)
        XCTAssertEqual(out.height, 50)
    }

    func testFlattenDefaultBoundsClips() {
        let base = solidImage(CGSize(width: 50, height: 50), color: (0, 0, 1))
        var doc = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 50, height: 50))
        doc.add(.arrow(SegmentElement(start: CGPoint(x: 40, y: 25),
                                      end: CGPoint(x: 100, y: 25), width: 6)))
        let out = Renderer.flatten(doc, baseImage: base, scale: 1)!
        XCTAssertEqual(out.width, 50, "default bounds should clip")
    }

    func testSuggestedSizeGrowsWithContent() {
        let short = TextElement(origin: .zero, size: CGSize(width: 220, height: 44), string: "Hi")
        let long = TextElement(origin: .zero, size: CGSize(width: 220, height: 44),
                               string: String(repeating: "wrap me around ", count: 10))
        let shortSize = Renderer.suggestedSize(for: short)
        let longSize = Renderer.suggestedSize(for: long)
        XCTAssertEqual(shortSize.width, 220, "width is the wrap constraint and must not change")
        XCTAssertEqual(longSize.width, 220)
        XCTAssertGreaterThan(longSize.height, shortSize.height, "long text needs more lines")
        XCTAssertGreaterThan(longSize.height, 44, "overflowing text must outgrow the initial box")
    }

    func testSuggestedSizeForEmptyStringShrinksToMinimum() {
        let element = TextElement(origin: .zero, size: CGSize(width: 220, height: 300), string: "")
        let size = Renderer.suggestedSize(for: element)
        XCTAssertEqual(size.width, 220, "width is the wrap constraint and must not change")
        XCTAssertEqual(size.height, element.font.pointSize + 8,
                       "empty text should shrink back to the one-line minimum")
    }

    /// CoreText drops lines that don't fit the frame rect, so an overflowing
    /// string in the initial 220x44 box rendered nothing. After resizing to
    /// `suggestedSize`, the wrapped lines below the first must be visible.
    func testOverflowingTextRendersAfterResize() {
        let canvas = CGSize(width: 400, height: 400)
        let base = solidImage(canvas, color: (1, 1, 1))
        var element = TextElement(origin: CGPoint(x: 10, y: 10),
                                  size: CGSize(width: 220, height: 44),
                                  string: String(repeating: "wrap me around ", count: 10),
                                  color: RGBAColor(r: 1, g: 0, b: 0))
        element.size = Renderer.suggestedSize(for: element)

        var doc = Document(baseImage: .pngData(Data()), canvasSize: canvas)
        doc.add(.text(element))
        let out = Renderer.flatten(doc, baseImage: base, scale: 1)!

        let w = out.width, h = out.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8,
                            bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(out, in: CGRect(x: 0, y: 0, width: w, height: h))

        func hasRedPixel(rows: Range<Int>) -> Bool {
            for y in rows {
                for x in 10..<230 {
                    let i = (y * w + x) * 4
                    if buf[i] > 180 && buf[i + 1] < 100 && buf[i + 2] < 100 { return true }
                }
            }
            return false
        }
        XCTAssertTrue(hasRedPixel(rows: 10..<54), "first line should render")
        XCTAssertTrue(hasRedPixel(rows: 54..<(10 + Int(element.size.height))),
                      "wrapped lines beyond the original 44pt box should render")
    }

    private func checkerImage(_ size: Int) -> CGImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: 0, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        for y in 0..<size where y % 2 == 0 {
            ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
            ctx.fill(CGRect(x: 0, y: y, width: size, height: 1))
        }
        return ctx.makeImage()!
    }

    private func samplePixel(_ image: CGImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int, a: Int) {
        let w = image.width, h = image.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8,
                            bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let i = (y * w + x) * 4
        return (Int(buf[i]), Int(buf[i + 1]), Int(buf[i + 2]), Int(buf[i + 3]))
    }

    private func pixelHash(_ image: CGImage) -> Int {
        guard let data = image.dataProvider?.data as Data? else { return 0 }
        return data.reduce(into: Hasher()) { $0.combine($1) }.finalize()
    }
}

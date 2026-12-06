import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
import AnnotationModel
import AnnotationRender
@testable import Kakico

@MainActor
final class BackgroundTransparencyTests: XCTestCase {
    private func image(_ reds: [UInt8], width: Int) throws -> CGImage {
        let data = Data(reds.flatMap { [$0, 0, 0, 255] })
        return try XCTUnwrap(CGImage(width: width, height: reds.count / width, bitsPerComponent: 8,
                                     bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                     provider: CGDataProvider(data: data as CFData)!, decode: nil,
                                     shouldInterpolate: false, intent: .defaultIntent))
    }

    private func rgba(_ image: CGImage) throws -> [UInt8] {
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                              bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self),
                                         count: image.width * image.height * 4))
    }

    func testFourConnectedSeedRelativeToleranceAndCorners() throws {
        let base = try image([100, 120, 121, 100, 80, 79, 100, 121], width: 4)
        let result = try XCTUnwrap(BackgroundTransparency.remove(from: base, at: .zero, tolerance: 20))
        let bytes = try rgba(result)
        XCTAssertEqual(stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }, [0, 0, 255, 255, 0, 255, 255, 255])
        for point in [CGPoint.zero, CGPoint(x: -0.1, y: 1), CGPoint(x: 4, y: 0), CGPoint(x: 0, y: 2)] {
            XCTAssertNil(BackgroundTransparency.remove(from: result, at: point, tolerance: 255))
        }
        for point in [CGPoint(x: 3, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 3, y: 1)] {
            let cleared = try XCTUnwrap(BackgroundTransparency.remove(from: base, at: point, tolerance: 255))
            XCTAssertTrue(try rgba(cleared).allSatisfy { $0 == 0 })
        }
    }

    func testZoomedClickAfterCropAndPanRegistersOneImageEdit() async throws {
        let controller = CanvasController()
        controller.loadImage(try image(Array(0..<64), width: 8))
        controller.document?.crop = CGRect(x: 2, y: 1, width: 4, height: 4)
        controller.applyCrop()
        let base = try XCTUnwrap(controller.baseImage)
        controller.document?.add(.line(SegmentElement(start: .zero, end: CGPoint(x: 1, y: 1), width: 1)))
        let document = controller.document
        controller.exportBounds = .clipToImage
        controller.zoomMode = .percent(2)
        controller.tool = .backgroundTransparency
        controller.colorTolerance = 0
        let view = CanvasNSView(frame: CGRect(x: 0, y: 0, width: 4, height: 4))
        view.controller = controller
        let scroll = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                           wheel1: 0, wheel2: 2, wheel3: 0).flatMap(NSEvent.init(cgEvent:)))
        view.scrollWheel(with: scroll)
        let rect = ZoomMath.imageRect(canvas: CGSize(width: 4, height: 4), viewport: view.bounds.size,
                                      scale: 2, pan: CGVector(dx: scroll.scrollingDeltaX, dy: 0))
        let point = CGPoint(x: rect.minX + 3, y: rect.maxY - 5)
        let click = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                     windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        view.mouseDown(with: click)
        XCTAssertTrue(controller.isRemovingBackground)
        while controller.isRemovingBackground { await Task.yield() }
        let edited = try XCTUnwrap(controller.baseImage)
        let bytes = try rgba(edited)
        XCTAssertEqual(bytes[(2 * 4 + 1) * 4 + 3], 0)
        XCTAssertEqual(controller.document, document)
        controller.removeBackground(at: CGPoint(x: 1, y: 2))
        while controller.isRemovingBackground { await Task.yield() }
        controller.undo()
        XCTAssertTrue(controller.baseImage === base)
        controller.redo()
        XCTAssertTrue(controller.baseImage === edited)
    }

    func testFormatsClipboardAndDragPreserveRemovedPixels() async throws {
        let controller = CanvasController()
        controller.loadImage(try image(Array(repeating: 130, count: 256), width: 16))
        controller.removeBackground(at: .zero)
        while controller.isRemovingBackground { await Task.yield() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        for bounds in [ExportBounds.clipToImage, .expandToFit] {
            controller.exportBounds = bounds
            let flat = try XCTUnwrap(ExportService.flatten(controller))
            for type in [UTType.png, .webP, .jpeg] {
                let data = try XCTUnwrap(Renderer.encode(flat, as: type))
                let pixel = try firstPixel(data)
                if type == .jpeg {
                    XCTAssertEqual(pixel, [255, 255, 255, 255])
                } else {
                    XCTAssertEqual(pixel[3], 0)
                }
            }
            ExportService.copyToClipboard(controller, clipboard: board, format: .automatic)
            let drag = DragExportProvider(data: try XCTUnwrap(ExportService.pngData(controller)), fileName: "image.png")
            for type in [NSPasteboard.PasteboardType.png, .tiff] {
                XCTAssertEqual(try firstPixel(XCTUnwrap(board.data(forType: type)))[3], 0)
                XCTAssertEqual(try firstPixel(XCTUnwrap(drag.pasteboardPropertyList(forType: type) as? Data))[3], 0)
            }
        }
    }

    private func firstPixel(_ data: Data) throws -> [UInt8] {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        return Array(try rgba(XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))).prefix(4))
    }
}

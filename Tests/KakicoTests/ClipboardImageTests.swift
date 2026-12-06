import AnnotationRender
import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Kakico

@MainActor
final class ClipboardImageTests: XCTestCase {
    private func copy(width: Int, to clipboard: NSPasteboard, format: ClipboardFormat = .automatic) throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let controller = CanvasController()
        controller.loadImage(try XCTUnwrap(context.makeImage()))
        ExportService.copyToClipboard(controller, clipboard: clipboard, format: format)
    }

    func testExplicitFormatCopiesOnlySelectedEncoding() throws {
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        for format in ClipboardFormat.allCases {
            guard let type = format.type else { continue }
            try copy(width: 8, to: clipboard, format: format)
            let pasteboardType = NSPasteboard.PasteboardType(type.identifier)
            XCTAssertEqual(clipboard.pasteboardItems?.first?.types, [pasteboardType])
            let data = try XCTUnwrap(clipboard.data(forType: pasteboardType))
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            XCTAssertEqual(CGImageSourceGetType(source) as String?, type.identifier)
        }
    }

    func testWebPClipboardRoundTripAndLosslessPreference() throws {
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        try copy(width: 8, to: clipboard)
        let webPType = NSPasteboard.PasteboardType(UTType.webP.identifier)
        let data = try XCTUnwrap(clipboard.data(forType: webPType))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.webP.identifier)
        clipboard.clearContents()
        XCTAssertTrue(clipboard.setData(data, forType: webPType))
        XCTAssertEqual(ExportService.clipboardImage(from: clipboard)?.width, 8)

        try copy(width: 16_384, to: clipboard)
        XCTAssertNil(clipboard.data(forType: webPType))
        XCTAssertNotNil(clipboard.data(forType: .png))
        XCTAssertNotNil(clipboard.data(forType: .tiff))
        // Add the 8px WebP alongside the 16,384px PNG/TIFF to verify lossless types take precedence.
        XCTAssertTrue(clipboard.setData(data, forType: webPType))
        XCTAssertEqual(ExportService.clipboardImage(from: clipboard)?.width, 16_384)
    }

    func testDragExportProviderFormats() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 8, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let image = try XCTUnwrap(context.makeImage())
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }

        for format in ClipboardFormat.allCases {
            let type = format.type ?? .png
            let data = try XCTUnwrap(Renderer.encode(image, as: type))
            let ext = try XCTUnwrap(type.preferredFilenameExtension)
            let provider = DragExportProvider(data: data, fileName: "test.\(ext)", format: format)
            let types = provider.writableTypes(for: clipboard)
            let expectedType = NSPasteboard.PasteboardType(type.identifier)
            XCTAssertTrue(types.contains(expectedType))
            XCTAssertEqual(provider.pasteboardPropertyList(forType: expectedType) as? Data, data)
            if format == .automatic {
                XCTAssertTrue(types.contains(.tiff))
            } else if format == .tiff {
                XCTAssertEqual(types.filter { $0 == .tiff }.count, 1)
            } else {
                XCTAssertFalse(types.contains(.tiff))
            }
        }
    }
}

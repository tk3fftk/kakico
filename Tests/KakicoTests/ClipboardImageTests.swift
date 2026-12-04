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
        XCTAssertTrue(clipboard.setData(data, forType: webPType))
        XCTAssertEqual(ExportService.clipboardImage(from: clipboard)?.width, 16_384)
    }
}

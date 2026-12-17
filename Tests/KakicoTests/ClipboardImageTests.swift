import AnnotationRender
import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Kakico

@MainActor
final class ClipboardImageTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    private func makeController(width: Int = 8) throws -> CanvasController {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let controller = CanvasController()
        controller.loadImage(try XCTUnwrap(context.makeImage()))
        return controller
    }

    private func copy(width: Int, to clipboard: NSPasteboard, format: ClipboardFormat = .automatic) async throws {
        let controller = try makeController(width: width)
        await ExportService.copyToClipboard(controller, clipboard: clipboard, format: format,
                                            files: ClipboardExportFiles(root: root))?.value
    }

    func testExplicitFormatCopiesOnlySelectedEncoding() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        for format in ClipboardFormat.allCases {
            guard let type = format.type else { continue }
            try await copy(width: 8, to: clipboard, format: format)
            let pasteboardType = NSPasteboard.PasteboardType(type.identifier)
            let types = try XCTUnwrap(clipboard.pasteboardItems?.first?.types)
            XCTAssertEqual(Set(types), format == .webP ? [pasteboardType, .fileURL] : [pasteboardType])
            let data = try XCTUnwrap(clipboard.data(forType: pasteboardType))
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            XCTAssertEqual(CGImageSourceGetType(source) as String?, type.identifier)
        }
    }

    func testWebPClipboardRoundTripAndLosslessPreference() async throws {
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }
        try await copy(width: 8, to: clipboard)
        let webPType = NSPasteboard.PasteboardType(UTType.webP.identifier)
        let data = try XCTUnwrap(clipboard.data(forType: webPType))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.webP.identifier)
        clipboard.clearContents()
        XCTAssertTrue(clipboard.setData(data, forType: webPType))
        XCTAssertEqual(ExportService.clipboardImage(from: clipboard)?.width, 8)

        try await copy(width: 16_384, to: clipboard)
        XCTAssertNil(clipboard.data(forType: webPType))
        XCTAssertNotNil(clipboard.data(forType: .png))
        XCTAssertNotNil(clipboard.data(forType: .tiff))
        // Add the 8px WebP alongside the 16,384px PNG/TIFF to verify lossless types take precedence.
        XCTAssertTrue(clipboard.setData(data, forType: webPType))
        XCTAssertEqual(ExportService.clipboardImage(from: clipboard)?.width, 16_384)
    }

    func testStoredPreferenceAndWebPFileContents() async throws {
        let clipboard = NSPasteboard.withUniqueName()
        let defaults = UserDefaults.standard
        let key = ClipboardFormat.preferenceKey
        let previous = defaults.object(forKey: key)
        defer {
            defaults.set(previous, forKey: key)
            clipboard.releaseGlobally()
            try? FileManager.default.removeItem(at: root)
        }
        let controller = try makeController()
        let files = ClipboardExportFiles(root: root)
        defaults.set(ClipboardFormat.webP.rawValue, forKey: key)
        await ExportService.copyToClipboard(controller, clipboard: clipboard, files: files)?.value
        let url = try XCTUnwrap(ExportService.currentFile(on: clipboard))
        XCTAssertEqual(url.lastPathComponent, "annotated.webp")
        XCTAssertEqual(try Data(contentsOf: url), clipboard.data(forType: ExportService.webPType))
        XCTAssertEqual(ExportService.clipboardImage(from: clipboard)?.width, 8)

        defaults.set(ClipboardFormat.automatic.rawValue, forKey: key)
        await ExportService.copyToClipboard(controller, clipboard: clipboard, files: files)?.value
        XCTAssertNil(clipboard.string(forType: .fileURL))
        XCTAssertNotNil(clipboard.data(forType: .png))
    }

    func testWebPFallbackAndSupersededCopies() async throws {
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: root)
        }
        let controller = try makeController()
        try Data().write(to: root)
        for files in [ClipboardExportFiles(root: root), ClipboardExportFiles(root: root, fileLimit: 1)] {
            await ExportService.copyToClipboard(controller, clipboard: board, format: .webP, files: files)?.value
            XCTAssertNil(board.string(forType: .fileURL))
            XCTAssertNotNil(board.data(forType: ExportService.webPType))
        }
        let files = ClipboardExportFiles(root: root)
        let first = ExportService.copyToClipboard(controller, clipboard: board, format: .webP, files: files)
        ExportService.copyToClipboard(controller, clipboard: board, format: .png)
        await first?.value
        XCTAssertEqual(board.pasteboardItems?.first?.types, [.png])

        let second = ExportService.copyToClipboard(controller, clipboard: board, format: .webP, files: files)
        board.clearContents()
        board.setString("new copy", forType: .string)
        await second?.value
        XCTAssertEqual(board.string(forType: .string), "new copy")
    }

    func testCapacityAndExpirationProtectCurrentFile() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let files = ClipboardExportFiles(root: root, capacity: 8)
        let data = Data(count: 4)
        let first = await files.write(data, named: "one.webp", protecting: nil)
        let current = try XCTUnwrap(first)
        let second = await files.write(data, named: "two.webp", protecting: current)
        let old = try XCTUnwrap(second)
        let third = await files.write(data, named: "three.webp", protecting: current)
        let latest = try XCTUnwrap(third)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertEqual(try Data(contentsOf: current), data)
        XCTAssertEqual(try Data(contentsOf: latest), data)
        await files.clean(protecting: current, now: Date().addingTimeInterval(90_000))
        XCTAssertFalse(FileManager.default.fileExists(atPath: latest.path))
        XCTAssertEqual(try Data(contentsOf: current), data)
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

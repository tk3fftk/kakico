import AppKit
import CoreText
import XCTest
import AnnotationModel
import AnnotationRender
@testable import Kakico

@MainActor
final class TextResizeGestureTests: XCTestCase {
    private func makeEditor() throws -> (NSWindow, CanvasNSView, NSTextView, CanvasController) {
        let canvas = DefaultSizeScale.referenceCanvasSize
        let controller = CanvasController()
        controller.document = Document(baseImage: .pngData(Data()), canvasSize: canvas)
        controller.zoomMode = .percent(1)
        controller.tool = .text
        XCTAssertEqual(controller.strokeWidth, 12.8, accuracy: 0.01)
        controller.strokeWidth = 10
        let view = CanvasNSView(frame: CGRect(origin: .zero, size: canvas))
        view.controller = controller
        let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        let click = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: CGPoint(x: 100, y: 800), modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        view.mouseDown(with: click)
        let editor = try XCTUnwrap(view.subviews.compactMap { $0 as? NSTextView }.first)
        return (window, view, editor, controller)
    }

    func testMarkedTextExpandsBeforeConfirmation() throws {
        let (window, _, editor, controller) = try makeEditor()
        defer { window.contentView = nil }
        let initial = editor.frame
        let replacement = NSRange(location: NSNotFound, length: 0)
        for input in ["にほんごのにゅうりょくちゅうです", "日本語の入力中です"] {
            let caret = NSRange(location: input.utf16.count, length: 0)
            editor.setMarkedText(input, selectedRange: caret, replacementRange: replacement)
            XCTAssertTrue(editor.hasMarkedText())
            XCTAssertEqual(editor.selectedRange(), caret)
            XCTAssertGreaterThan(editor.frame.width, initial.width)
            XCTAssertEqual(editor.frame.maxY, initial.maxY)
        }
        editor.unmarkText()
        XCTAssertEqual(editor.string, "日本語の入力中です")
        XCTAssertTrue(controller.isEditingText)
    }

    func testTypingExpandsEditorAndCommitsItsSize() throws {
        let (window, view, editor, controller) = try makeEditor()
        defer { window.contentView = nil }
        let initial = editor.frame
        editor.insertText("A long annotation on one line", replacementRange: NSRange(location: 0, length: 0))
        let single = editor.frame
        XCTAssertGreaterThan(single.width, initial.width)
        editor.insertNewline(nil)
        XCTAssertTrue(editor.string.hasSuffix("\n"))
        let multiline = editor.frame
        XCTAssertGreaterThan(multiline.height, single.height)
        XCTAssertEqual(multiline.width, single.width)
        XCTAssertEqual(multiline.maxY, initial.maxY)
        view.commitTextEditing()
        guard case .text(let text)? = controller.document?.elements.first else {
            return XCTFail("Missing text annotation")
        }
        XCTAssertEqual(text.font.pointSize, 40)
        XCTAssertEqual(text.size, multiline.insetBy(dx: 2, dy: 2).size)
    }

    func testNarrowingBottomRightCornerKeepsFullTextVisible() throws {
        let canvas = CGSize(width: 400, height: 400)
        var text = TextElement(origin: CGPoint(x: 10, y: 10), size: CGSize(width: 280, height: 0),
                               string: "Wrap this annotation across several lines and keep the final word visible.",
                               font: FontSpec(family: "Helvetica", pointSize: 20, bold: false))
        text.size = Renderer.suggestedSize(for: text)
        let controller = CanvasController()
        controller.document = Document(baseImage: .pngData(Data()), canvasSize: canvas, elements: [.text(text)])
        controller.zoomMode = .percent(1)
        controller.tool = .select
        controller.selection = text.id
        let view = CanvasNSView(frame: CGRect(origin: .zero, size: canvas))
        view.controller = controller

        let font = CTFontCreateWithName(text.font.family as CFString, text.font.pointSize, nil)
        let string = NSAttributedString(string: text.string, attributes: [.font: font])
        let framesetter = CTFramesetterCreateWithAttributedString(string)
        func assertFullTextVisible(width: CGFloat, line: UInt = #line) {
            guard case .text(let resized)? = controller.document?.elements.first else {
                return XCTFail("Missing text annotation", line: line)
            }
            XCTAssertEqual(resized.origin, text.origin, line: line)
            XCTAssertEqual(resized.size.width, width, accuracy: 0.01, line: line)
            let path = CGPath(rect: resized.boundingBox(), transform: nil)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(), path, nil)
            let visible = CTFrameGetVisibleStringRange(frame)
            XCTAssertEqual(visible.location, 0, line: line)
            XCTAssertEqual(visible.length, string.length, "Clipped at width \(width)", line: line)
        }

        // At 1:1 the view's Y axis runs opposite to the model's.
        func mouse(_ type: NSEvent.EventType, width: CGFloat) throws -> NSEvent {
            let point = CGPoint(x: text.origin.x + width, y: canvas.height - text.boundingBox().maxY)
            return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                                    windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        assertFullTextVisible(width: 280)
        view.mouseDown(with: try mouse(.leftMouseDown, width: 280))
        for width: CGFloat in [180, 95] {
            view.mouseDragged(with: try mouse(.leftMouseDragged, width: width))
            assertFullTextVisible(width: width)
        }
        view.mouseUp(with: try mouse(.leftMouseUp, width: 95))
        assertFullTextVisible(width: 95)
    }
}

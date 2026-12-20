import AppKit
import XCTest
import AnnotationModel
@testable import Kakico

@MainActor
final class TextEditingGestureTests: XCTestCase {
    func testCreationUsesToolSizeAfterSelectingAnotherGroup() throws {
        let canvas = CGSize(width: 600, height: 400)
        let controller = CanvasController()
        controller.document = Document(baseImage: .pngData(Data()), canvasSize: canvas)
        controller.zoomMode = .percent(1)
        let view = CanvasNSView(frame: CGRect(origin: .zero, size: canvas))
        view.controller = controller
        let text = TextElement(origin: CGPoint(x: 20, y: 20), string: "あ", font: FontSpec(pointSize: 48))
        controller.document?.add(.text(text))
        controller.tool = .rectangle
        controller.strokeWidth = 6
        controller.selection = text.id
        controller.toggleOutline()

        func click(_ point: CGPoint) throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                                            windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                if type == .leftMouseDown { view.mouseDown(with: event) } else { view.mouseUp(with: event) }
            }
        }

        try click(CGPoint(x: 300, y: 200))
        guard case .rectangle(let shape)? = controller.document?.elements.last else { return XCTFail("Missing rectangle") }
        XCTAssertEqual(shape.width, 6)
        XCTAssertEqual(controller.strokeWidth, 6)
        controller.tool = .text
        controller.strokeWidth = 10
        controller.selection = shape.id
        try click(CGPoint(x: 50, y: 60))
        guard case .text(let created)? = controller.document?.elements.last else { return XCTFail("Missing text") }
        XCTAssertEqual(created.font.pointSize, FontSpec.suggestedPointSize(forStrokeWidth: 10))
        XCTAssertTrue(created.hasOutlineAndShadow)
    }

    func testOutsideClickCommitsAndDeselectsBeforeNextTextCreation() throws {
        let canvas = CGSize(width: 500, height: 400)
        let controller = CanvasController()
        controller.document = Document(baseImage: .pngData(Data()), canvasSize: canvas)
        controller.zoomMode = .percent(1)
        controller.tool = .text
        let view = CanvasNSView(frame: CGRect(origin: .zero, size: canvas))
        view.controller = controller

        func click(_ point: CGPoint) throws {
            func event(_ type: NSEvent.EventType) throws -> NSEvent {
                try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                                 windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            }
            view.mouseDown(with: try event(.leftMouseDown))
            view.mouseUp(with: try event(.leftMouseUp))
        }

        try click(CGPoint(x: 30, y: 350))
        let editor = try XCTUnwrap(view.subviews.compactMap { $0 as? NSTextView }.first)
        editor.string = "Hello"
        let outside = CGPoint(x: 300, y: 100)
        try click(outside)
        XCTAssertNil(controller.selection)
        XCTAssertFalse(controller.isEditingText)
        XCTAssertEqual(controller.document?.elements.count, 1)
        guard case .text(let text)? = controller.document?.elements.first else {
            return XCTFail("Missing committed text")
        }
        XCTAssertEqual(text.string, "Hello")

        try click(outside)
        XCTAssertTrue(controller.isEditingText)
        XCTAssertEqual(controller.document?.elements.count, 2)
        try click(CGPoint(x: 30, y: 350))
        XCTAssertNil(controller.selection)
        XCTAssertFalse(controller.isEditingText)
        XCTAssertEqual(controller.document?.elements.count, 1)
    }

    func testWindowClickCommitsMarkedTextAndRestoresFocus() throws {
        let (window, board, controller, editor) = try beginMarkedTextEditing()
        defer { window.close() }
        try click(CGPoint(x: 480, y: 100), in: board)
        XCTAssertTrue(window.firstResponder === board.canvas)
        XCTAssertFalse(editor.hasMarkedText())
        XCTAssertNil(controller.selection)
        XCTAssertFalse(controller.isEditingText)
        let committed = controller.document
        guard case .text(let text)? = committed?.elements.first else { return XCTFail("Missing text") }
        XCTAssertEqual(text.string, "にほん")
        controller.undo()
        XCTAssertNotEqual(controller.document, committed)
        controller.redo()
        XCTAssertEqual(controller.document, committed)

        try click(CGPoint(x: 480, y: 100), in: board)
        XCTAssertTrue(controller.isEditingText)
        try click(CGPoint(x: 10, y: 100), in: board)
        XCTAssertTrue(window.firstResponder === board.canvas)
        XCTAssertNil(controller.selection)
        XCTAssertFalse(controller.isEditingText)
        XCTAssertEqual(controller.document, committed)
    }

    func testChangingToolCommitsTextAndReturnsFocusToCanvas() throws {
        let (window, board, controller, editor) = try beginMarkedTextEditing()
        defer { window.close() }
        controller.tool = .arrow

        XCTAssertEqual(controller.tool, .arrow)
        XCTAssertNil(controller.selection)
        XCTAssertFalse(controller.isEditingText)
        XCTAssertTrue(window.firstResponder === board.canvas)
        XCTAssertNil(editor.superview)
        guard case .text(let text)? = controller.document?.elements.first else { return XCTFail("Missing text") }
        XCTAssertEqual(text.string, "にほん")

        controller.tool = .text
        try click(CGPoint(x: 480, y: 100), in: board)
        XCTAssertTrue(controller.isEditingText)
        controller.tool = .select
        XCTAssertEqual(controller.document?.elements.count, 1)
        XCTAssertFalse(controller.isEditingText)
        XCTAssertTrue(window.firstResponder === board.canvas)
    }

    private func beginMarkedTextEditing() throws -> (NSWindow, CanvasBoardView, CanvasController, NSTextView) {
        _ = NSApplication.shared
        let frame = CGRect(x: 0, y: 0, width: 600, height: 448)
        let window = NSWindow(contentRect: frame, styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let board = CanvasBoardView(frame: frame)
        let controller = CanvasController()
        controller.document = Document(baseImage: .pngData(Data()), canvasSize: CGSize(width: 500, height: 400))
        controller.tool = .text
        board.canvas.controller = controller
        window.contentView = board
        board.needsLayout = true
        board.layoutSubtreeIfNeeded()

        try click(CGPoint(x: 110, y: 360), in: board)
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.hasMarkedText())
        return (window, board, controller, editor)
    }

    private func click(_ point: CGPoint, in board: CanvasBoardView) throws {
        let window = try XCTUnwrap(board.window)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            // sendEvent consumes clicks for activation in an inactive XCTest host.
            let target = try XCTUnwrap(board.hitTest(point))
            if type == .leftMouseDown {
                if target.acceptsFirstResponder { window.makeFirstResponder(target) }
                target.mouseDown(with: event)
            } else {
                target.mouseUp(with: event)
            }
        }
    }
}

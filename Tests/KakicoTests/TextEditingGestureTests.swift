import AppKit
import XCTest
import AnnotationModel
@testable import Kakico

@MainActor
final class TextEditingGestureTests: XCTestCase {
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
}

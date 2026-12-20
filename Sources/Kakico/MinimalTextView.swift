import AppKit
import AnnotationRender

final class MinimalTextView: NSTextView, @MainActor NSLayoutManagerDelegate {
    var effects: TextEffects? {
        didSet { if effects != oldValue { needsDisplay = true } }
    }
    private var drawingStroke = false

    // Draw a separate outline pass without touching the IME's marked attributes.
    override func draw(_ dirtyRect: NSRect) {
        guard let effects, let manager = layoutManager, let container = textContainer,
              let context = NSGraphicsContext.current?.cgContext else {
            super.draw(dirtyRect)
            return
        }
        let range = manager.glyphRange(for: container)
        effects.draw(in: context, bounds: bounds) {
            drawingStroke = true
            manager.drawGlyphs(forGlyphRange: range, at: textContainerOrigin)
            drawingStroke = false
            super.draw(dirtyRect)
        }
    }

    func layoutManager(_ layoutManager: NSLayoutManager,
                       shouldUseTemporaryAttributes attrs: [NSAttributedString.Key: Any],
                       forDrawingToScreen toScreen: Bool, atCharacterIndex charIndex: Int,
                       effectiveRange effectiveCharRange: NSRangePointer?) -> [NSAttributedString.Key: Any]? {
        guard drawingStroke, let effects else { return attrs }
        var result = attrs
        result[.strokeWidth] = TextEffects.strokePercent
        result[.strokeColor] = nsColor(effects.outline).withAlphaComponent(textColor?.alphaComponent ?? 1)
        return result
    }

    // IME composition can update the string without sending textDidChange.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        (delegate as? CanvasNSView)?.syncTextEditorFrame()
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        menu.items.removeAll { item in
            if let action = item.action {
                return blockedMenuActions.contains(action)
            }
            return blockedMenuTitles.contains(item.title)
        }
        while menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
        while menu.items.first?.isSeparatorItem == true { menu.removeItem(at: 0) }
    }
}

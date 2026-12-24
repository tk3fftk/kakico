import AnnotationModel
import AnnotationRender
import CoreText
import XCTest

final class AnnotationFontTests: XCTestCase {
    func testMixedTextUsesFixedFontsAtExportAndEditingScales() {
        for scale: CGFloat in [1, 2] {
            let font = FontSpec(pointSize: 20).annotationFont(scale: scale)
            let text = NSAttributedString(string: "ABC123日本語かなカナ", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font
            ])
            let line = CTLineCreateWithAttributedString(text)
            for case let run as CTRun in CTLineGetGlyphRuns(line) as NSArray {
                let attributes = CTRunGetAttributes(run) as NSDictionary
                let resolved = attributes[kCTFontAttributeName] as! CTFont
                let start = CTRunGetStringRange(run).location
                let expected = start < 6 ? "HelveticaNeue-Bold" : "HiraginoSans-W6"
                XCTAssertEqual(CTFontCopyPostScriptName(resolved) as String, expected)
                XCTAssertEqual(CTFontGetSize(resolved), 20 * scale)
            }
        }
    }
}

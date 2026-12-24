import AnnotationModel
import CoreText
import Foundation

public extension FontSpec {
    func annotationFont(scale: CGFloat = 1) -> CTFont {
        let size = pointSize * scale
        let base = CTFontCreateWithName(family as CFString, size, nil)
        let latin = bold
            ? CTFontCreateCopyWithSymbolicTraits(base, size, nil, .traitBold, .traitBold) ?? base
            : base
        let japanese = CTFontDescriptorCreateWithNameAndSize("HiraginoSans-W6" as CFString, size)
        let attributes = [kCTFontCascadeListAttribute: [japanese]] as CFDictionary
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes)
        return CTFontCreateCopyWithAttributes(latin, size, nil, descriptor)
    }
}

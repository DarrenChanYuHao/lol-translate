import Foundation

/// Canonical Unicode script predicates shared by language detection and translation validation.
public enum ScriptClassifier {
    /// Strictly Vietnamese-unique characters that cannot appear in normal English or ASCII OCR noise.
    public static let uniquelyVietnameseScalars: Set<UnicodeScalar> = Set(
        "ăâđêôơưĂÂĐÊÔƠƯấầẩẫậắằẳẵặếềểễệốồổỗộớờởỡợứừửữựảãạẻẽẹỉĩịỏõọủũụỷỹỵ".unicodeScalars
    )

    /// Broader Vietnamese accented letters (used when multiple accented letters appear in one message).
    public static let generalVietnameseScalars: Set<UnicodeScalar> = Set(
        "ăâđêôơưĂÂĐÊÔƠƯáàảãạấầẩẫậắằẳẵặéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữựýỳỷỹỵ".unicodeScalars
    )

    public static func isHangul(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xD7B0...0xD7FF:
            return true
        default:
            return false
        }
    }

    public static func isThai(_ scalar: UnicodeScalar) -> Bool {
        (0x0E00...0x0E7F).contains(scalar.value)
    }

    public static func isHan(_ scalar: UnicodeScalar) -> Bool {
        (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
    }

    public static func isNonLatinSEAScript(_ scalar: UnicodeScalar) -> Bool {
        isHangul(scalar) || isThai(scalar) || isHan(scalar)
    }

    public static func isPureLatinOrASCII(_ text: String) -> Bool {
        !text.unicodeScalars.contains(where: isNonLatinSEAScript)
    }

    /// True if translated English output still contains Hangul, Thai, Han, or uniquely Vietnamese diacritics.
    public static func containsUntranslatedNonEnglishScript(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            isNonLatinSEAScript(scalar) || uniquelyVietnameseScalars.contains(scalar)
        }
    }
}

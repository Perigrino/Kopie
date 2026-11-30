import AppKit
import Foundation

/// A block-level, presentation-ready version of a copied rich-text document.
///
/// The normalizer throws away the source document's typography (fonts, point
/// sizes, colours, indents) and rebuilds it with Kopie's reader scale. Inline
/// emphasis (bold, italic, underline, strikethrough, links) is preserved; code
/// is lifted out into its own blocks so it can be syntax-highlighted with the
/// same palette as the rest of the app.
///
/// Parsing happens off the main thread in `RichTextRepresentation.resolve`;
/// the resulting document is immutable and safe to hand back to the UI.
public struct RichTextDocument: @unchecked Sendable {

    public enum Block: @unchecked Sendable {
        case heading(level: Int, text: NSAttributedString)
        case paragraph(NSAttributedString)
        case listItem(text: NSAttributedString, marker: String, depth: Int)
        case quote(NSAttributedString)
        case code(language: CodeLanguage, code: String)
        case imagePlaceholder
    }

    public let blocks: [Block]
    public let usedFallback: Bool

    public init(blocks: [Block], usedFallback: Bool = false) {
        self.blocks = blocks
        self.usedFallback = usedFallback
    }

    /// Plain-text projection, used for fallbacks, copy actions and preview
    /// measurements.
    public var plainText: String {
        blocks.map { block in
            switch block {
            case .heading(_, let text), .paragraph(let text), .quote(let text):
                return text.string
            case .listItem(let text, _, _):
                return text.string
            case .code(_, let code):
                return code
            case .imagePlaceholder:
                return "[image]"
            }
        }
        .joined(separator: "\n")
    }

    /// The first code block's language, when the document has one.
    public var dominantCodeLanguage: CodeLanguage? {
        for block in blocks {
            if case .code(let language, _) = block { return language }
        }
        return nil
    }

    /// True when the document is essentially a single code payload (a rich
    /// copy from an IDE, for example) rather than prose that happens to
    /// contain a snippet. Callers route these to the full code card.
    public var isCodeDominant: Bool {
        var codeChars = 0
        var proseChars = 0
        var headings = 0
        for block in blocks {
            switch block {
            case .code(_, let code):
                codeChars += code.count
            case .heading:
                headings += 1
            case .paragraph(let text), .quote(let text):
                proseChars += text.length
            case .listItem(let text, _, _):
                proseChars += text.length
            case .imagePlaceholder:
                break
            }
        }
        guard headings == 0, codeChars > 0 else { return false }
        return proseChars == 0
            || Double(codeChars) / Double(codeChars + proseChars) >= 0.85
    }
}

/// Rebuilds copied rich text into `RichTextDocument` blocks.
///
/// Heuristics are intentionally conservative: monospaced runs are the code
/// signal, relative font size is the heading signal, and paragraph indents are
/// the quote signal. When a signal is missing the block stays ordinary body
/// text — never the other way round.
public enum RichTextNormalizer {

    public static let bodySize: CGFloat = 13
    public static let codeSize: CGFloat = 12

    // MARK: - Entry points

    public static func normalize(_ source: NSAttributedString) -> RichTextDocument {
        let cleaned = replacingAttachments(source)
        let body = dominantFontSize(cleaned) ?? bodySize
        var blocks: [RichTextDocument.Block] = []
        var codeLines: [String] = []

        func flushCode() {
            while codeLines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
                codeLines.removeLast()
            }
            guard !codeLines.isEmpty else { return }
            let code = codeLines.joined(separator: "\n")
            blocks.append(.code(language: CodeLanguageDetector.detect(content: code), code: code))
            codeLines.removeAll()
        }

        for line in lines(of: cleaned) {
            let text = line.string
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                if !codeLines.isEmpty { codeLines.append("") }
                continue
            }

            if isCodeLine(line) {
                codeLines.append(text)
                continue
            }
            if !codeLines.isEmpty { flushCode() }

            if let level = headingLevel(for: line, bodySize: body) {
                blocks.append(.heading(
                    level: level,
                    text: normalizeInline(line, size: headingSize(level), heading: true)))
                continue
            }

            if let list = listInfo(line) {
                blocks.append(.listItem(
                    text: normalizeInline(list.content, size: bodySize, heading: false),
                    marker: list.marker,
                    depth: list.depth))
                continue
            }

            if isQuote(line) {
                let content = quoteContent(line)
                blocks.append(.quote(
                    normalizeInline(content, size: bodySize, heading: false,
                                    color: .secondaryLabelColor)))
                continue
            }

            if text.trimmingCharacters(in: .whitespaces) == "[image]" {
                blocks.append(.imagePlaceholder)
                continue
            }

            blocks.append(.paragraph(
                normalizeInline(line, size: bodySize, heading: false)))
        }
        if !codeLines.isEmpty { flushCode() }

        if blocks.isEmpty {
            let plain = cleaned.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !plain.isEmpty {
                blocks.append(.paragraph(
                    normalizeInline(NSAttributedString(string: plain),
                                    size: bodySize, heading: false)))
            }
        }
        return RichTextDocument(blocks: blocks, usedFallback: false)
    }

    /// Fallback path when the RTF/HTML payload cannot be parsed. Detects a
    /// whole-code payload so a failed rich parse of code still reads as code.
    public static func normalizePlain(_ text: String) -> RichTextDocument {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return RichTextDocument(blocks: [], usedFallback: true)
        }

        let language = CodeLanguageDetector.detect(content: normalized)
        if language != .plainText, normalized.contains("\n") {
            return RichTextDocument(
                blocks: [.code(language: language, code: normalized)],
                usedFallback: true)
        }

        let paragraphs = normalized
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let blocks = paragraphs.map {
            RichTextDocument.Block.paragraph(
                normalizeInline(NSAttributedString(string: $0),
                                size: bodySize, heading: false))
        }
        return RichTextDocument(blocks: blocks, usedFallback: true)
    }

    // MARK: - Line extraction

    private static func lines(of source: NSAttributedString) -> [NSAttributedString] {
        let ns = source.string as NSString
        guard ns.length > 0 else { return [] }
        var out: [NSAttributedString] = []
        var index = 0
        while index < ns.length {
            let range = ns.lineRange(for: NSRange(location: index, length: 0))
            var length = range.length
            while length > 0 {
                let ch = ns.character(at: range.location + length - 1)
                if ch == 10 || ch == 13 { length -= 1 } else { break }
            }
            out.append(source.attributedSubstring(
                from: NSRange(location: range.location, length: length)))
            index = NSMaxRange(range)
        }
        return out
    }

    // MARK: - Signals

    private static func dominantFontSize(_ source: NSAttributedString) -> CGFloat? {
        var weights: [CGFloat: Int] = [:]
        let full = NSRange(location: 0, length: source.length)
        source.enumerateAttribute(.font, in: full) { value, range, _ in
            guard let font = value as? NSFont else { return }
            let text = (source.string as NSString).substring(with: range)
            let count = text.trimmingCharacters(in: .whitespacesAndNewlines).count
            weights[font.pointSize, default: 0] += max(count, 1)
        }
        return weights.max(by: { $0.value < $1.value })?.key
    }

    private static func monospacedFraction(_ source: NSAttributedString) -> Double {
        guard source.length > 0 else { return 0 }
        var mono = 0
        var total = 0
        let full = NSRange(location: 0, length: source.length)
        source.enumerateAttribute(.font, in: full) { value, range, _ in
            let text = (source.string as NSString).substring(with: range)
            let count = text.trimmingCharacters(in: .whitespacesAndNewlines).count
            guard count > 0 else { return }
            total += count
            if let font = value as? NSFont, font.isFixedPitch {
                mono += count
            }
        }
        return total == 0 ? 0 : Double(mono) / Double(total)
    }

    private static func isCodeLine(_ line: NSAttributedString) -> Bool {
        let text = line.string.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return false }
        // Monospaced runs are the strongest signal: `<pre>` and IDE copies
        // mark the whole line monospaced, while a prose line with one inline
        // code span does not reach this fraction.
        if monospacedFraction(line) >= 0.6 { return true }
        let signals = ["func ", "let ", "var ", "class ", "struct ", "enum ",
                       "import ", "def ", "fn ", "public ", "private ", "return ",
                       "if (", "for (", "while (", "=>", "->", "::", "console.log",
                       "print(", "SELECT ", "INSERT ", "UPDATE ", "DELETE "]
        let indented = line.string.hasPrefix(" ") || line.string.hasPrefix("\t")
        return indented && signals.contains(where: { text.contains($0) })
    }

    private static func headingLevel(for line: NSAttributedString, bodySize: CGFloat) -> Int? {
        guard let size = dominantFontSize(line) else { return nil }
        if size >= bodySize * 1.50 { return 1 }
        if size >= bodySize * 1.25 { return 2 }
        if size >= bodySize * 1.06 { return 3 }
        return nil
    }

    private static func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 18
        case 2: return 16
        default: return 14
        }
    }

    private static func listInfo(_ line: NSAttributedString)
        -> (marker: String, depth: Int, content: NSAttributedString)? {
        let text = line.string

        // HTML/RTF lists carry their structure in the paragraph style.
        if let style = line.attribute(.paragraphStyle, at: 0, effectiveRange: nil)
            as? NSParagraphStyle, !style.textLists.isEmpty {
            let depth = max(0, style.textLists.count - 1)
            let format = style.textLists.last?.markerFormat.rawValue ?? ""
            let ordered = format.contains("decimal")
                || format.contains("roman")
                || format.contains("alpha")
            let marker = ordered ? "1." : "•"
            // The converted line keeps its original list indent (a tab) as
            // leading whitespace; the reader draws the marker itself, so strip
            // it or the bullet sits far from the text.
            return (marker, depth, trimmingLeadingWhitespace(line))
        }

        // Fall back to a leading marker in the text.
        let pattern = #"^\s*([•▪◦‣·]|\d+[.)]|[-*])\s+"#
        guard let range = text.range(of: pattern, options: .regularExpression) else {
            return nil
        }
        let markerText = String(text[range]).trimmingCharacters(in: .whitespaces)
        let marker = markerText.hasSuffix(".") || markerText.hasSuffix(")") ? markerText : "•"
        let depth = max(0, text.prefix(while: { $0 == " " || $0 == "\t" }).count / 2)
        let nsRange = NSRange(range, in: text)
        let content = line.attributedSubstring(
            from: NSRange(location: NSMaxRange(nsRange),
                          length: max(0, line.length - NSMaxRange(nsRange))))
        return (marker, depth, content)
    }

    /// Strips leading spaces/tabs (which a converted `<li>` line keeps as an
    /// original indent) while preserving the run attributes, so the marker we
    /// draw next to the text isn't separated by a ghost indent.
    private static func trimmingLeadingWhitespace(_ line: NSAttributedString) -> NSAttributedString {
        let s = line.string
        var start = 0
        while start < s.count {
            let ch = s[s.index(s.startIndex, offsetBy: start)]
            if ch == " " || ch == "\t" { start += 1 } else { break }
        }
        guard start > 0 else { return line }
        return line.attributedSubstring(from: NSRange(location: start,
                                                      length: max(0, line.length - start)))
    }

    private static func isQuote(_ line: NSAttributedString) -> Bool {
        let text = line.string.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("> ") || text == ">" { return true }
        guard let style = line.attribute(.paragraphStyle, at: 0, effectiveRange: nil)
            as? NSParagraphStyle else { return false }
        return style.headIndent >= 18
    }

    private static func quoteContent(_ line: NSAttributedString) -> NSAttributedString {
        let text = line.string
        if text.hasPrefix("> ") {
            return line.attributedSubstring(from: NSRange(location: 2, length: line.length - 2))
        }
        return line
    }

    // MARK: - Inline normalization

    private static func normalizeInline(_ source: NSAttributedString,
                                        size: CGFloat,
                                        heading: Bool,
                                        color: NSColor = .labelColor) -> NSAttributedString {
        let out = NSMutableAttributedString(attributedString: source)
        let full = NSRange(location: 0, length: out.length)
        out.removeAttribute(.backgroundColor, range: full)
        out.removeAttribute(.strokeColor, range: full)
        out.removeAttribute(.strokeWidth, range: full)
        out.removeAttribute(.shadow, range: full)
        out.removeAttribute(.underlineColor, range: full)
        out.removeAttribute(.strikethroughColor, range: full)

        out.enumerateAttribute(.font, in: full) { value, range, _ in
            let font = value as? NSFont
            let traits = font?.fontDescriptor.symbolicTraits ?? []
            let bold = traits.contains(.bold)
            let italic = traits.contains(.italic)
            let mono = font?.isFixedPitch ?? false

            let pointSize = mono ? size * 0.94 : size
            let weight: NSFont.Weight = heading
                ? .semibold
                : (bold ? .bold : .regular)
            var newFont = mono
                ? NSFont.monospacedSystemFont(ofSize: pointSize, weight: weight)
                : NSFont.systemFont(ofSize: pointSize, weight: weight)

            if italic {
                let descriptor = newFont.fontDescriptor.withSymbolicTraits(
                    newFont.fontDescriptor.symbolicTraits.union(.italic))
                newFont = NSFont(descriptor: descriptor, size: pointSize) ?? newFont
            }

            out.addAttribute(.font, value: newFont, range: range)
            if mono {
                out.addAttribute(.backgroundColor,
                                 value: NSColor(calibratedWhite: 0.5, alpha: 0.14),
                                 range: range)
            }
        }

        out.enumerateAttribute(.link, in: full) { value, range, _ in
            if value != nil {
                out.addAttribute(.foregroundColor, value: NSColor.linkColor, range: range)
                out.addAttribute(.underlineStyle,
                                 value: NSUnderlineStyle.single.rawValue,
                                 range: range)
            } else {
                out.addAttribute(.foregroundColor, value: color, range: range)
            }
        }

        let style = NSMutableParagraphStyle()
        style.lineSpacing = heading ? 2 : 5
        style.paragraphSpacing = heading ? 4 : 8
        style.headIndent = 0
        style.firstLineHeadIndent = 0
        out.addAttribute(.paragraphStyle, value: style, range: full)
        return out
    }

    // MARK: - Attachments

    private static func replacingAttachments(_ source: NSAttributedString) -> NSAttributedString {
        let out = NSMutableAttributedString(attributedString: source)
        let full = NSRange(location: 0, length: out.length)
        var replacements: [(NSRange, NSAttributedString)] = []
        out.enumerateAttribute(.attachment, in: full) { value, range, _ in
            guard value != nil else { return }
            var attrs = out.attributes(at: range.location, effectiveRange: nil)
            attrs.removeValue(forKey: .attachment)
            replacements.append((range, NSAttributedString(string: "[image]", attributes: attrs)))
        }
        for (range, replacement) in replacements.reversed() {
            out.replaceCharacters(in: range, with: replacement)
        }
        return out
    }
}

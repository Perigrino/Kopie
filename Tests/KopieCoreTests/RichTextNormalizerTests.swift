import XCTest
import AppKit
@testable import KopieCore

final class RichTextNormalizerTests: XCTestCase {

    private let body = NSFont.systemFont(ofSize: 13)
    private let heading = NSFont.systemFont(ofSize: 24, weight: .bold)
    private let mono = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

    // MARK: - Helpers

    private func line(_ text: String, font: NSFont, color: NSColor = .labelColor) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    }

    private func sampleDocument() -> NSAttributedString {
        let doc = NSMutableAttributedString()
        doc.append(line("Big Title\n", font: heading))
        doc.append(line(
            "This is a long body paragraph that should comfortably outweigh every other run "
            + "in the document so the normalizer picks 13pt as the body size. It keeps going "
            + "for a while to make the estimate stable.\n",
            font: body))

        let inline = NSMutableAttributedString(string: "Use ", attributes: [.font: body])
        inline.append(line("let x = 1", font: mono))
        inline.append(NSAttributedString(string: " here.\n", attributes: [.font: body]))
        doc.append(inline)

        doc.append(line("• First item\n", font: body))
        doc.append(line("    - Nested item\n", font: body))
        doc.append(line("> A quiet quote\n", font: body))

        doc.append(line("func foo() -> Int {\n", font: mono))
        doc.append(line("    return 1\n", font: mono))
        doc.append(line("}\n", font: mono))

        let attachment = NSTextAttachment()
        attachment.image = NSImage(size: NSSize(width: 10, height: 10))
        doc.append(NSAttributedString(attachment: attachment))
        doc.append(line("\n", font: body))
        return doc
    }

    // MARK: - Block structure

    func testNormalizesHeadingsParagraphsListsQuotesCodeAndImages() {
        let document = RichTextNormalizer.normalize(sampleDocument())

        var headings = 0
        var paragraphs = 0
        var lists = 0
        var quotes = 0
        var code = 0
        var images = 0
        var codeLanguage: CodeLanguage?

        for block in document.blocks {
            switch block {
            case .heading(let level, let text):
                headings += 1
                XCTAssertEqual(level, 1)
                XCTAssertEqual(text.string, "Big Title")
            case .paragraph(let text):
                paragraphs += 1
                XCTAssertFalse(text.string.isEmpty)
            case .listItem(let text, let marker, let depth):
                lists += 1
                XCTAssertEqual(text.string, depth == 0 ? "First item" : "Nested item")
                XCTAssertEqual(marker, "•")
                if depth > 0 { XCTAssertEqual(depth, 2) }
            case .quote(let text):
                quotes += 1
                XCTAssertEqual(text.string, "A quiet quote")
            case .code(let language, let text):
                code += 1
                codeLanguage = language
                XCTAssertTrue(text.contains("func foo()"))
            case .imagePlaceholder:
                images += 1
            }
        }

        XCTAssertEqual(headings, 1)
        XCTAssertGreaterThanOrEqual(paragraphs, 2) // body + inline-code paragraph
        XCTAssertEqual(lists, 2)
        XCTAssertEqual(quotes, 1)
        XCTAssertEqual(code, 1)
        XCTAssertEqual(images, 1)
        XCTAssertEqual(codeLanguage, .swift)
        XCTAssertFalse(document.isCodeDominant)
    }

    func testHeadingLevelsUseRelativeSize() {
        let doc = NSMutableAttributedString()
        doc.append(line("One\n", font: NSFont.systemFont(ofSize: 26, weight: .bold)))
        doc.append(line("Two\n", font: NSFont.systemFont(ofSize: 18, weight: .bold)))
        doc.append(line("Three\n", font: NSFont.systemFont(ofSize: 14, weight: .bold)))
        doc.append(line(
            "Body text that is long enough to establish thirteen points as the most common size "
            + "across the document. It needs a reasonable amount of characters.\n",
            font: body))

        let document = RichTextNormalizer.normalize(doc)
        let levels = document.blocks.compactMap { block -> Int? in
            if case .heading(let level, _) = block { return level }
            return nil
        }
        XCTAssertEqual(levels, [1, 2, 3])
    }

    func testInlineCodeKeepsMonospacedRun() {
        let doc = NSMutableAttributedString()
        doc.append(line(
            "This paragraph is long enough to keep the body size stable while it explains "
            + "that you should ", font: body))
        doc.append(line("let value = 42", font: mono))
        doc.append(NSAttributedString(string: " in the editor.\n", attributes: [.font: body]))

        let document = RichTextNormalizer.normalize(doc)
        guard case .paragraph(let paragraph)? = document.blocks.first else {
            return XCTFail("expected a paragraph block")
        }
        var foundMono = false
        paragraph.enumerateAttribute(.font, in: NSRange(location: 0, length: paragraph.length)) { value, _, _ in
            if let font = value as? NSFont, font.isFixedPitch { foundMono = true }
        }
        XCTAssertTrue(foundMono)
    }

    // MARK: - Code dominance

    func testWholeCodeDocumentIsCodeDominant() {
        let doc = NSAttributedString(
            string: "func greet(name: String) -> String {\n    return \"Hello, \\(name)\"\n}",
            attributes: [.font: mono])
        let document = RichTextNormalizer.normalize(doc)
        XCTAssertTrue(document.isCodeDominant)
        XCTAssertEqual(document.dominantCodeLanguage, .swift)
        XCTAssertEqual(document.blocks.count, 1)
    }

    func testProseWithInlineCodeIsNotCodeDominant() {
        let doc = NSMutableAttributedString()
        doc.append(line(
            "A long explanation of what the following expression does and why it matters "
            + "to the reader, with enough prose to outweigh the code. ", font: body))
        doc.append(line("let x = 1", font: mono))
        doc.append(NSAttributedString(string: " is the example.\n", attributes: [.font: body]))

        let document = RichTextNormalizer.normalize(doc)
        XCTAssertFalse(document.isCodeDominant)
    }

    // MARK: - Plain fallback

    func testNormalizePlainSplitsParagraphs() {
        let document = RichTextNormalizer.normalizePlain("First paragraph.\n\nSecond paragraph.")
        XCTAssertTrue(document.usedFallback)
        XCTAssertEqual(document.blocks.count, 2)
        XCTAssertEqual(document.plainText, "First paragraph.\nSecond paragraph.")
    }

    func testNormalizePlainDetectsCodePayload() {
        let document = RichTextNormalizer.normalizePlain("func foo() -> Int {\n    return 1\n}")
        XCTAssertTrue(document.usedFallback)
        XCTAssertTrue(document.isCodeDominant)
        XCTAssertEqual(document.dominantCodeLanguage, .swift)
    }

    // MARK: - Style cleanup

    func testSourceColorsAndFontSizesAreReplaced() {
        let source = NSAttributedString(
            string: "A paragraph with a source colour and a huge font size.\n",
            attributes: [.font: NSFont.systemFont(ofSize: 28),
                         .foregroundColor: NSColor.red,
                         .backgroundColor: NSColor.green])
        let document = RichTextNormalizer.normalize(source)
        guard case .paragraph(let paragraph)? = document.blocks.first else {
            return XCTFail("expected a paragraph block")
        }
        let font = paragraph.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        XCTAssertEqual(font?.pointSize, 13)
        let color = paragraph.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertNotEqual(color, NSColor.red)
        XCTAssertNil(paragraph.attribute(.backgroundColor, at: 0, effectiveRange: nil))
    }

    func testAttachmentBecomesImagePlaceholder() {
        let attachment = NSTextAttachment()
        attachment.image = NSImage(size: NSSize(width: 8, height: 8))
        let doc = NSAttributedString(attachment: attachment)
        let document = RichTextNormalizer.normalize(doc)
        guard case .imagePlaceholder? = document.blocks.first else {
            return XCTFail("expected an image placeholder block")
        }
    }
}

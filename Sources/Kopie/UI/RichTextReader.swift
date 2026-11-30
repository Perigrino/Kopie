import SwiftUI
import AppKit
import KopieCore

/// Shared, block-based renderer for copied rich text.
///
/// The document has already been normalized by `RichTextNormalizer` (off the
/// main thread): body copy is 13pt, headings step down from 18pt, code is
/// lifted into cards. This view only lays the blocks out, so the detail panel
/// and the menu-bar preview render the same content the same way.
struct RichTextReader: View {
    let document: RichTextDocument
    var compact: Bool = false

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 7 : 9) {
            ForEach(Array(document.blocks.enumerated()), id: \.offset) { pair in
                blockView(pair.element)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: RichTextDocument.Block) -> some View {
        switch block {
        case .heading(_, let text):
            Text(AttributedString(text))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

        case .paragraph(let text):
            Text(AttributedString(text))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

        case .listItem(let text, let marker, let depth):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker)
                    .font(.system(size: compact ? 12 : 13, weight: .medium))
                    .foregroundStyle(Theme.textTertiary(for: scheme))
                    .frame(minWidth: 14, alignment: .trailing)
                Text(AttributedString(text))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, CGFloat(depth) * 14)

        case .quote(let text):
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Theme.accent.opacity(0.55))
                    .frame(width: 2)
                Text(AttributedString(text))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 2)

        case .code(let language, let code):
            RichCodeCard(code: code, language: language, compact: compact)

        case .imagePlaceholder:
            Text("[image]")
                .font(.system(size: compact ? 11 : 12, weight: .medium))
                .foregroundStyle(Theme.textTertiary(for: scheme))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Theme.chipColor(for: scheme)))
        }
    }
}

/// The detail panel's rich-text card: a paper surface with a slim header and a
/// vertically scrolling reader. Replaces the old always-dark code card so rich
/// text reads like a document, not like source code.
struct RichTextCard: View {
    let document: RichTextDocument
    let usedFallback: Bool

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Rich Text")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary(for: scheme))
                Spacer()
                if usedFallback {
                    Label("Plain-text fallback", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary(for: scheme))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            Divider().overlay(Theme.hairline(for: scheme))

            ScrollView {
                RichTextReader(document: document)
                    .padding(16)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.contentBackground(for: scheme)))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.hairline(for: scheme), lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A nested code block inside a rich document (and the compact whole-item code
/// view in the preview bubble). Uses the same always-dark card and Kopie
/// syntax palette as the full `FormattedCodeView`, so a function always reads
/// yellow, a type teal, a string orange, regardless of the source app.
struct RichCodeCard: View {
    let code: String
    let language: CodeLanguage
    var compact: Bool = false

    private var highlighted: [NSAttributedString] {
        SyntaxHighlighter.highlightedLines(code, language: language, theme: SyntaxHighlighter.dark)
    }

    private var lineCount: Int {
        max(code.components(separatedBy: "\n").count, 1)
    }

    private var title: String {
        language == .plainText ? "Code" : language.displayName
    }

    var body: some View {
        DarkCodeCard(header: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CodeCardPalette.fg)
                Spacer()
                Text("\(lineCount) line\(lineCount == 1 ? "" : "s")")
                    .font(.system(size: 10))
                    .foregroundStyle(CodeCardPalette.gutter)
            }
        }, content: {
            // Horizontal scroll only: the card shows every line, and whichever
            // enclosing reader (detail card or bubble) scrolls vertically.
            ScrollView(.horizontal) {
                codeText
            }
        })
    }

    /// One `Text` per logical line, as `FormattedCodeView` does. A single
    /// multiline `Text` with `fixedSize(vertical: false)` collapses to one line
    /// inside a horizontal `ScrollView`.
    private var codeText: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(highlighted.enumerated()), id: \.offset) { _, line in
                Text(AttributedString(line))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(12)
    }
}

/// Approximate the rendered height of a normalized document at a given width.
/// Used only by the floating preview bubble, which sizes itself from
/// `NSHostingView.fittingSize`; the detail panel is laid out by its parent.
enum RichTextMetrics {
    static func height(document: RichTextDocument, width: CGFloat) -> CGFloat {
        var total: CGFloat = 0
        let inner = max(80, width - 28)
        for block in document.blocks {
            switch block {
            case .heading(_, let text), .paragraph(let text),
                 .quote(let text), .listItem(let text, _, _):
                let rect = text.boundingRect(
                    with: NSSize(width: inner, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading])
                total += max(15, ceil(rect.height)) + 8
            case .code(_, let code):
                let lines = max(1, code.components(separatedBy: "\n").count)
                total += min(CGFloat(lines) * 17 + 38, 150) + 8
            case .imagePlaceholder:
                total += 22
            }
        }
        return max(44, total + 28)
    }
}

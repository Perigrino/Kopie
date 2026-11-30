feat(ui): implement rich-text reader (detail panel + menu-bar preview)
- Normalized rich text with consistent 13pt body, 5pt line spacing, 8pt paragraph spacing
- Headings: 18pt semibold H1, 16pt semibold H2, 14pt semibold H3
- Code blocks: 12pt monospaced with Kopie syntax palette (purple keywords, teal types, yellow functions, orange strings, green numbers, green-grey comments, blue JSON keys)
- Code-dominant rich items: route to FormattedCodeView with syntax highlighting
- Non-code rich items: render in RichTextCard with RichTextReader
- Menu-bar preview: compact RichTextReader with RichTextMetrics height estimation
- All UI elements use system fonts and system color scheme
- No new dependencies; uses existing AppKit/SwiftUI
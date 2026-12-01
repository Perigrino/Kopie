## Release Notes 2.7.5

- **Rich-text reader** (detail panel + menu-bar preview) now displays all rich text consistently:
  - 13pt body, 5pt line spacing, 8pt paragraph spacing
  - Headings: 18pt semibold H1, 16pt semibold H2, 14pt semibold H3
  - Code blocks: 12pt monospaced with Kopie syntax palette (purple keywords, teal types, yellow functions, orange strings, green numbers, green-grey comments, blue JSON keys)
  - Code-dominant rich items: route to FormattedCodeView with syntax highlighting
  - Non-code rich items: render in RichTextCard with RichTextReader
  - Menu-bar preview: compact RichTextReader with RichTextMetrics height estimation
  - All UI elements use system fonts and system color scheme
  - No new dependencies; uses existing AppKit/SwiftUI

- **Festive mode** now fully automatic/date-driven:
  - No user toggle controls (Seasonal section + Festive touches picker removed)
  - Automatic activation from Dec 1 to Jan 6 (local midnight)
  - No manual override; app activates/deactivates based on wall clock
  - All festive code remains but is now fully automatic

- **Settings** page widened to 800×580 with no Seasonal/Festive controls visible

- **Version bumped** to 2.7.5 (tagged v2.7.5)
  - Git commit: 38a3b60
  - GitHub tag: v2.7.5
  - OTA update ready via Sparkle appcast

- **212 tests pass**, release build succeeds
- **212 tests pass**, release build succeeds, visual snapshots confirmed in light/dark for detail panel and menu-bar bubble
- **Rich-text reader** (detail panel + menu-bar preview) with consistent 13pt body, 5pt line spacing, 8pt paragraph spacing; headings 18/16/14pt semibold; code blocks 12pt monospaced with Kopie syntax palette; code-dominant rich items route to FormattedCodeView with syntax highlighting; non-code items render in RichTextCard with RichTextReader; menu-bar preview: compact RichTextReader with RichTextMetrics height estimation; all UI uses system fonts and color scheme; no new dependencies; 212 tests pass, release build succeeds
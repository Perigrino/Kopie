# Kopie Release Notes

## 2.7.7

**Update notifications, polished.**

The new banner now reads like a sentence instead of raw Markdown.

- Markdown emphasis, code ticks and list markers are stripped from the banner summary, so "**Get notified when an update is ready.**" arrives as plain text.
- Everything else is unchanged: one banner per release, a "View Update" action, automatic dismissal once you act, and Sparkle's own window whenever notifications are off or blocked.
- Updating from 2.7.4 or earlier? This release also brings the update-notification feature and the rich-text reader described below.

**Fixes**

- Banner summaries could show trailing "**" from bold release-note headings.

**Under the hood**

- 212 tests pass; release build verified.

## 2.7.6

**Get notified the moment an update is ready.**

Kopie is a menu-bar app, so Sparkle's update window could open behind your other apps and scheduled checks were easy to miss. Now a Notification Center banner tells you a new version exists — click it and the update window opens with these exact notes.

- New banner: "Kopie 2.7.6 is available", with a short summary of what changed.
- A "View Update" action on the banner takes you straight to the download.
- One banner per release: a newer version replaces the old one instead of stacking.
- Tapping the banner — or choosing "Remind Me Later" / "Skip This Version" — clears it automatically.
- Checks you start yourself ("Check for Updates…", the status menu) still use Sparkle's own window, with no duplicate banner.
- New setting: **Settings → General → Software Update → Notify me when an update is available** (on by default).
- If notifications are off or blocked in System Settings, the standard update window still appears, so releases are never silent.

**Fixes**

- The festive schedule now re-arms its boundaries on the correct dates (December 1 to open, January 7 to close), matching the December 1 → January 6 window.
- Restored the festive tests that were still asserting the old November 25 start.

**Under the hood**

- Update checks still run at most once a day; downloads stay EdDSA-signed and verified before they replace the app.
- 212 tests pass; release build verified.

## 2.7.5

**A calmer spring for rich text and the season.**

- Rich-text items now render the same way in the detail panel and in the menu-bar preview bubble:
  - one readable scale: 13pt body, 5pt line spacing, 8pt paragraph spacing
  - headings at 18pt / 16pt / 14pt semibold
  - code blocks at 12pt monospaced with Kopie's own syntax palette
- Code-heavy rich items open in the code viewer with full highlighting instead of a wall of text.
- Inline code, links, quotes, lists, italic and strikethrough keep their meaning in the reader.
- The reader uses system fonts and follows light/dark appearance; copied content and pasting are unchanged.
- Festive touches are now fully automatic: the snowfall and warm glow appear from December 1 through January 6 and then disappear, with no toggle to manage.
- The Settings window is roomier (800×580) after the festive controls were removed.

**Under the hood**

- 212 tests pass; release build verified in light and dark.

# Paper and ink

The most important thing on Today is a question a partner could have written. The most important thing on reveal is their reply. Keep the screen quiet enough to notice both.

## Compose a page

Use a warm canvas and two folded notes. The berry note is yours and the teal one belongs to your partner. Always include the name or an explicit status. The original drawing lives in [DrawNotes.swift](../tools/DrawNotes.swift). Use the mark at the entrance and in Us. A revealed answer deserves more space than a logo.

On Today, put the question directly on the page, then an open writing surface and a single send action. A second design boxed the question. On small screens it reduced the writing area and made reveal look like a stack of settings. Keep the question free of borders and reserve distinct paper surfaces for actual notes. On reveal, use the same order of names as the rest of the app. Let long names, text and the reset time wrap.

| Intent | SwiftUI | Compose |
| --- | --- | --- |
| App frame | System `TabView` with adaptive sidebar on iPad, split view on Mac | Navigation bar on phones, labelled rail at wider sizes |
| One thought | `Paper.question` using a system serif and large title | Serif `headlineLarge` at 34/41 sp |
| Names, weeks and dates | `Paper.title` and headline | Serif 26/33 and native sans 20/26 |
| Prose and help | Dynamic body, subheadline and caption | Body 17/25 and 14/20 sp |
| A sheet of paper | `.stationery()` with an increased-contrast border | `PaperSurface` with a solid container and medium shape |
| Primary action | `Primary`, glass prominent when available and legible | `Action`, expressive motion and pressed shape |
| Secondary action | `QuietButton` or toolbar item | `Quiet` or labelled icon button |
| A draft | Multiline native field, keyboard dismissal and send affordance | Wrapping text field, IME insets and scroll to focus |

Use 4, 8, 12, 16, 24, 32 and 48 for spacing. Use 20 inside note cards and 24 at the page edge. Small corners are 12 and paper corners 20. Scale text with the operating system. Keep phone actions at least 44 pt or 48 dp tall. Allow more lines before reducing a font. Keep an editable field and its feedback in view when the keyboard opens.

Let system navigation and sheets handle [Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass). The custom primary style checks OS availability, Reduce Transparency, Increase Contrast, activity and enabled state. Keep reading and writing surfaces solid. Reserve motion for changes of state. On Android use [Material 3](https://developer.android.com/develop/ui/compose/designsystems/material3) controls and an [adaptive layout](https://developer.android.com/develop/ui/compose/layouts/adaptive). Keep the authors’ berry and teal colors fixed. The optional Android 12+ device palette adjusts the canvas and navigation surfaces only where each existing label retains at least 4.5:1 contrast and outlines retain 3:1. Windows and GTK retain platform calendar, focus, keyboard and window behavior.

Offer larger reading text within the account controls. SwiftUI preserves larger system choices and supplies an explicit larger serif and body on Mac. Compose keeps system text scaling with a floor of 1.25 when selected. Let the send button scroll with the composer at accessibility sizes. On iPad and Mac, place the two replies side by side only when each can have room for at least 270 points and the user has regular text size.

## Color contract

[Apple assets](../apple/Shared/Colors.xcassets) and [Android theme](../android/app/src/main/kotlin/app/twogether/android/Design.kt) are the source of truth. Use system, light and dark modes. Use divider color only as a decorative seam.

| Role | Light | Dark | Light contrast on paper / sheet | Dark contrast on paper / sheet |
| --- | --- | --- | --- | --- |
| Paper | #FFF8F3 | #191419 | — | — |
| Sheet | #FFFFFF | #271F27 | — | — |
| Ink | #281B25 | #FFF5F1 | 15.68 / 16.49 | 16.95 / 14.93 |
| Muted | #725C68 | #D0B6C3 | 5.80 / 6.09 | 9.66 / 8.51 |
| Berry | #AD2851 | #FF9BB3 | 6.24 / 6.56 | 9.17 / 8.08 |
| Teal | #246B62 | #84D6C4 | 5.95 / 6.26 | 10.73 / 9.45 |
| Danger | #A42830 | #FFA9AB | 6.83 / 7.18 | 9.97 / 8.78 |
| Seam | #E9D8D6 | #4B3944 | decorative | decorative |

Run `node tools/check-palette.mjs` at the repository root. It checks the shared roles, contrast of opaque text pairs, the Compose outline and primary container, and solid primary labels (6.56 light, 8.32 dark). It cannot certify translucent controls, real screens, system overlays or assistive technology.

## Layout at the keyboard

On iPhone use one Send button with Done above a visible software keyboard. Keep the draft and pending state in the scroll area. On Android use the 26/33 question style and a three-line minimum editor for short displays. Keep the submit action below the scroll area at compact heights, with large text, or while the keyboard is visible. When fewer than 240 dp remain, scroll the action with the editor to preserve writing space. The navigation rail and question header share one folded-note mark. Leave the week picker off both platforms’ sharing reviews so the preview always matches the reviewed week.

## Review examples

- **Sealed** — show a delivery label and the time to the next question. Keep partner content off the client until the service releases both notes. Never show a blurred answer.
- **Offline** — keep the draft editable and explain whether it has left the device. Let the writer retry. A spinner alone cannot communicate delivery.
- **Reveal** — attribute each note in text. Put reactions after the reply. No score, streak warning or confetti.
- **Memories** — use an empty first day, a search with a clear action, a way to undo a favourite, and pagination. Keep the fictional reveal out of the results.
- **Weekly letter** — give the author a readable full-text review and a separate sharing choice. Keep a partner's private words out of the generated text.
- **Accessibility pass** — check a narrow phone, landscape, wide tablet, keyboard-only desktop, 200% text, long translations, screen readers, Reduce Motion and increased contrast. Verify in both appearances. Track actual runs separately from this checklist.

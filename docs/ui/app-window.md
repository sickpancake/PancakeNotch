# The app window

The PancakeNotch window: Overview, Modules, Home, Learn, Statistics, the settings pages (General, Notch, Keyboard), Help
and About, plus the first-run welcome. Read [Foundations](foundations.md) first. The building blocks below live
in `Sources/PancakeNotch/AppWindow/AppComponents.swift` unless noted.

- [The shell](#the-shell)
- [Pages](#pages)
- [Cards and rows](#cards-and-rows)
- [Controls](#controls)
- [Module cards and practice notches](#module-cards-and-practice-notches)
- [Other page patterns](#other-page-patterns)
- [Adding a page or a module](#adding-a-page-or-a-module)

## The shell

`AppWindowView` puts a 232 pt sidebar (`AppPalette.sidebar`) and a 1 pt hairline beside the page
(`AppPalette.background`). Until the welcome is done, `OnboardingView` fills the window instead.

- **Sidebar:** the logo glyph and "PancakeNotch" (15 bold) at the top, then the Search box; Overview, Modules, Home, Learn, Statistics; a
  "SETTINGS" `SectionLabel` over General, Notch, Keyboard; Help, About and Quit at the bottom with the version
  in `tertiaryText`. Rows are 32 high, 9 pt corners, icon 13 medium in an 18 pt column, title 13.5
  (semibold when selected). Selected: `selection` fill plus a hairline border; hover: `hover` fill. The first nine
  pages have ⌘1 … ⌘9 in sidebar order (there is no ⌘10, so About has none).
- **Search (⌘K, ADR-0047):** the sidebar's Search box (30 tall, `hover` fill on hover, 8 pt corners, a hairline
  that turns `hairlineStrong` on hover, a magnifying glass, "Search" and a quiet "⌘K") and Edit › Search… (⌘K, only
  while the window is in front; ignored during the welcome and while a sheet is up) open one popup over the page:
  580 wide, a little above the middle of the window, the page dimmed to 50% black behind it (a click there
  closes it). The panel is matte black (`Color.black`, no glass) with a `hairlineStrong` edge, 16 pt corners. It
  fades and scales in from 0.96 (fade only with Reduce Motion). A 16 pt field on top, a list of at most 372 pt
  grouped under `SectionLabel`-style headings (Recent, Pages, Modules, Settings, Keyboard Shortcuts, Lessons,
  Help), rows 46 high: the icon, the title (13.5 medium) with an "Off" pill for a setting of a module that's off,
  a breadcrumb under it in `tertiaryText` 11.5 ("Modules › Now Playing › Settings", `AppSearchItem.breadcrumb`),
  and keys on the right when it has some. A footer of keycaps says what the keys do now (↑↓ Move and ↩ Open
  only with results; esc Clear while there's text, else Close). Before anything is typed it
  shows the last 5 picks (this Mac only) and the pages. ↑/↓ stop at the ends, Return opens, Esc clears and then
  closes. Everything it finds is listed in `AppSearchCatalog`. Picking one goes to its page (or the module's
  settings sheet, or the module card while it's off). The row there is marked `.searchTarget("id")`: it scrolls
  into view through `revealInSettings` and lights up once (a `selection` fill and `hairlineStrong` border that
  fades out).
- **`.appWindowStyle()`** is applied once at the root. It makes every `Toggle` a `MonochromeSwitchStyle`, every
  `Button` a `PillButtonStyle`, tints white, forces dark mode and sets the minimum size. Don't override these per
  view unless you need the prominent variant.

## Pages

Every page is an `AppPage`:

```swift
AppPage(
    title: String(localized: "General"),
    subtitle: String(localized: "How PancakeNotch starts, where you find it, how it moves and how it updates.")
) {
    SettingsCard(header: String(localized: "Startup")) { … }
    MotionCard(motion: motion)
    UpdatesCard(updates: updates)
}
```

- Title 30 bold Rounded, subtitle 14 in `secondaryText`, one sentence about the page.
- An optional `accessory:` sits right of the title for a control that affects the whole page (Statistics'
  time range).
- `PageScroll` gives every page the same column: max 760 wide, 40 side padding, 48 top, 40 bottom.
- The page's sections stack with 28 pt between them.

## Cards and rows

| Building block | What it is |
| --- | --- |
| `.glassPanel(cornerRadius: 16)` | The card surface: faint white fill, top highlight, hairline border brighter at the top |
| `SettingsCard(header:footer:) { rows }` | A glass card of rows with hairlines drawn between them for you. The header is a `SectionLabel` above the card; the footer is 12.5 `secondaryText` under it. Both start at the card inset (20) |
| `SettingsRow(title:subtitle:) { control }` | One setting: title (13.5 medium) and a grey sentence under it (12.5) on the left, the control on the right. Min 62 high |
| `SettingsRowLabel` + `.settingsRowPadding()` | The same, for rows that need a custom layout |
| `HairlineRows { rows }` | Rows with hairlines between them, without the card (used inside module cards) |
| `SectionLabel(title:)` | 11 semibold, all caps, kerning 0.8, `secondaryText`, marked as a header |

Rows only show when they apply. A row that depends on another setting appears under it when it matters
(Keep Awake's "When you plug in" only after "Stop" is chosen), or is dimmed with `.disabled` + `.opacity(0.4)`
when hiding it would confuse ("Open after hovering for" while "Open on click only" is on). When a setting needs
something else switched on, say so in the subtitle and offer a button that does it ("Turn On Agents").

## Controls

Use these instead of system controls; stock pickers, sliders and accent-coloured switches break the monochrome
look.

| Need | Use | Notes |
| --- | --- | --- |
| On/off | `Toggle(…).labelsHidden()` (styled as `MonochromeSwitchStyle` by the window) | White track with a black knob when on, grey when off. `.large` size only for Overview's big notch switch. Always give the Toggle a real title for VoiceOver, even though it's hidden |
| One of 2–4 short options | `MonochromeSegmented(title:options:selection:)` | Chosen option is a white capsule with black text; reads as a Picker |
| Any of several options | `MonochromeChips(title:options:selection:)` | Same look, several can be on; each reads as on/off |
| One of a longer list | `MonochromeDropdown(title:sections:selection:onChoose:width:)` | A pill showing the choice, a dark list that scrolls, opens at the chosen row, arrow keys and Return work |
| A number in a range | `MonochromeSlider(value:range:step:accessibilityLabel:accessibilityValue:)` | White fill on a grey rail, 18 pt knob, arrow keys step it. In a settings card use `SliderRow`, which adds the value and a Reset to the recommended one |
| A secondary action | `Button(…)` (gets `PillButtonStyle`) | Quiet glass capsule with a hairline outline, 13 semibold, min 30 high |
| The main action | `.buttonStyle(ProminentPillButtonStyle())` | Solid white capsule, black text. At most one per card |
| A link that leaves the app | `Label(…, systemImage: "arrow.up.right").labelStyle(TrailingIconLabelStyle())` | Text first, small arrow after |

Disabled controls dim themselves to 0.4. A disabled button explains itself with `.help`.

## Module cards and practice notches

Each module has one card on the Modules page, built with `ModuleCard` (`AgentsModuleCards.swift`):

1. **A practice notch** on top: `NotchStage` on black, top corners 16. It's a working copy of the notch with
   pretend data (`PracticeKind`, `PracticeSet` in `NotchArt.swift`), live only while the module is on. Hints
   under it say what to do: `inactiveHint` ("Turn on Keep Awake to try it here.") and `activeHint` ("A practice
   copy: it doesn't keep your Mac awake. Hover the notch and turn it on.").
2. A hairline, then **`ModuleAbout`**: the module's symbol in a 30 pt square (`selection` fill, corners 8), its
   name (18 bold) and its on/off switch; a summary sentence or two (13.5, `secondaryText`); four short bullet
   points in two columns (12.5 medium, 4 pt dots); and a "Try it" button with `graduationcap` that opens its
   Learn lesson.
3. While the module is on: a hairline and a **Settings** row (48 high, chevron right), `ModuleSettingsButton`
   (`ModuleSettingsSheet.swift`). It opens the module's settings in a sheet over the window: its symbol, "<Module>
   settings" (18 bold) and a prominent Done (Esc or a click on the window behind it also closes it), a hairline, then the `SettingsRow`s inside
   `HairlineRows`. The sheet is 680 wide (the page column) and scrolls past 470 pt of rows. One sheet at a time;
   the notch's Settings… item scrolls to the card and opens it. Off-screen snapshots set `settingsSheetInline`
   to draw the sheet under the row instead. A setting that shows something in the practice notch closes the
   sheet first (AI Usage's "Show example").

The whole card is clipped to 16 pt corners and wrapped in `.glassPanel()`. Writing for cards: the summary says
what it's for in everyday terms, and the bullet points are things a person would notice ("A coffee cup beside
the notch while it's on, and in the menu bar"), not features.

The Notch settings page also has a practice notch at the top (corners 18, hairline gradient border) so people
can try their settings right there.

## Other page patterns

- **Home (the editor):** a black panel as wide as the open notch with the grid of the page being edited (page
  tabs, Undo/Redo and a Layouts menu above it), and a gallery of widgets below. The tabs are the pages that hold
  widgets (the same ones the notch shows), plus the page being edited if it's blank; they're named by their place
  in the row ("Page 1", "Page 2"), never by the saved page number. A "+" after them (tooltip "New Page") opens
  the first blank page while there's room and the current page isn't blank; hovering it during a drag does the
  same. An edit that empties the current page moves on to the nearest page with widgets; a page made with "+"
  stays until you leave it. "Move to" (menu and VoiceOver) uses the same names plus "New Page". Widgets are drawn
  with practice data and wiggle gently (±0.9°) while the window is active, nothing is being dragged and Reduce
  Motion is off; when any of those stops they ease back to exactly level. Each has a − badge, a size button that
  shows on hover or focus, a right-click menu and VoiceOver actions; arrows move the focused one, Delete removes
  it. Drags are private (no pasteboard), so nothing lands in the Shelf. The dragged widget follows the pointer
  with no animation; only the landing spot and the neighbours moving aside animate. Leaving the page (and coming
  back) leaves nothing focused and no size list open.
  Under the gallery's "Widgets" label, a search field fills the row (30 tall, `AppPalette.hover` fill, 8 corners,
  hairline border that turns `hairlineStrong` while typing, a magnifying glass and a clear button). It matches
  the start of any word in a widget's name or its `searchTerms` (`HomeWidgetKind.matches(search:)`); a new set
  of results cross-fades over the old one in place (0.2 s, instant with Reduce Motion), so widgets never slide
  to their new spots. Return adds the only addable match, Esc clears
  and then lets go, and ⌘Z undoes typing rather than Home while the field has the keyboard. With no matches a
  glass card says so, names any module that's off whose widget would match, and offers Clear Search and Open
  Modules. Leaving the page clears the search.
- **Overview:** a hero card with the notch art and the big notch switch, small boxes (update ready, Learn
  progress) with a 16 bold icon tile, stat tiles with big 34 bold numbers, and a tips card.
- **Statistics:** charts with Swift Charts in white (`AppPalette.ink`, 0.8 for bars not highlighted) on
  `hairline` grid lines, axis labels 10.5 in `secondaryText`. The live memory and CPU readings tick once a
  second only while the page is visible. Empty sections say what will appear and when.
- **Learn and the welcome:** steps with a practice notch the person actually uses; progress shown as segments.
- **Help:** links to topics on the website through `HelpLinks.url(_:)`; never hard-code the address.

## Adding a page or a module

A new **page** needs a case in `AppSection` (title, SF Symbol, its place in the sidebar), its view in
`AppWindowView`, and a picture in `AppWindowController.writeSnapshots`. A new **setting** needs an entry in
`AppSearchCatalog` and `.searchTarget("id")` on its row (AppSearchTests fail when the two drift apart). A row
that shows only while another setting is on lands on that setting's row instead (`landsOn:`, no marker of its
own); one that needs a module on says Off and goes to the module's card (`needs:`). Adding a case renumbers the ⌘ shortcuts
of the pages after it.

A new **module** shows up in the window in several places. To be finished, it needs:

- its name and symbol in `AppContext.moduleInfo` (the same as its `NotchModule.title` and `symbol`);
- a `ModuleCard` on the Modules page with a practice notch (a `PracticeKind` and its pretend module), a summary,
  four points and its settings rows;
- a Learn lesson for "Try it", and a Help topic (`HelpTopic`) if people might get stuck;
- its states in the snapshots (`PANCAKENOTCH_SNAPSHOT_SETTINGS` for the card and its settings open).

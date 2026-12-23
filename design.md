# Vox design

How Vox looks and why. The code lives in `Sources/VoxApp/Design.swift`. Change both together.

The principles come from [Vercel's design guide](https://vercel.com/design.md), adapted to a small Mac app. Vox does not use Vercel's name or logo.

## Principles

1. **Say it with type first.** Size, weight and spacing show what matters. Reach for lines, fills or colour only when type is not enough.
2. **One canvas.** No cards, panels or boxes around sections. Thin lines separate rows. Space separates sections.
3. **Black and white.** Colour appears only for a state: set up, wrong, or about to run out. It always comes with words or an icon.
4. **Stay still.** Nothing moves unless it explains a change. Switching pages never shifts the layout.
5. **Be compact.** Everything useful fits in the default 860 × 600 window.
6. **Show real things.** Real commands, results and times. No decoration, gradients, glows or slogans.

## Type

| Role | Font | Size | Weight | Used for |
|---|---|---|---|---|
| Statement | Boska | 40 | 500 | The one line at the top of Home |
| Title | Boska | 28 | 500 | Page titles |
| Heading | Boska | 18 | 600 | Section names |
| Label | Geist | 14 | 500 | The main text of a row, and buttons |
| Body | Geist | 14 | 400 | Text and fields |
| Small | Switzer | 13 | 400 | Descriptions: help text and the second line of a row |
| Data | Geist Mono | 12 | 400 | Times |

- Switzer Regular is for descriptions only. The one under the statement on Home is 14.
- Boska is for headings only. Its thin strokes are hard to read at small sizes.
- Tighten letter spacing on large type only: -0.6 for the statement, -0.3 for titles. Use none for Indian scripts.
- macOS supplies the scripts these fonts lack, such as Devanagari and Tamil.
- **Licences:** Geist is open and included. Boska and Switzer may be used inside the app, but their files may not be published. `scripts/get-fonts.sh` downloads them at build time, and Git ignores them. Without them, Vox uses Geist.

## Colour

| Name | Light | Dark | Used for |
|---|---|---|---|
| `canvas` | `#FFFFFF` | `#000000` | Background |
| `ink` | `#171717` | `#EDEDED` | Main text, main buttons, switches that are on |
| `quiet` | `#4D4D4D` | `#A1A1A1` | Supporting text and icons |
| `faint` | `#737373` | `#8F8F8F` | Hints in empty fields, disabled buttons |
| `hairline` | `#EAEAEA` | `#2E2E2E` | Lines between rows, button outlines |
| `edge` | `#C9C9C9` | `#454545` | Outlines of fields and keys |
| `wash` | `#F2F2F2` | `#1A1A1A` | Selected and hovered items, keys in the statement |
| `good` | `#107D32` | `#62C073` | Something is set up, such as the Sarvam key |
| `danger` | `#CB2A2F` | `#FF6166` | Errors in the window |
| `caution` | `#FFB224` | `#FFB224` | Errors and the last seconds of recording, in the pill |

Vox follows the Mac's light or dark setting. The pill is always black.

## Layout

- **Window:** opens at 860 × 600, and stays between 720 × 480 and 960 × 720. There is no full screen. The green button grows it to the largest size. Set the limits on `MainView`'s frame, because SwiftUI clears any set on the window.
- **Sidebar:** 152 wide, with an icon and a name for each page. A thin line separates it from the page. ⌘1 to ⌘5 switch pages.
- **Pages:** every page uses `PageLayout`: 24 margins, 24 between sections, content up to 760 wide, aligned left.
- **Sections:** `PageSection` puts a Boska heading 8 above a list.
- **Controls:** `ControlRow` puts the name on the left and its control on the same line, at the right edge. Fields fill the space between. Help text goes underneath, and so do steps, such as choosing a shortcut. If the name and control do not fit on one line, as in some languages, the control drops below the name.
- **Rows:** 8 above and below, with a thin line between them. The main text is on the left; times and actions are on the right.
- Page controls belong in the page, never in the title bar. A title bar that changes height moves everything below it.
- Controls that appear on hover keep their space, so rows do not jump.

## Icons

- Apple's SF Symbols, outlined, size 13, in an 18-wide slot so text lines up.
- Use them to tell things apart quickly: pages, what a command did, search, edit and remove.
- Main actions use words: Run, Add, Save, Done.
- An icon without a visible name needs a tooltip and an accessibility label.
- Icons are coloured only beside text of the same colour, or in the pill's errors. No tiles behind them.

## Controls

| Control | Look |
|---|---|
| Main button | Filled `ink`. At most one per section |
| Other button | `hairline` outline, `wash` on hover |
| Quiet button | Text or icon only, for row actions |
| Field | 36 high, `edge` outline that turns `ink` while typing |
| Dropdown | Looks like a field and opens the normal Mac menu. For long lists, such as languages |
| Segments | For two to four choices, such as pill position |
| Switch | For on or off |
| ⋯ menu | For less common actions on one item, such as editing or deleting the key |

**Keys:** always draw a shortcut as keys, one box per key, with an `edge` outline. In the statement on Home they also have a `wash` fill, and the whole line shrinks to stay on one line.

Buttons are 28 high, or 36 beside a field. Corners are 6, or 8 around a group.

## The pill

- One black pill that grows and shrinks to fit: listening, live words, result, answer, choices, error.
- It sits at the bottom, top, left or right, and grows from that edge.
- Its shape is what people recognise, so nothing else in Vox is pill-shaped, except the button inside it and switches.
- It has a thin outline and a soft shadow, because it floats over other apps.
- It always has a close button. Esc also closes it, in every state.
- An offer, such as searching the web, shows its key on the button: "Enter ↵". Enter accepts it, and any other key dismisses it.
- With Reduce Motion on, it fades instead of growing, and the waveform stops moving on its own.

## Language

- **Answer language** sets the language Vox answers in. The default, Auto-detect, uses the language the user spoke.
- The list shows each language in its own script, so people can find theirs.
- **App language** sets the text of the window, pill and menu. It follows the Mac's language by default and changes at once.
- Every string on screen goes through `L("…")`, with its translations in `Resources/Languages`. A test fails if a language is missing one.
- Leave room for longer text. Check at least Tamil and Malayalam, which run longest.

## Words

- Short, plain and direct. Only the first word of a label has a capital.
- Buttons name the action: "Clear history", not "OK".
- Deleting something that is hard to get back asks first, and says what will happen.
- Errors say what happened and what to do next.
- No slogans, exclamation marks or em dashes.

## App icon and Dock

A white waveform on a black tile, drawn by `scripts/make-icon.swift`. People can hide the Dock icon in Settings. Vox then stays in the menu bar.

## Checking changes

```sh
swift build && .build/debug/VoxApp -renderPill <folder>
```

This draws every page and pill state with made-up data. It also prints the title bar height and column positions, which must be the same on every page. Check light, dark and empty pages. Add `-appLanguage tamil` to draw another language.

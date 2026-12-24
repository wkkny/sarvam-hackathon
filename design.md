# Vox design

How Vox looks and why. Type, layout and controls live in `Sources/VoxApp/Design.swift`, the pill's colours in `Look.swift`, and themes in `Sources/VoxCore/Theme.swift`. Change them and this file together.

The principles come from [Vercel's design guide](https://vercel.com/design.md), adapted to a small Mac app. Vox does not use Vercel's name or logo.

## Principles

1. **Say it with type first.** Size, weight and spacing show what matters. Reach for lines, fills or colour only when type is not enough.
2. **One canvas.** No cards, panels or boxes around sections. Thin lines separate rows. Space separates sections.
3. **Colour has a job.** The window uses one theme with one accent. The pill has a colour for each kind of action. Colour always comes with words or an icon.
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

### The window: themes

People choose a theme in Settings: **Tokyo Night** (the default), Catppuccin, Nord, GitHub, Gruvbox or Mono. Each has a light and a dark version. **Appearance** follows the Mac, or is always light or dark.

A theme changes colours only, never fonts or layout. Each one sets the same names:

| Name | Tokyo Night dark | Used for |
|---|---|---|
| `canvas` | `#24283B` | Background |
| `sidebar` | `#1F2335` | Behind the sidebar |
| `ink` | `#C0CAF5` | Main text |
| `quiet` | `#A9B1D6` | Supporting text and icons |
| `faint` | `#8B93BA` | Hints in empty fields, disabled buttons |
| `hairline` | `#343A55` | Lines between rows, button outlines |
| `edge` | `#545C7E` | Outlines of fields and keys, switches that are off |
| `wash` | `#2F354D` | Selected and hovered items, keys in the statement |
| `accent` | `#7AA2F7` | Main buttons, switches that are on, the field in use, the current page's icon, icons in history |
| `onAccent` | `#1F2335` | Text on `accent` |
| `good` | `#9ECE6A` | Something is set up, such as the Sarvam key |
| `danger` | `#F7768E` | Errors |

- Start from the theme's published palette. Adjust a colour only when text would be hard to read.
- Text needs a contrast of 4.5, and icons and filled shapes need 3. A test checks every theme.
- Use the names, never a fixed colour, so every theme works.

### The pill: colour by action

The pill is black with white text in every theme. An icon shows what Vox did, so a wrong guess is easy to spot. It is the real icon of the app or site when Vox has one, and otherwise a symbol on a dot in the action's colour.

| Colour | Hex | Action |
|---|---|---|
| Rose | `#FF7A9A` | Searched a site |
| Blue | `#6EA8FF` | Opened an app |
| Teal | `#3FC9C0` | Searched the web, or offers to |
| Marigold | `#FFC247` | Answered |
| Violet | `#B79BFF` | Saved for later, or remembered a word |
| Orange | `#FF9457` | A message from an agent |
| Red | `#FF6166` | Error |

Planned: green `#7FD66B` for focus. The last seconds of recording are amber, `#FFB224`.

## Layout

- **Window:** opens at 860 × 600, and stays between 720 × 480 and 960 × 720. There is no full screen. The green button grows it to the largest size. Set the limits on `MainView`'s frame, because SwiftUI clears any set on the window.
- **Sidebar:** 152 wide, with an icon and a name for each page. A thin line separates it from the page. ⌘1 to ⌘5 switch pages.
- **Pages:** every page uses `PageLayout`: 24 margins, 24 between sections, content up to 760 wide, aligned left.
- **Sections:** `PageSection` puts a Boska heading 8 above a list.
- **Controls:** `ControlRow` puts the name on the left and its control on the same line, at the right edge. Fields fill the space between. Steps, such as choosing a shortcut, go underneath. If the name and control do not fit on one line, as in some languages, the control drops below the name.
- **Help text:** one short sentence under the name, beside the control and never under it. If it needs two, cut it.
- **Rows:** 8 above and below, with a thin line between them. The main text is on the left; times and actions are on the right.
- Page controls belong in the page, never in the title bar. A title bar that changes height moves everything below it.
- Controls that appear on hover keep their space, so rows do not jump.

## Icons

- Apple's SF Symbols, outlined, size 13, in an 18-wide slot so text lines up.
- Use them to tell things apart quickly: pages, what a command did, search, edit and remove.
- Main actions use words: Run, Add, Save, Done.
- An icon without a visible name needs a tooltip and an accessibility label.
- In the window, icons use `quiet`, or `accent` where the colour table says so. No tiles behind them.
- In the pill, symbols are black, size 12, on a 26-wide coloured dot. In a chip they are size 10 on a 20-wide dot.
- An app shows its own icon, read from the Mac. A website shows its own icon on white, fetched from the site and kept on the Mac. Both are 26 wide, or 22 in a chip, with rounded corners. Until a site's icon loads, or if it has none, use the dot.
- Music and video show what was done: play, pause, next or previous.
- An agent's pill shows the icon of its installed app, such as Claude or ChatGPT. Never bundle those icons. Without one, use the orange dot.

## Controls

| Control | Look |
|---|---|
| Main button | Filled `accent`. At most one per section |
| Other button | `hairline` outline, `wash` on hover |
| Quiet button | Text or icon only, for row actions |
| Field | 36 high, `edge` outline that turns `accent` while typing |
| Dropdown | Looks like a field and opens the normal Mac menu. For long lists, such as languages and microphones. A long name is cut in the middle |
| Segments | For two to four choices, such as pill position |
| Switch | For on or off |
| ⋯ menu | For less common actions on one item, such as editing or deleting the key |

**Keys:** always draw a shortcut as keys, one box per key, with an `edge` outline. In the statement on Home they also have a `wash` fill, and the whole line shrinks to stay on one line.

**Choosing a shortcut:** the keys appear as they are held. Then the user holds them once more, to prove they work. A refusal names the keys and the reason: "Another app already uses ⌥ Space. Try another." Never blame a key the user did not choose.

**Microphone:** Auto is first and is the default. A picked microphone that is unplugged stays in the list as "AirPods (not connected)", so the choice is not lost.

Buttons are 28 high, or 36 beside a field. Corners are 6, or 8 around a group.

## The pill

- One black pill that grows and shrinks to fit: listening, live words, result, chips, answer, choices, agent message, error.
- It sits at the bottom, top, left or right, and grows from that edge.
- Its shape is what people recognise, so nothing else in Vox is pill-shaped, except the button and chips inside it, and switches.
- An answer shows the question above it. While it is read aloud, its icon becomes a speaker.
- It has a thin outline and a soft shadow, because it floats over other apps.
- It always has a close button. Esc also closes it, except while an agent's question waits.
- An offer, such as searching the web, shows its key on the button: "Enter ↵". Enter accepts it, and any other key dismisses it.
- A result's icon springs in once, in about a third of a second. The direction fits the action: next and play come from the left, previous from the right, pause closes in from the sides, saved items drop from above, and an error comes from the right. It never loops.
- With Reduce Motion on, the pill and its icons fade instead of growing or moving, and the waveform stops moving on its own.

### Chips: several things at once

One command can do up to five things. The pill then shows a chip for each, in the order they were said, so a wrong or missing part is easy to spot.

- A chip is 30 high, `#242424`, with an icon and a few words: the app's name, what was searched ("Arijit Singh · YouTube"), or what was saved. No verbs. The icon says what was done.
- A part that failed is a dark red chip, `#3A1517` with `#FFB3B5` text, that says why: "No app called Instagram".
- Chips wrap onto new rows at 300 wide. Longer text ends in "…". The time and close button stay on the first row.
- An answer goes below the chips as plain text. A marigold speaker shows by the time while it is read aloud.
- One action alone keeps the normal result with its icon. No chip.
- VoiceOver reads the full sentence, such as "Opened Notes".

### Messages from agents

- The agent's icon and name come first, in grey, then its message in white. A question says "Claude asks" and shows the keys to hold to reply.
- "Read more" grows the pill to 420 wide and shows the details, which scroll. "Open in Vox" shows them on a full page.
- A message leaves by itself. A question stays until it is answered, dismissed or times out, and Esc does not close it, because other apps need that key.
- An agent's message never covers what the user is doing. It waits its turn.

## Language

- **Answer language** sets the language Vox answers in. The default, Auto-detect, uses the language the user spoke. A question in English always gets an English answer.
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

This draws every page and pill state with made-up data. It also prints the title bar height and column positions, which must be the same on every page. It draws Home and Settings in every theme too. Check light, dark and empty pages. Add `-appLanguage tamil` to draw another language.

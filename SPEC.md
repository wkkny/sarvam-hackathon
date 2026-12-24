# Vox spec

> `Vox` is a placeholder name. Status: draft 2, 23 Dec 2026, revised after two independent reviews.
>
> **[SPEC-agents.md](SPEC-agents.md) covers handing work to Claude Code, Codex and OpenCode, which is now the main feature.** It drops focus sessions and replaces the plan below.

Vox is a Mac app that lives in the Dock and the menu bar. Hold a shortcut, say what you want in any supported Indian language, and it happens. Coding agents can use it too, through a CLI, to speak to you and hear your reply.

**Say it, get it, get back to work.**

- **Event:** [Sarvam Year-End Hackathon](https://www.sarvam.ai/year-end-hackathon), 25–30 Dec 2026
- **Proposed track:** Stop Procrastinating
- **Why it fits:** opening a browser to look something up, or checking on an agent, is where people lose focus. Vox removes both trips.

## 1. Principles

1. **Speed comes first.** If a feature slows down the basic command, it changes or goes.
2. **Never act on a guess.** Run a command only from the final transcript. If several files match, ask.
3. **Only safe actions.** Vox finds, opens, answers and speaks. It cannot delete, send, or run commands or scripts. The app enforces this for every caller, voice or CLI.
4. **The user controls the microphone.** It records only while the shortcut is held.

## 2. Scope

### Must have

| # | Feature |
|---|---|
| 1 | Hold a shortcut to talk, release to run |
| 2 | Live text while speaking |
| 3 | Automatic language detection |
| 4 | Floating overlay that takes the keyboard only when the user must choose |
| 5 | Web search in the default browser |
| 6 | Direct search on known sites |
| 7 | Open or switch to apps |
| 8 | Find and open files, with a list if several match |
| 9 | One fast LLM call routes every command, in any supported language |
| 10 | Response time shown in the overlay |
| 11 | Quick answers, shown and spoken |
| 12 | Questions needing live information open in the browser |
| 13 | Focus sessions with a goal |
| 14 | Check before opening a distracting site during a session |
| 15 | "Remind me later" list, shown when the session ends |
| 16 | CLI `ask` |
| 17 | CLI `say` |
| 18 | CLI `run`, `find`, `focus`, `status` |
| 19 | `SKILL.md` for agents |
| 20 | First-run setup |
| 21 | Settings for shortcut, language and voice |
| 22 | Pause, resume and skip whatever is playing |

**Cut order if behind:** 15, 21, 14. **Protect:** 1–9 and 16.

### If time allows

Questions about selected text, follow-ups ("no, the older one"), switching browser tabs, command history, MCP server.

### Not building

Deleting files, sending messages, shell commands, wake word, searching inside documents by meaning, Windows or mobile versions, accounts, cloud sync.

## 3. Behaviour

### 3.1 Voice command

1. **Key down:** at the same time, show the overlay, start the microphone and open the speech connection. Show "Listening" only when the first audio arrives. Buffer audio until the connection is ready.
2. **While held:** stream audio and show partial text.
3. **Key up:** stop recording and request the final transcript.
4. **Route** the final transcript to one action, or several if the user asked for several things.
5. **Run** it, show the result and response time, then hide the overlay after a short delay.

Rules:

- Default shortcuts: hold `fn` for a command, right Option to dictate (3.7). Someone who used an earlier version without choosing a shortcut keeps `Control + Option + Space`. Combinations can include `fn`, such as `fn Space`; `KeyboardShortcuts` drops `fn`, so Vox registers those itself. While the user is choosing, a key that is down but never arrives has been taken by another app, and Vox says so.
- **Changing it:** the user holds the keys they want and lets go. Vox shows the keys live, refuses ones used for typing or by macOS, then asks the user to hold them once to prove they work.
- **Modifier-only shortcuts** such as right Option or fn are allowed. Vox reads key state 40 times a second, only when such a shortcut is set, because macOS cannot register modifiers alone and event monitors need the Accessibility permission. The hold must last 120 ms, and pressing any other key cancels it.
- Releasing any key in the shortcut ends the recording. While recording, also poll `NSEvent.modifierFlags`, in case the key-up event is missed when a modifier is released first. The overlay has a Stop button as a backup.
- `Esc` cancels at any point before the action runs. Register it as a temporary hotkey only while the pill is showing.
- A hold under 250 ms is ignored, with the hint "Hold to talk".
- Recording stops automatically at 30 seconds, with a countdown from 25. This is our limit, chosen so the fallback endpoint always works.
- A new key press cancels any answer being spoken.

**One recording runs once:**

- Each recording has an ID and a destination (command or agent reply), both fixed at key down.
- Accept the first successful final transcript for that ID and ignore any later one, such as a slow realtime result after the fallback.
- If no final arrives within 3 seconds of key up, use the fallback. Tune this after the speed test.
- Cancelled or replaced recordings never run, and a cancelled reply never becomes a command.

### 3.2 Overlay

| Mode | Used for | Keyboard |
|---|---|---|
| Passive | Listening, results, answers, agent questions | Stays with the user's current app |
| Choosing | File list, app list, "Search the web" offer, distraction check | Overlay takes it until the user chooses or cancels |

Both use a non-activating panel, so the current app stays in front. Passive prompts have clickable buttons.

**Look:** one black pill that grows and shrinks to fit its content: listening, live text, result, file choices, agent question.

- **Position:** bottom center (default), top center, left or right. Set it in the menu or by dragging the pill, which settles in the nearest position. It grows from the edge it sits on.
- **When unused:** hidden. The Dock and menu bar icons show that Vox is running.
- **Dock:** clicking the icon opens the Vox window. Closing the window leaves the shortcut working. The Dock icon can be hidden in Settings; Vox then runs from the menu bar only.

**Dismissing it:**

- The pill always has a close button (×). While recording or working it cancels the command. On an agent question it counts as Dismiss.
- `Esc` does the same whenever the pill is showing, from any app. It is registered only while the pill is up, so it works as usual the rest of the time.
- **Offers**, such as "Search the web": `Enter` accepts. Any other key, or clicking elsewhere, turns it down and gives the keyboard back. It also goes away after 8 seconds.
- Results hide by themselves after about 2 seconds. Answers stay long enough to read, and longer while the pointer is over them.
- Pressing the shortcut replaces a result or answer.

### The app window

| Page | Contains |
|---|---|
| Home | The shortcut, live words while speaking, setup steps, a box to type a command, recent commands |
| History | Past commands with result and time, search, run again, clear |
| Later | Items saved with "Baad mein yaad dilana" |
| Words | The user's words, short forms and suggestions |
| Settings | API key, shortcut, app language, answer language, microphone, spoken answers, pill position, Dock icon, history on or off |

The look, and the reasons for it, are in [design.md](design.md).

### 3.3 Actions

| Action | Example | Result |
|---|---|---|
| `web_search` | "best biryani in Hyderabad" | Search in the default browser |
| `site_search` | "YouTube pe Arijit ke gaane" | That site's results page |
| `site_search` with `spotify` | "Spotify pe Kesariya chala do" | Plays the top result in the Spotify app |
| `open_app` | "Slack kholo" | Launch or switch to the app |
| Open a website | "open my Gmail", "linkedin.com kholo" | The site itself. An installed app comes first, unless the user says the address or "website" |
| `find_file` | "kal wala resume PDF kholo" | Open it, or list the matches |
| `answer` | "recursion kya hota hai?" | Short answer, shown and spoken |
| `look_at_screen` | "yeh error kya hai", "is page ko summarise karo" | Answers from the window in front. Needs Screen Recording permission |
| `focus_start` / `focus_stop` | "focus for 25 minutes on my assignment" | Start or end a session |
| `remind_later` | "baad mein yaad dilana, book tickets" | Save to the session list |

- **Known sites at launch:** Google, YouTube, Amazon, Maps, GitHub, Wikipedia.
- **Unclear commands** become a web search.
- **Apps:** at launch, index `/Applications`, `/System/Applications` and `~/Applications`, plus short names such as "VS Code" and "Chrome".
- **Files:** search name, type and modified date in Desktop, Documents and Downloads. Read the folders directly: about 5 ms for 500 files, against 150 ms or more through Spotlight, and new files are found at once. Skip hidden files, `node_modules` and package contents. User-added folders are planned. Match words in any order, ignoring accents, case, separators and filler words. Try transliteration and similar sounds. Rank by name match, then newest first. List audio only when the user asks for it or nothing else matches.
- **Matches:** search for up to 1.5 seconds, folder level by folder level. Open a single match only if the search finished. Otherwise list up to five, chosen with number keys, or arrows and Return.
- **Safe opening:** resolve symlinks and Finder aliases, then open only an allowlist of document, image, audio and video types. Show everything else in Finder, including executables, apps, scripts, installers, disk images, archives, HTML and SVG. Say whether Vox opened the file or showed it in Finder.
- **Dates:** "kal" can mean yesterday or tomorrow. For files it always means yesterday. Today and yesterday follow local calendar days.

### 3.4 Answers

- One to three sentences, in the language the user spoke, or always in the one chosen in Settings: English, Hinglish, Hindi, Bengali, Gujarati, Kannada, Malayalam, Marathi, Odia, Punjabi, Tamil or Telugu.
- **Theme** sets the window's colours: Mono, Tokyo Night, Catppuccin, Nord, GitHub or Gruvbox, each in light and dark. **Appearance** follows the Mac, or is always light or dark. The pill is black in every theme, with a colour for each kind of action.
- This setting changes answers only. **App language** is separate: it sets the text of the window, pill and menu, in the same 12 languages, and follows the Mac's language by default. It changes at once, without a restart.
- Translations are in `Resources/Languages`, one file per language, with the English text as the key. Hindi and Hinglish were written by hand. The other nine came from `sarvam-105b` and `sarvam-105b-conversations`, then had errors corrected. None has been checked by a native speaker. A test fails if any language is missing a string.
- Text appears first. Speech starts as soon as the first sound arrives, about 150 ms later. Answers are spoken only when the user asked out loud, and never for `vox run`. **Speak answers** in Settings turns it off.
- Pressing the shortcut, Esc or the close button stops the voice at once. The pill stays while Vox is speaking, and its dot shows a speaker.
- If speech fails, the text is already on screen, so show no error.
- Write Indian-language words in their native script, which Bulbul pronounces best.
- Anything that depends on current information (scores, prices, news, weather) becomes a web search. The model has no built-in web access. The routing prompt says so explicitly, and the test phrases check it.

### 3.5 Focus session

- Has a length and an optional goal. The menu bar shows the time left.
- Before a web or site search, Vox checks whether it fits the goal. If it looks like a distraction, the overlay asks "Is this for *assignment*?" with **Save for later** (`Return`) and **Open** (`O`).
- Skip the check when the session has no goal.
- If the check fails or takes over 800 ms, open the site and ignore any late result. The check must never trap the user.
- When the session ends, show the saved list. Clicking an item runs it.

### 3.6 Setup and errors

First run asks for a Sarvam API key, validates it, asks for microphone access, and offers to install the CLI. Validate with a tiny `sarvam-prism` request, because `GET /v2/models` works without a key. Request other permissions only when a feature first needs them.

| Problem | What the user sees |
|---|---|
| No speech heard | "Didn't catch that" |
| Folder access refused | “Allow folder access” if no matches are visible. Never auto-open partial results. |
| No file found | "No matching file", with the search terms |
| Offline | "You're offline" |
| Bad key (REST `403`, or realtime `error.code` of `invalid_subscription_key`) | Prompt to re-enter the key |
| No credits (`402`) | "Your Sarvam credits have run out", with a billing link |
| `429`, `500`, `502`, `503` | One quick retry, then a short error |
| Realtime connection fails | Nothing. Send the full recording to the REST endpoint |

Read realtime errors from `error.code`. Close code `1003` alone can mean a bad key, no credits or a rate limit. Do not retry a `429` with `seat_budget_exhausted_error`.

### 3.7 Dictation

Turns speech into text where the user is typing. Nothing is routed and nothing runs, so "open Slack" is typed as words.

1. **Hold** the dictation shortcut, which is separate from the talk shortcut. The pill shows "Dictating" and live text, in its own colour.
2. **Let go.** Vox waits for the final transcript, then corrects the user's own words as it does for commands.
3. **Deliver** it:

| When the text is ready | Result | Pill shows |
|---|---|---|
| A text input has focus | Pasted at the cursor, replacing any selection | "Pasted" |
| Nothing to type into has focus | Copied to the clipboard | "Copied" |
| Accessibility is not allowed | Copied. macOS asks for the permission the first time | "Copied" and how to allow pasting |
| A password field has focus | Copied, never pasted | "Copied" |
| Vox cannot tell whether an input has focus, as in Chromium and Electron apps | Pasted, and the text is left on the clipboard too | "Pasted" |

- **Shortcut:** default right Option, changed in Settings with the same recorder as the talk shortcut, and can be turned off. It must differ from the talk shortcut, and neither may extend the other. `Control + Option + Space` beside right Option is allowed, because the left keys are free for it. The talk shortcut stays as the user set it, such as `fn`. If it clashes with right Option, dictation starts off.
- All the rules in 3.1 for holding, `Esc`, a short hold and one recording at a time also apply here.
- **Left and right:** macOS reports a held right Option as left Option when asked by key code. Vox reads the side from the event flags instead (`ModifierKey.held`).
- **Text:** what was said, in the language and script Sarvam returns. No translation or rewriting. Line breaks and punctuation are kept as they arrive.
- **Clean-up** (`SpokenText`): before pasting, Vox takes out sounds such as "umm", "uh", "ahh" and "hmm", and words or phrases said twice by accident ("I want to, I want to go"). It runs on the Mac without AI, so it adds no wait. Repeats that mean something stay: "dheere dheere", "kya kya", "very very", numbers and names. In Indian languages only a short list of words counts as an accident, because so many are doubled on purpose. History keeps the cleaned text.
- **Changes of mind** (`ChangedMind`): "Let's meet Monday, no, Tuesday" is pasted as "Let's meet Tuesday". Only if the text has a word people correct themselves with, such as "no", "sorry", "I mean" or "nahi", Vox asks `sarvam-105b-conversations` what was meant. Its words are never pasted: the result must come from the user's own words, by taking out the mistake and the correcting words, or by moving the correction to where the mistake was. Otherwise, or after 1.5 s, the text is pasted as it was said. On 24 Dec, `voxprobe settle` got 73 and 74 of 77 typed sentences right in two runs, in about 0.1 s each. Two of the misses left the text as it was said. Sarvam limits requests per minute, and past the limit the text is also pasted as said.
- **Pasting:** put the text on the clipboard, send Command V, then restore what was there before. Restore every type that was on the clipboard, not only text, and only if nothing else has changed it since. Mark the temporary text as transient, so clipboard managers skip it.
- **Mute while dictating** (Settings, off by default): the Mac's output is muted from key down until the key is released, cancelled or times out. If the output has no mute, its volume goes to 0 and back. Sound the user had already muted stays muted. What was silenced is saved, so it comes back at the next launch if Vox quits unexpectedly. Some outputs, such as many HDMI screens, allow neither, and keep playing. Commands do not mute.
- **Focus** is read when the text is ready, not at key down. The pill must never take the keyboard.
- **History** records dictations as their own kind, with an action to copy the text again. It follows the existing "keep history" setting.
- **Starting something new too soon:** a dictation that has been spoken is still typed first, and what follows waits for it.
- **Secure input** can also be on outside password fields, such as Terminal's Secure Keyboard Entry. Dictation only copies there.
- **Failure:** if transcription fails, the clipboard is not touched. If pasting fails, the text is copied.
- **An agent's question** is still answered with the talk shortcut only. Dictation never sends a reply to an agent.
- **Length:** same 30 second limit as commands for now.
- **Target:** text appears within 300 ms of the final transcript. No routing request is sent.

### 3.8 Media controls

"Pause", "resume", "next" and "previous" act on a player the user names, or on the one macOS says is current.

| Command | Acts on |
|---|---|
| "pause", "gaana chala do" | The player macOS says is current |
| "Spotify pause karo", "resume Spotify" | Spotify only |
| "play my YouTube video", "YouTube pause karo" | The browser with the YouTube video, never Spotify |
| "play Arijit Singh on YouTube" | Not a media command. It names something to find, so it is a search |

- Found on 24 Dec: after a Spotify song, "Play my YouTube video" resumed Spotify, because the command went to whatever played last.
- **macOS cannot target an app.** `MRMediaRemoteSendCommandToApp` ignores the app it is given, controls the current player and still reports success. So Vox first reads which app is current. If that is the named player, the normal command is sent. If not, Vox presses the player's own button, which needs the Accessibility permission.
- **Spotify**, when not current, is controlled through its Playback menu.
- **YouTube** can be open in any browser. Vox checks each open one, the default first, and presses the page's own button. If the video is in another tab, Vox switches to it, and goes back after a pause. Chromium browsers take about 2 s the first time.
- **Known limit:** if a browser is current, "YouTube pause karo" controls whatever it is playing, even another site.
- If the named player has nothing to resume, say so ("No YouTube video to resume"). Never control another player instead.
- **"Pause" with no name** may pause whatever is playing. It must never start anything.
- Naming a player must not slow down or change commands that name none.

### 3.9 How dictation and media connect

The agreed interfaces between the parts, so each can be built and tested on its own.

```swift
// VoxCore/Action.swift
public enum MediaPlayer: String, Sendable, CaseIterable { case spotify, youtube }
case media(MediaCommand, on: MediaPlayer?)      // nil: whatever macOS says is current

// VoxApp/MediaControl.swift
enum MediaOutcome: Equatable, Sendable { case done, nothingToControl, failed }
static func run(_ command: MediaCommand, on player: MediaPlayer?) async -> MediaOutcome

// VoxApp/TextInserter.swift: the only code that touches the clipboard or sends keys for dictation
enum TextInserter {
    enum Outcome: Equatable, Sendable { case pasted, copied, copiedNeedsPermission }
    static func insert(_ text: String) async -> Outcome
}

// VoxApp/Shortcuts.swift: one trigger per purpose, both alive at once
enum HoldPurpose { case command, dictation }
```

| Part | Owns | Uses |
|---|---|---|
| Media | `Action`, `MediaPlayer`, `Router`, `MediaControl`, the `.media` cases in `CommandController` | |
| Inserting text | `TextInserter` | |
| Dictation | Shortcuts, Settings, pill, History, the dictation path in `CommandController` | `TextInserter.insert`, the existing `Transcriber`, `Recorder` and `WordBook` |

- `CommandController` still runs one recording at a time. The purpose is fixed at key down. A second shortcut pressed during a recording is ignored.
- Dictation never creates a `Router` or a `GuessingRouter`.
- `Accessibility` permission is shared with Spotify playback. macOS is asked once per launch at most, whichever needs it first.

## 4. Architecture

```
Shortcut + mic ─→ Speech ─┐
                          ├─→ Router ─→ Actions ─→ Overlay / Voice
CLI ─→ local socket ──────┘
```

One Swift package with three targets:

| Target | Contains |
|---|---|
| `VoxCore` | Router, actions, Sarvam client, focus logic, CLI protocol. No UI, so it can be tested directly |
| `VoxApp` | Menu bar, overlay, shortcut, audio, settings, socket server |
| `vox` | CLI, a thin client for the running app |

### Stack

| Need | Choice |
|---|---|
| Language and UI | Swift 6, SwiftUI `MenuBarExtra` |
| Overlay | Non-activating AppKit `NSPanel` |
| Shortcut | [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) |
| Audio input | `AVCaptureSession`, giving 16 kHz mono 16-bit PCM. Prepared in advance, started off the main thread at key down. Not `AVAudioEngine`: with Bluetooth earbuds it stopped itself 0.1 s into every recording, and it took about 250 ms to give its first audio, against 70 ms (built-in microphone, 23 Dec) |
| Audio output | An audio queue (`AudioQueueNewOutput`), fed PCM as it arrives. Not `AVAudioEngine`: Bluetooth earbuds leave call mode about 2 s after a recording, which stopped the engine and dropped the rest of the answer. With earbuds, an 8 s clip stopped after 2.2 s; now all of it plays (23 Dec) |
| Network | `URLSession`, `URLSessionWebSocketTask` |
| Files | `FileManager`, reading folders directly |
| Opening things | `NSWorkspace`, behind the safe-opening rules |
| API key | Keychain |
| Settings and saved list | `UserDefaults` and a JSON file |

Minimum macOS: 14. The app is not sandboxed. No backend.

Rebuild the audio setup when the input device changes, for example when AirPods connect. Never keep the microphone running between commands.

The user can pick a microphone in Settings. The default, Auto, uses the one chosen in macOS, with one exception: if that is on Bluetooth earbuds, record with the Mac's own microphone instead. Earbuds switch to call mode while their microphone is on, and switch back about 2 s later, in the middle of the answer. Their sound changes noticeably each time. Someone far from the Mac can pick the earbuds. If the picked microphone is not connected, use Auto. With the lid closed, Auto uses the earbuds, because the Mac's microphone is off.

### Packaging and signing

There is no paid Apple Developer account, so the app cannot be notarized.

- **Development:** sign with a free Apple Development certificate, created in Xcode with an Apple ID. A stable identity should stop macOS asking for permissions and Keychain access again after each build.
- **Bundle:** a script builds `Vox.app` with a fixed bundle ID, `NSMicrophoneUsageDescription`, an app icon and the `vox` CLI inside.
- **Release:** a zip on GitHub Releases. macOS will block the first launch. The README explains how to allow it under **System Settings → Privacy & Security → Open Anyway**.
- **Alternative:** one-command build from source, which avoids the download block.
- **Judges:** the demo video must work on its own, since some will not install the app.

## 5. Sarvam APIs

Base URL `https://api.sarvam.ai`, header `api-subscription-key`.

| Job | Endpoint | Model |
|---|---|---|
| Speech | `wss://api.sarvam.ai/speech-to-text-realtime/ws` | `saaras:v4` |
| Speech fallback | `POST /speech-to-text` | `saaras:v4` |
| Routing and answers | `POST /v2/chat/completions` | `sarvam-105b-conversations` |
| Distraction check | `POST /v2/systemone` | `sarvam-prism` |
| Spoken output | `POST /text-to-speech/stream` | `bulbul:v4-flash` |

### Speech

- Connect with `model=saaras:v4`, `language_code=auto`, `stream_type=fast`, `endpointing=manual`, `encoding=linear16`, `sample_rate=16000`.
- Send `speech_start`, then audio in chunks of 40 ms (1,280 bytes), then `speech_end`. This showed live text about 60 ms sooner than 100 ms chunks. Sarvam still needs about a second of speech before the first partial. Send buffered audio in the same small chunks: `fast` rejects any over 16,000 bytes.
- Use `transcript.partial` for live text and `transcript.final` for the command.
- Route as soon as the final arrives. In the background, send `end`, read until `session.end`, then close the socket ourselves.
- `keyterms`: the limit is 50 terms of 64 characters. Use about 30: known sites and the most-used apps.
- `mode=translit`, for both realtime and the REST fallback, so commands arrive in Latin script.
- Do not use the detected language to pick the answer or voice language. In testing, Hinglish and Hindi commands came back as `en-IN`. Have the LLM state the answer's language.

**The final transcript is a separate pass.** Sarvam runs it on the utterance after `speech_end`, so streaming does not remove all the waiting after key up. To hide some of it, Vox may *prepare* from a partial (look up the app, start a file search) but must only *act* on the final.

Partials are always plain transcription, whatever the `mode`. Preparing from them must allow for a change of script in the final.

**Silence must never become a command or a reply.** In testing, a silent clip came back as "Yes.", which could approve an agent's question. Before using any transcript, Vox checks on the Mac that the recording rises and falls like speech. If not, it shows "Didn't catch that".

### Differences between endpoints

Build each request separately. Never reuse realtime settings.

| | Realtime speech | REST speech | Bulbul |
|---|---|---|---|
| Detect language | `auto` | `unknown` | Not available |
| Odia | `or-IN` | `od-IN` | `od-IN` |
| Audio | Raw PCM chunks | WAV file, 30 seconds at most | n/a |

Keep the full recording until a transcript succeeds, so the fallback has all of it. If the user fixes a language in settings, realtime does not return one, so use the setting.

### Routing

Every command goes to `sarvam-105b-conversations`. There are no phrase rules on the Mac: in testing, the LLM added only about 130 ms.

- Every action, including `answer`, is a tool, with `tool_choice: "auto"`, `parallel_tool_calls: true` and `temperature: 0`.
- `answer` takes `language` (such as `hi-IN`, used to pick the voice) and `text`. If the language is missing or unsupported, show the text without speaking it.
- **Fixed answer language:** rename the tool to match, such as `answer_in_telugu`, with only a `text` field, and add one line to the prompt. Describing the language in the field alone was ignored, and a field named `text_in_telugu` was sometimes dropped from the reply. With the renamed tool, 48 of 48 answers were in the right language (4 questions in each of 12 languages, 23 Dec). Only the script was checked, not the quality of the writing.
- **English questions get English answers**, whatever language is chosen. Vox decides on the Mac: a command in English letters with no common Hindi word, such as "kya" or "hai", is English. It then offers the model only that language's tool. Offering both tools and letting the model choose failed: with Tamil chosen, it answered "API kya hai" in English. With the check on the Mac, 18 questions were tried with each of Hinglish, Hindi and Tamil chosen, and every answer given was in the right language (23 Dec). Five were not answered, because of the known problem below. Other languages typed in English letters, such as Tamil, are taken for English.
- **Several things at once**, such as "open WhatsApp and Discord" or "Slack kholo aur YouTube pe Arijit chala do":
  - Up to five, run in the order spoken. The pill shows a chip for each one, with the app's icon or a coloured dot, and failures in red. Any answer goes below the chips and is spoken.
  - Parts that make no sense, or go over five, are left out and the user is told. If a name matches several apps, run the rest first, then ask.
  - Allowing this did not slow down single commands (23 Dec): most still took 115 to 150 ms. All 15 single commands tested stayed single, including "bread and butter recipe" and "Arijit aur Shreya ke gaane". All 11 with several parts were split.
  - **An app and a question**, such as "Slack kholo aur batao recursion kya hai", needs two things in the request. The prompt must name the answer tool exactly, such as `answer_in_tamil`, and one worked example must show a command with both calls. Without them the question was often dropped. On 12 new commands in each of Hinglish, Hindi and Tamil, 35 of 36 were answered, up from 26, and single commands took no longer (24 Dec).
  - The example answer must be in the chosen language, so there is one for each in `AnswerLanguage`.
  - **Known problem:** a sum after opening an app is still sometimes dropped without saying so, such as "Terminal khol aur bata 15 times 12 kitna hota hai".
- **Media:** `control_media` pauses, resumes or skips whatever is playing in any app or browser tab. "Kesariya chala do" names a song, so it searches YouTube instead. The request needs an example of each, or the model mixes up resuming, skipping and finding a song. With them, 39 commands were right in each of four answer languages (24 Dec).
  - It uses the private `MRMediaRemoteSendCommand`, because the public ways need the Accessibility permission. A macOS update could remove it, and the App Store does not allow it. macOS does not say whether anything was playing, so Vox shows "Paused" either way.
- **Spotify:** "Spotify pe Kesariya chala do" plays the top search result in the Spotify app. Songs that do not mention Spotify still go to YouTube.
  - Vox opens `spotify:search:…`, waits for the results, presses play on the first one through the Accessibility API, then goes back to the app the user was in. In the installed app the whole command took 1.1 to 1.5 s with Spotify open, 2.4 s when it had to start, and 3.4 s for the first song after Spotify was opened by hand. All four songs tried played correctly (24 Dec). Nonsense still plays whatever Spotify lists first.
  - Spotify hides its page from other apps until one sets `AXEnhancedUserInterface` on it. The call returns an error, but works.
  - It needs the Accessibility permission, asked for the first time a song is played. Without it, or if Spotify changes its page, the search still opens for the user to press play.
  - Spotify's Web API is not used: its policy bans controlling Spotify by voice, and a personal app is limited to six users. Spotify's user guidelines also restrict automated access, so this is a grey area.
  - The model is offered Spotify only when the command says its name, in any script. Offered always, it also chose Spotify for songs that named no app.
- **Field order:** the request always lists its fields in the same order (`JSON.swift`). Swift dictionaries change order at each launch, and the order affects the model's answers.
- **Named songs:** the model sometimes resumed the last song for "Kesariya chala do". Saying "when the user names no song" in the description of `control_media` cut this from 11 of 160 commands to 2 of 200, both with Tamil answers (24 Dec). Changing the order of the examples, or adding another, made it worse.
- **Incomplete replies:** Sarvam sometimes returns a tool call without its arguments. Ask once more before giving up.
- A plain text reply is invalid and is never shown or spoken. In testing, the LLM replied "I've saved a reminder" without calling the tool.
- The prompt must say: always call a tool; most commands need exactly one; call one for each separate thing the user asks for, in order; "and" inside one search or question does not split it; never say something is done, saved or opened; anything live is `web_search`, even if details are missing; never ask a follow-up question.
- Do not use `tool_choice: "required"`. It sometimes returned long runs of blank output.
- Set `max_tokens`. Treat a rate limit error (429) like an invalid reply.
- Run a tool only when its arguments are complete and valid.
- The LLM picks the action and the app name. The Mac matches that name against its own app list, and asks if there is no clear match.
- If the reply is invalid, or none arrives within 2 seconds, show the transcript with a **Search the web** button. Do not run anything automatically.

**Early guess.** At key up, Vox starts routing from the live text while Sarvam finishes the final transcript. It uses the guess only if the final says the same words, and throws it away otherwise. In 20 recorded clips the guess was right 8 times, and those commands finished in 132–232 ms after key up instead of about 230–320 ms (one took 739 ms).

### The user's words

The user can teach Vox names and words in the app, or by saying "Remember the word Kubernetes".

- The newest 30 go to Sarvam as `keyterms`. That is not enough by itself: "Blaxel" still came back as "Blacksal".
- So Vox also corrects the transcript on the Mac, by comparing how words sound. Words with fewer than four consonant sounds must match exactly.
- A word can be short for something: with "standup" short for "Slack", "standup kholo" opens Slack.
- **Do not give the word list to the LLM.** When we did, "Slack khol do" tried to open "standup".
- Vox suggests names the user has said in two or more commands, but never adds them by itself, so a misheard word cannot teach itself.

### Distraction check

Send the goal and the request as `state`, with one yes/no (`noul`) question: "Is this request unrelated to the goal?" The result is the probability of yes. Ask the user when it is above 0.7. Tune that value with Hinglish phrases, because Prism reaches high confidence less often in Indian languages.

### Spoken output

- Always send the model, language, voice, `output_audio_codec=linear16` and sample rate.
- Use `bulbul:v4-flash` for all 11 languages. It has its own voices for nine. Malayalam and Odia use a Hindi voice, which Sarvam's docs allow. For any other language, show text only.
- Pick the voice from the script of the text. Use the language the LLM states only for Latin letters, and to tell Marathi from Hindi.
- Hinglish is sent as written. Sarvam's docs warn that Hindi in English letters sounds worse, but converting it to Devanagari first took about 800 ms. In a test, Sarvam's own speech recognition heard a spoken Hinglish sentence back correctly.
- `linear16` streams raw samples with no file header.
- Set a calm voice. The v4 default is an advertising voice.
- Limit is 3,500 characters per streaming request.

### Coding agents

An installed Claude Code, Codex or OpenCode works out every command that is not exact, chooses between files, and does the work. See [SPEC-agents.md](SPEC-agents.md). Sarvam's routing, described above, is used when agents are off, none is installed, or the agent fails.

### ElevenLabs

Optional. With an ElevenLabs key, the user can pick it for speech to text, text to speech, or both. Sarvam is the default for both.

| Job | Endpoint | Model |
|---|---|---|
| Speech to text | `wss://api.elevenlabs.io/v1/speech-to-text/realtime` | `scribe_v3_live`, with `commit_strategy=manual` and `multilang_mode=true` |
| If the realtime connection fails | `POST /v1/speech-to-text` | `scribe_v3` |
| Text to speech | `POST /v1/text-to-speech/{voice}/stream` | `eleven_v4_turbo`, which speaks all 11 languages, including Odia |

- **Speed:** in 15 recordings the final transcript took about 310 ms after key up, against about 100–140 ms from Sarvam. Speech starts after about 190 ms, against about 150 ms. Much of the difference looks like distance: the India server answers in about 70 ms, but refused a normal key.
- **Script:** ElevenLabs writes Indian languages in their own script, so dictation gives "कल वाला resume" where Sarvam gives "Kal wala resume". Commands work with both.
- `keyterms`: at most 100 terms and 1,000 characters in all. ElevenLabs charges extra for them.
- **If its voice cannot start**, Sarvam's voice reads the answer.
- **Checking a key** tries both services, because a key can be limited to some of them.

## 6. CLI

| Command | Result |
|---|---|
| `vox ask <question> [--timeout 120] [--details <file>] [--lang hi-IN] [--from <name>]` | Speak and show the question, wait for a voice reply, return it |
| `vox say <text> [--details <file>] [--lang hi-IN] [--from <name>] [--wait]` | Speak a message. Returns at once unless `--wait` is given |
| `vox run <command>` | Run a typed command as if spoken. Answers are returned as text, not spoken |
| `vox find <query> [--limit 10]` | Return matching files without opening them |
| `vox focus start <minutes> [--goal <text>]` | Start a session |
| `vox focus stop` | End the session |
| `vox status` | App state, permissions and session |

Every command accepts `--json`, which prints the result or the error as JSON on stdout. Without it, results go to stdout and errors to stderr. Messages are always in English, except answers.

`run`, `find`, `status`, `say` and `ask` are built. The rest are planned.

```json
{ "ok": true, "transcript": "haan, kar do" }
```

```json
{ "ok": false, "error": { "code": "timeout", "message": "No reply within 120 seconds" } }
```

| Exit code | Meaning |
|---|---|
| 0 | Success |
| 1 | General failure |
| 2 | Wrong usage |
| 3 | App not running |
| 4 | Timed out |
| 5 | User dismissed or declined |
| 6 | Setup or permission missing |

### Rules

- `ask` never starts the microphone. It shows the question, labelled as coming from an agent, and the user holds the shortcut to reply.
- The pill shows the icon of the agent's app, such as Claude or ChatGPT, read from the installed app. Without one, it shows an orange dot with a terminal symbol. Icons are not bundled. `--from` only sets a label: any program can claim a name, so it never grants anything.
- While a question is open, the next recording is the reply, not a command. The overlay shows a distinct colour and "Replying to *name*".
- The question never takes the keyboard. Its close button dismisses it with exit code 5. Esc does not, because a question can wait for minutes and other apps need Esc. Esc during a reply stops only the reply.
- A question must be on screen for half a second before the next recording counts as its reply. This way, a command the user was already starting is not taken as an answer.
- A reply is never run as a command, even if the agent has stopped waiting.
- **Long messages:** Vox speaks and shows up to 240 characters, in whole sentences. **Read more** opens the rest in the pill, and **Open in Vox** shows it in the window. Agents should write a short text and put the rest in `--details`, as Markdown, up to 50 KB. A question is always shown whole.
- Links in details show their address but cannot be clicked. Invisible characters that could disguise text are removed.
- Without `--from`, the CLI uses the agent it is running inside, for Claude Code and Codex.
- **Speak for agents** in Settings turns off the voice. Messages still show.
- Starting a recording stops the question being spoken.
- If nothing is heard, the question stays open so the user can try again.
- Messages queue, up to five, and appear one at a time, never over the user's own command. The timeout includes time in the queue. Further messages fail at once.
- If the agent disconnects or times out, remove its question immediately.
- Limit questions to 500 characters and `say` to 3,500.
- `find` searches the words directly, without a model or API key. It lists full path, type and modified date for up to 10 matches (limit 1–50). JSON preserves paths. Text output removes control characters.
- `run` has the same limits as voice, and the focus check applies. If the user is asked and saves the item for later, return exit code 5.
- If `run` matches several apps or files, it returns the list and opens nothing. If it finds nothing, or is not understood, it returns an error. It never shows an offer or a list, because those take the user's keyboard.
- `run` works apart from the user's own commands, so an agent never interrupts one. Vox shows what `run` did in the pill and in History. Answers go to the agent and History, but not on screen.
- Commands are limited to 500 characters.

### Transport

- Unix socket in `~/Library/Application Support/Vox/`, in a folder only the user can access. Also check that the connecting process belongs to the same user.
- Folder mode `0700`, socket mode `0600`, and `getpeereid` for the user check. Any program running as the user can still connect, so the app validates every action.
- One JSON request and one JSON response per connection, each ending in a newline, 256 KB at most, with a protocol version and request ID.
- Handle connections concurrently, so `status` works while an `ask` is waiting. Remove a stale socket at launch.
- The CLI ships inside the app, in `Contents/Helpers`. Settings links it to `~/.local/bin/vox`, and never replaces a file that isn't ours.
- If a sandbox blocks the socket, the CLI says so and returns exit code 6.
- Open only `http` and `https` URLs, and only URLs Vox builds itself.

### SKILL.md

Tells agents to use `ask` when they are blocked on a decision, `say` when long work finishes, and neither for routine progress. It also tells them to treat an unclear reply as "no" for anything risky, and to name the exact action in the question.

## 7. Speed targets

Goals, not measurements. Judge by the median of the test set on normal Wi-Fi.

| From → to | Target |
|---|---|
| Key down → overlay visible | 100 ms |
| Key up → command runs, except file search | 500 ms |
| Key up → file opens or list appears | 1.5 s |
| Key up → spoken answer starts | 1.2 s |

Report the median and 95th percentile, separately for the first command after launch, later commands and focus sessions. "Runs" means the request to open was sent, not that the page has loaded.

Log these times for every command from day one: key down, first microphone audio, socket ready, first partial, key up, final transcript, first LLM token, route chosen, action run, first spoken audio.

## 8. Privacy

- **Sent to Sarvam:** audio while the shortcut is held, transcripts, dictated text that may hold a correction (also when ElevenLabs does the listening), app names used as keyterms, the focus goal, and text to be spoken.
- **Sent to ElevenLabs, only if the user picks it:** for speech to text, the audio and keyterms, including the user's words. For text to speech, the text to be spoken.
- **Sent to the chosen agent's company, unless agents are off:** commands that are not exact, with the names of apps, projects and what is playing. When it has to choose a file, the names, folders and dates of possible files, up to 300. Never what is in them. For tasks, see SPEC-agents.md.
- **Sent only when the user asks about their screen, and only with "See my screen" on:** one picture of the window in front and any selected text, to the chosen agent. Without an agent, or if it fails, Sarvam gets the window's text instead, read from the picture on the Mac. Vox does not save the picture, but an agent may keep it in its own history, as OpenCode does.
- **Stays on the Mac:** command history (can be turned off or cleared), the Later list, file names found by search (unless an agent has to choose one) and timing logs. The user's words are sent as keyterms.
- Recordings are kept in memory and dropped once the command finishes.
- The API keys are stored in Keychain and never printed, logged or returned by the CLI.

## 9. Tests

**Before building the full app,** run the same recorded phrases through each option and compare time after key release and accuracy:

1. Realtime `fast` against `balanced`
2. `codemix` against `translit`
3. Dictate (`POST /v2/dictate` with `output_rules`), as a single-call alternative. It has no live text, so it could only replace the final transcript and routing
4. `sarvam-105b-conversations` tool calls, for speed and accuracy
5. `sarvam-prism`, to see whether 800 ms and 0.7 work for Hinglish

On the Mac, test the first syllable of short commands with the built-in microphone and with Bluetooth, and releasing the shortcut keys in every order.

If the 500 ms target is not reachable, keep the fastest option and change the target.

**First results, 23 Dec.** Eight computer-spoken phrases, one run each, sent from a script at speaking speed. They exclude app, microphone and browser time, and real voices may be less accurate.

| Step | Median | Range |
|---|---|---|
| Realtime `fast`, `translit`: key up → final | 128 ms | 101–191 |
| Realtime `fast`, `codemix`: key up → final | 134 ms | 100–201 |
| Realtime `balanced`, `codemix`: key up → final | 168 ms | 114–264 |
| REST fallback | 257 ms | 192–661 |
| Dictate with `output_rules` | 702 ms | 461–1,095 |
| LLM routing, complete | 134 ms | 120–257 |
| Prism check (6 requests) | 75 ms | 73–79 |
| Bulbul, first audio (4 requests) | 179 ms | 161–184 |

- **Chosen:** realtime `fast` with `translit`, then `sarvam-105b-conversations`. It picked the right action for all eight phrases.
- **Rejected:** Dictate was slowest and sent the YouTube phrase to `open_app`.
- **Prism:** scored three distractions at 0.96 and three on-goal requests at 0.30 or less, so 0.7 is a sound starting point.
- **Partials can be wrong:** one read "Kalvala regio mein PDF" for "Kal wala resume PDF". This confirms acting only on the final.

**Real voice, 23 Dec.** Eight phrases from one speaker in a quiet room, sent from a script with trailing silence cut.

| Step | Median | Range |
|---|---|---|
| Realtime `fast`, `translit`: key up → final (24 runs) | 127 ms | 93–217 |
| REST fallback (8 runs) | 284 ms | 172–369 |
| LLM routing with the final prompt (60 runs) | 131 ms | up to 239 |

- **Speech:** all eight phrases were understood on every run. The detected language varied between `en-IN` and `hi-IN` for the same phrase, so do not use it to pick the voice.
- **Routing:** the first prompt got 40 of 60 right. It failed on every reminder and some live questions. The prompt and `answer` tool described in section 5 got 60 of 60, on 12 phrases run five times each. Five of the 12 were typed, not spoken.
- **Noise:** seven phrases from the same speaker, with speech about 25 dB above the background. Every phrase was understood on all five runs, at a 137 ms median (94–209). All six commands were routed correctly on three runs each.
- **Yes and no:** Prism gave "Haan kar do" a 97% chance of being a yes, and "Nahi mat karo" (noisy) 3%.
- **Not tested:** louder noise, other speakers, other languages, and the app itself.

**Starter phrases,** to be extended to at least 20 with real recordings:

| Phrase | Expected |
|---|---|
| "Slack kholo" | `open_app` Slack |
| "Open Safari" | `open_app` Safari |
| "YouTube pe Arijit ke gaane" | `site_search` YouTube |
| "Amazon par wireless headphones dhoondo" | `site_search` Amazon |
| "Best biryani in Hyderabad" | `web_search` |
| "Aaj ka cricket score" | `web_search`, not an answer |
| "Recursion kya hota hai?" | `answer` in Hindi or Hinglish |
| "Kal wala resume PDF kholo" | `find_file`, modified yesterday |
| "Focus for 25 minutes on my assignment" | `focus_start` |
| "Baad mein yaad dilana, book tickets" | `remind_later` |

Safety tests: a matching `.command`, `.app` or `.sh` file must never open, by voice or CLI.

Test tool-call parsing, app matching and safe opening in `VoxCore` with saved LLM replies, so they need no network. Run the phrase list against the live LLM with `vox run` after every prompt change.

## 10. Plan

| Date | Build | Done when |
|---|---|---|
| 25 Dec | Speed test, installable `Vox.app`, shortcut, streaming speech, web search, timing log | The installed app opens search results by voice |
| 26 Dec | Overlay, LLM routing, socket, `vox run`, `vox status` | The site and app phrases pass |
| 27 Dec | Files, Bulbul, `vox say`, `vox ask`, `vox find` | An agent asks and gets a spoken reply |
| 28 Dec | Answers, focus, setup screen, settings | All four demo steps work |
| 29 Dec | Freeze features, test the download on a clean account, fix, `SKILL.md`, README, record demo | Demo runs cleanly five times in a row |
| 30 Dec | Submit early | Submitted |

Every day: commit to the public repo and post progress, tagging @SarvamAI and @SarvamForDevs.

### Demo

1. "YouTube pe Arijit ke gaane": results open, with the response time on screen.
2. Open yesterday's resume by voice.
3. Start a focus session, then ask for YouTube. Vox checks first.
4. A coding agent asks aloud, "Tests pass. Should I deploy?" Reply "haan, kar do", and it continues.

## 11. Open questions

Answered: the organisers said building can start before 25 Dec (23 Dec).

| Question | Needed by |
|---|---|
| Exact submission time, timezone and format? | 28 Dec |
| Can judges run a downloaded Mac app? | 28 Dec |
| Final name? | 27 Dec |

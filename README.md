<div align="center">

<img src="assets/icon.svg" width="80" height="80" alt="">

# Vox

**Hold a key, say what you want in Hindi, Tamil, Hinglish or another Indian language, and your Mac does it.**

<img src="assets/pill.png" width="800" alt="The Vox pill opening Notes and pausing music, answering a question, and giving a bug to Claude Code">

</div>

Vox is a Mac app that works on top of whatever you're doing. You don't have to open a browser to look something up, or go and check on a coding agent, so you're less likely to get distracted. It's built with [Sarvam AI](https://www.sarvam.ai) for the [Sarvam Year-End Hackathon](https://www.sarvam.ai/year-end-hackathon), in the "Stop Procrastinating" track.

## What you can say

| Say | Vox does |
|---|---|
| "Slack kholo aur gaana band karo" | Opens Slack and pauses the music |
| "Open my Gmail" | Opens Gmail |
| "YouTube pe Arijit ke gaane laga do" | Opens the YouTube results |
| "Kal wala resume PDF kholo" | Finds the file and opens it, or asks which one |
| "Recursion kya hota hai?" | Answers on screen and out loud, in your language |
| "Yeh error kya hai?" | Looks at the window in front and explains it |
| "Baad mein yaad dilana, book tickets" | Saves it to your Later list |
| "Claude se bolo login ka bug theek kare" | Gives the work to your coding agent, and tells you when it's done |

Hold `fn` to give a command. Hold right Option to dictate text into any app. You can change both.

## Install

You need macOS 14 or later and a [Sarvam API key](https://indus.sarvam.ai).

1. Download the `.dmg` from the [latest release](https://github.com/wkkny/vox-wip/releases/latest), open it, and drag Vox to Applications.
2. Open Vox. macOS blocks it the first time, because it isn't notarized by Apple.
3. Go to **System Settings → Privacy & Security**, and click **Open Anyway**.

Vox opens and helps you add your key and allow the microphone. macOS asks for other permissions only when you use something that needs them, such as Screen Recording for questions about your screen.

If Claude Code, Codex or OpenCode is installed and signed in, Vox can use it to understand commands and do bigger jobs. Without one, Sarvam works out your commands.

### Build it yourself

You need Swift 6.2 or later (Xcode 26).

```sh
git clone https://github.com/wkkny/vox-wip.git
cd vox-wip
scripts/build-app.sh --install
```

## How it works

1. **Hear:** while you hold the key, audio streams to Sarvam's `saaras:v4`, and your words appear live.
2. **Decide:** plain commands, such as "Slack kholo", run on the Mac without AI. For the rest, your coding agent or `sarvam-105b-conversations` picks from a fixed list of actions.
3. **Do:** Vox checks the choice, then carries it out.
4. **Speak:** Sarvam's `bulbul:v4-flash` reads answers aloud.

You can use ElevenLabs for speech instead, but Sarvam is the default.

## For coding agents

Install the `vox` command from Settings. Agents can then speak to you and hear your reply while you work on something else:

```sh
vox ask "Tests pass. Should I deploy to production?"
vox say "The build finished with 2 warnings."
```

Run `vox --help` for the rest.

## Privacy and safety

- The microphone is on only while you hold the key. Audio goes to the speech service you chose.
- Vox takes a picture of the front window only when you ask about it. The picture goes to your coding agent. Without one, or if it fails, only the window's text goes to Sarvam. You can turn this off.
- Text on your screen can't make Vox open files or start work. A question about the screen can only lead to an answer, a search or a saved note.
- Agents can read and edit files in your project, and look up simple facts. Vox asks you before most other commands, and before they use the network.
- API keys are stored in the Mac's Keychain. History stays on your Mac, and you can turn it off.

## Development

```sh
swift test
```

- [SPEC.md](SPEC.md): how Vox works, including a full list of what is sent where
- [SPEC-agents.md](SPEC-agents.md): coding agents and permissions
- [design.md](design.md): how it looks

The specs also describe features that aren't built yet. The interface translations haven't been checked by native speakers yet.

## License

[MIT](LICENSE). The fonts have their own licenses: Geist uses the [SIL Open Font License](Resources/Fonts/Geist-LICENSE.txt). Boska and Switzer use the ITF Free Font License, so they aren't in this repo. The build script downloads them.

# Working with coding agents

> Status: draft 2, 24 Dec 2026. Adds to [SPEC.md](SPEC.md). Where the two disagree, this file wins.

Give real work to Claude Code, Codex or OpenCode by voice, in your own language, without leaving what you are doing. Vox starts the work, shows it, asks you when the agent needs a decision, and tells you the result aloud.

**Say it, keep working, hear when it's done.**

## 1. Who does what

| Part | Job |
|---|---|
| **Sarvam** | Hears you and speaks to you. It also summarises long results, and works out commands when no agent is installed |
| **Claude Code, Codex, OpenCode** | Decide what every command means, except the plainest ones, and do the work |
| **Vox** | Runs exact commands itself, carries out what the agent decided, shows progress, carries your decisions, and enforces the limits |

```
You speak → Sarvam: text → exact command? ─ yes → Vox does it, no AI (instant)
                               └─ no → agent decides (about 1.1 s)
                                        ├─ action     → Vox does it: app, music, search, file, answer
                                        ├─ look up    → opens a browser search (for now)
                                        ├─ small task → agent, fast model (about 3–5 s)
                                        └─ big task   → agent, the user's own model (minutes)
                                                            ├─ progress → pill
                                                            ├─ "may I run this?" → spoken question → your voice → agent
                                                            └─ result → Sarvam: short summary → spoken
```

The agent only names an action from a fixed list. Vox checks it and carries it out, so a decision can never do more than that list allows. Small and big tasks use the same agents, tools and permissions. Only the model, effort and prompt differ.

### Small and big tasks

| | Small | Big |
|---|---|---|
| **For** | One question, lookup or tiny edit: "fn key kaunsi file mein hai?", "is error ka matlab kya hai?" | Fixes, features, tests, reviews |
| **Model** | The fast default in section 7 | The one set in the agent |
| **Effort** | Low | The agent's own setting |
| **Prompt** | Vox's short one | The agent's own |
| **Shown** | In the pill, which waits for the answer | As a background task |

- **When unsure, start small.** If a small task turns out to be big, the agent hands it over with a note on what it found, and Vox starts a big task in the same project. The user does nothing. After 20 seconds a small task moves to the background and Vox says so.
- **Measured on 24 Dec** in this repository, with the agent already running: Claude Haiku took 1–5 s and Codex Luna 3–4.5 s, including one to three tool calls. Plain answers without tools took 1–2 s.

### Keeping it fast and cheap

- **Skip the AI for exact commands** (section 4).
- **Keep the agent running.** Starting cold adds 2–4 s. Claude Code and Codex start when the shortcut is pressed and stop after five idle minutes. OpenCode starts when first needed.
- **Load only what a small task needs:** the tools to read, search and edit, plus Vox's own. None of the user's other MCP servers, plugins or hooks. Project instructions such as `CLAUDE.md` load for big tasks only.
- **Short prompt for small tasks.** With Vox's own prompt, Claude read about 8,000 tokens for a lookup instead of about 18,000. For Codex it was about 16,000 instead of 19,000, mostly cached.
- **Ask for few, parallel tool calls and a one or two sentence answer.** Vox speaks it as it is when it is already in the right language, so there is no summary call.
- **Send the smallest context:** selected text instead of a picture, a picture only when needed, and never the whole screen "just in case".
- **Follow-ups reuse the session,** so what was read is already cached. Start a new session after 10 minutes, or when the topic changes.
- **Show tokens and time** for each task on the Tasks page.

## 2. Principles

1. **Use the installed CLI.** Vox runs the user's own `claude`, `codex` or `opencode`, unmodified. It bundles none of them.
2. **Vox never handles sign-in.** The user signs in inside the agent, with a subscription or an API key. Vox shows no provider login, asks for no provider key, and never reads or stores a token. This is also what Anthropic's terms require.
3. **The user decides.** An agent runs no command without a spoken or clicked yes. An unclear reply is not a yes.
4. **Nobody sets up projects.** Vox finds the git repositories in the home folder by itself. Work that is about the Mac or an account needs none, and starts in an empty folder of Vox's own.
5. **Same behaviour for every agent.** Differences stay inside one adapter each.

Principle 3 of SPEC.md ("only safe actions") still covers everything Vox does by itself. Work inside a project is done by the agent, under these rules.

## 3. What the user can say

| Say | Vox does |
|---|---|
| "Claude se bolo login ka bug theek kare" | Starts a task with Claude Code in the current project |
| "Codex, vox project ke tests chala do" | Starts a task with Codex in `vox` |
| "Is error ko theek karo" | Starts a task with the default agent |
| "Aur dark mode bhi add karo" | Continues the latest task |
| "Codex ka kaam kahan tak pahuncha?" | Says the status from what Vox already knows, without asking the agent |
| "Claude ko rok do" | Stops that task |
| "Haan, kar do" / "Nahi" | Answers the question on screen |

**Choosing the agent:** the one named, else the one whose task is being continued, else the default from Settings.

**Choosing the project:** the one named, matched by sound as app names are, among the repositories Vox finds, latest used first. Else the project of the task being continued. Else the last one used. If several fit, Vox lists them. If none does, the agent looks for it. Vox looks in Desktop, Documents and Downloads only when the project is nowhere else, because macOS then asks the user.

**Continue or start new:** "aur", "phir", "also", or naming nothing within 10 minutes of a task finishing continues it. Naming a different agent or project starts a new task.

## 4. Working out a command

### Exact commands, without AI

Vox runs a command itself only when **the whole sentence** is one it knows, in any supported language or script:

- **Open one app:** an open word plus the exact name of an installed app, or a known nickname: "Slack kholo", "open Chrome".
- **Control what is playing:** pause, resume, next, previous, with or without a player's name: "gaana band karo", "agla gaana".

Everything else goes to the agent: a name that is only close, two requests in one, a "not", a question, or any extra word. A wrong instant action is worse than a one second wait.

### The agent decides

The default agent gets the command and a small state: installed apps, the app in front, what is playing, project names, and the latest task. It replies with JSON calls and has no tools of its own in this step. The rules are in `AgentRules.swift`, tested on 113 phrases on 24 Dec.

| Tool | When |
|---|---|
| `open_app` | Open or switch to an app, using the exact name from the list, however it was said or misheard |
| `open_site` | Go to a website itself, such as Gmail or linkedin.com. `Site.swift` holds the well-known ones, which open without the agent. Any other address must match what the user said, or Vox searches instead |
| `control_media` | Pause, resume, next, previous, when no song is named |
| `play` | A named song, artist, mood or playlist. In the player named, else Spotify if installed, else YouTube. Videos are YouTube |
| `open_search` | The user wants to look through results: shopping, videos, places, images, a named site |
| `look_up` | A live fact: scores, weather, prices, news. For now Vox opens a browser search, because agents took 7–10 s and could miss the answer. Compare Codex's web search before changing this |
| `answer` | Something the model already knows that does not change. Never uses the internet |
| `see_screen` | Anything about the window in front or what is selected in it. Vox takes one picture of that window, never the whole screen, and asks the agent again with it. Only answers, searches and saving may come out of that, because a page could hold a trick. Sarvam alone gets the text in the picture, read on the Mac. Vox keeps no picture |
| `find_files` | A file on this Mac |
| `work` | Read or change a project, or run something in it. With `size`, and `agent`, `project` and `continues` when said |
| `use_mac` | Anything else to find out or do on the Mac or in the user's accounts, such as their GitHub username, battery or disk space. No project |
| `task_control` | `status` or `stop` for a running task |
| `save_for_later`, `remember_word` | Reminders, and how to spell a name |
| `ask_user` | A wrong guess would matter and the state does not settle it |

- `task` is the request in full, in the user's words. It is never shortened or translated.
- **No agent, no answer in 6 seconds, or a usage limit:** Sarvam's router takes over, as before, without `work` and `look_up`. If that fails too, Vox offers a web search.
- A file described but not named ("woh sheet jisme kharcha likha hai") is chosen by the agent from a list of names, and Vox opens it by the safe-opening rules.

### Opening the right app

1. An exact name opens at once.
2. Otherwise the agent picks from the installed list. If two fit equally, the user chooses.
3. Vox checks the choice. An app that is not on the list is never opened.
4. If the chosen app neither sounds like what was said nor is a known nickname, Vox asks "Open Figma?" first. Descriptions such as "code editor kholo" name no app, so they open without asking.
5. Not installed: Vox says "Photoshop isn't installed" and offers a web search. It never opens something similar instead.

## 5. Running a task

### States

`starting → working → (waiting for you ⇄ working) → done | failed | stopped`

- Up to three big tasks at once, and one per project, so two agents never change the same files. A second task for a busy project waits its turn.
- A task has no time limit, but Vox says so if an agent has sent nothing for two minutes.
- Quitting Vox with tasks running asks first, then stops them. Tasks survive as sessions the user can continue later, in Vox or in the agent itself.

### Prompt

Vox sends the user's words, plus a short note: the request was spoken, so words may be misheard; work only in this folder; finish with one or two plain sentences on what changed and what is left.

### Result

- The agent's last message is shown in full in the window, as Markdown.
- For a big task, Sarvam turns it into one or two sentences in the user's answer language. Vox speaks that and shows it in the pill. It must keep failures: if tests failed, the summary says so.
- If the summary fails, Vox speaks "Claude is done in vox" and shows the text.

## 6. Permissions

| The agent wants to | Default |
|---|---|
| Read and search inside the project | Allowed |
| Edit files inside the project | Allowed |
| Look things up with a command that cannot change anything, such as `git log` or `rg` | Allowed |
| Run any other command | **Ask** |
| Read or change anything outside the project | **Ask** |
| Work on the Mac itself: read files in the home folder that are not hidden, in Library, or named like a secret | Allowed |
| Plain facts, such as `gh api user`, `gh pr list`, `df -h`, `git config user.name` | Allowed |
| Use the network | **Ask** |

Commands that only look are what make small tasks fast. Every agent asks Vox about every command, and Vox allows a short fixed list. Codex also keeps its own sandbox on, so an approved command still has no network and cannot write outside the project. If the sandbox stops a command the user allowed, Vox lets Codex run that same command again without it.

Vox passes these rules to each agent. It never turns on a "skip permissions" mode, and never answers for the user.

### Asking

1. The pill shows the agent, the project and the exact command. Long commands are shown in full, never cut off.
2. Vox says what it is in the user's language: "Claude tests chalana chahta hai. Chala dun?" The words come from the agent's own description. The command on screen is what counts.
3. The user holds the shortcut and answers, or clicks **Allow** or **Don't allow**.

- **Yes** needs a clear yes from a fixed list per language, with nothing else that changes it. "Haan, lekin pehle commit karo" is not a yes. It is sent to the agent as a no, with those words.
- **Commands that delete, push, deploy, publish, install, use `sudo`, or download and run something need a click.** Speech recognition once turned silence into "Yes.", so voice is not enough here.
- A reply with a question mark, such as "Haan?", is not a yes.
- "Allow for this task" (built in the engine, no button yet) covers the same command again in the same task. There is no permanent "always allow".
- Unanswered questions wait. The task shows "waiting for you" and nothing runs.
- These lists catch mistakes, not a hostile agent. The agent's own sandbox stays on as well.

## 7. The three agents

Tested on 24 Dec 2026 with Claude Code 2.1.352, Codex 0.179.0 and OpenCode 2.5.1. In a test project, all three asked before running a command and respected a no.

| | Claude Code | Codex | OpenCode |
|---|---|---|---|
| **Start** | `claude -p` with `stream-json` in and out | `codex app-server` | `opencode acp` |
| **Format** | One JSON object per line | JSON-RPC, one per line | JSON-RPC (Agent Client Protocol) |
| **Ask Vox** | `--permission-mode acceptEdits --permission-prompt-tool stdio` | `sandbox: workspace-write`, `approvalPolicy: untrusted`, `approvalsReviewer: user` | Its own mode, `vox-task`, in `OPENCODE_CONFIG_CONTENT`: `*: deny`, and `ask` for reading, searching, editing and commands |
| **Asks with** | `control_request`, `can_use_tool` | `item/commandExecution/requestApproval`, `item/fileChange/requestApproval` | `session/request_permission` |
| **Answer** | `allow`, or `deny` with a message | `accept` or `decline`, then the user's words with `turn/steer` | `once` or `reject`. A no ends its turn, so Vox sends the user's words as the next prompt |
| **Continue later** | `--resume <session id>` | `thread/resume` | `session/resume` |
| **Finished** | `result` | `turn/completed` | reply to `session/prompt` |
| **Memory while running** | about 130 MB | about 120 MB | about 600 MB |

- **Codex sometimes edits files with a shell command**, which asks for approval. Vox tells it to use its edit tool, and to run commands one at a time.
- **One change to several files** is a question for each file, and needs a yes to all.
- **Default models for deciding and small tasks.** The user can change them:

| | Default | Right choice | Time to decide | Small project task |
|---|---|---|---|---|
| Claude Code | Claude Sonnet 5.5 | 65/66 | 1.1 s | 3.4 s |
| Codex | GPT-6.1 Terra | 66/66 | 1.8 s | 4.8 s |
| OpenCode | GPT-6.1 Terra Fast, with a ChatGPT plan | 66/66 | 1.2 s | 2.9 s |
| OpenCode | DeepSeek V4.1 Flash Fast, without one | 65/66 | 1.1 s | 2.4 s |

  Medians, one run per phrase, from 47 models that gave scores. Claude Haiku was quicker (0.9 s, 64/66), but opened the wrong app once and refused to open one. "Fast" versions may use more of a plan; this is not checked.
- **OpenCode** may use the user's ChatGPT plan, their Claude plan through the installed Claude Code, or any provider key. Vox only shows the models it lists.
- For big tasks, the agents load the user's own project instructions, such as `CLAUDE.md` and `AGENTS.md`, because this is real work in their project.
- **Looser settings must not take effect.** Tested on 24 Dec with permissive user and project settings:
  - **Claude Code:** `--safe-mode` and no setting sources.
  - **Codex:** the project is marked untrusted for the run, and apps, plugins, hooks, MCP servers, sub-agents and web search are off. This also stops Codex from noting in the user's settings that the project is trusted. **One exception:** commands the user chose to always allow in Codex itself (`~/.codex/rules`) still run without a question. Codex has no way to turn those off here.
  - **OpenCode:** project settings are off, and the rules of `vox-task` come after the user's own. Vox checks that this mode is on before it sends anything.

### Adapter

```swift
public protocol AgentSession: Sendable {
    var events: AsyncStream<AgentEvent> { get }  // started, activity, needsPermission, message, finished
    func send(_ prompt: String) async throws
    func answer(_ request: PermissionRequest, _ decision: PermissionDecision) async throws
    func stop() async
}
```

The shared types are in `AgentContract.swift`. Codex and OpenCode share `RPCSession`, and each has a dialect that says what its messages mean. `CodingAgent` and `LineProcess` are in `CodingAgent.swift`. The rest of Vox never checks which agent it is talking to.

### Finding and checking them

- Look in the folders of the user's login shell, then in the usual install folders.
- Settings shows each one as **Ready**, **Not signed in** or **Not installed**. "Ready" means it answered a tiny request, sent when the user turns the agent on and not at every launch.
- Look again each time Settings opens and a task starts, so an agent installed or removed while Vox is open is noticed.
- An agent older than the version tested in this section shows **Update Claude Code**. It still runs, because it may work.
- If an agent is not signed in, Vox says to open it in Terminal and sign in there.

## 8. Agents can use Vox

Every task gets a small MCP server, `vox mcp`, that talks to the running app over the existing socket.

| Tool | Does |
|---|---|
| `ask_user` | Asks aloud and waits for a spoken reply |
| `say` | Tells the user something, without waiting |
| `open` | Opens an app, a site search or a file, with the safe-opening rules in SPEC.md |
| `find_files` | Lists files by name, as `vox find` does |
| `hand_over` | For small tasks: passes the work on as a big task, with notes |
| `see_screen`, for a running task (not built) | A picture of the window the user is looking at. No question if the user's own words were about the screen, such as "yeh error kya hai?". **Otherwise it asks every time** |

- They follow the same limits as the CLI. They can never approve the agent's own request, press keys, or start the microphone.
- Agents the user started outside Vox can keep using `vox ask`, `say`, `run` and `find`, and get the rest through `SKILL.md`. `see_screen` is only for tasks started in Vox.

## 9. What the user sees

**Pill**
- A running task is a small row: the agent's icon, the project, and what it is doing now. It takes no keyboard and hides after a few seconds. Holding the shortcut brings it back.
- A question stays until answered, one at a time.
- A result shows the summary, with **Open** for the full text.

**Window:** a new **Tasks** page lists running and finished tasks. Each shows the request, agent, project, questions and answers, the files changed, and the full result. **Continue** and **Open in Terminal** pick it up again.

**Settings**
- **Agents:** the three, with their status and a switch, a model each, and the default agent.
- Each agent has two models: one for small tasks (its fastest by default) and one for big tasks (its own setting by default).

## 10. Privacy

- The default agent's company gets the text of every command that is not exact, with the state in section 4: app names, project names, what is playing. Settings says so. Turning agents off sends commands to Sarvam only.
- For tasks it also gets whatever the agent reads in the project, as when using that agent directly.
- Sarvam gets the audio, the request, the agent's final message (to summarise it) and spoken questions. It does not get files or command output.
- Tasks are kept on the Mac, with History, and cleared with it.

## 11. Errors

| Problem | What the user sees |
|---|---|
| No agent installed | "Install Claude Code, Codex or OpenCode to do this" |
| Agent not signed in | "Open Claude Code and sign in" |
| Usage limit reached | "Claude has reached its limit", with the option to use another agent |
| No project found | The agent works on the Mac itself, and looks for the project |
| Agent quit in the middle | "Claude stopped before finishing", with **Continue** |
| Project has uncommitted changes | Nothing. The agent sees them, and Vox never commits or discards anything itself |

## 12. Tests

- **Without a network:** each adapter reads recorded output from its agent: a normal task, a permission request, a refusal, a crash, a usage limit, not signed in.
- **Approvals:** a clear yes, a clear no, a yes with a condition, silence and noise, in every language. Anything unclear must never run. Commands that need a click must not run by voice.
- **Limits:** a small test project with a file outside it. For each agent: editing inside works, a command asks, reading outside asks, and permissive user settings change nothing.
- **Exact commands:** phrases that must match, and near ones that must not: "Slack mat kholo", "Slack kholo aur…", "band karo na yeh wala tab".
- **Deciding:** the 66 phrases score at least 64 with each default model, plus 20 task phrases in Hinglish, English and Tamil, half small and half big.
- **By hand:** `voxprobe task codex <folder> small yes "request"` does real work and prints every step.
- **Speed:** ten small tasks per agent, reporting the median time and tokens. Goal: under 4 s after the transcript.

## 13. Build order

| Date | Build | Done when |
|---|---|---|
| 25 Dec | Task engine, small and big tasks with Claude Code, projects, routing, pill row, spoken result | "Claude se bolo…" changes a test project and Vox says what changed |
| 26 Dec | Voice and click approvals, Codex, OpenCode, follow-ups, stop | The same demo works with all three |
| 27 Dec | `vox mcp`, Tasks page, Agents in Settings | An agent asks a question aloud and uses the answer |
| 28 Dec | `see_screen`, error states, limits test. Then no new features | The section 12 tests pass |
| 29 Dec | Test on a clean Mac account, `SKILL.md`, README, demo video | The demo runs five times in a row |
| 30 Dec | Submit early | Submitted |

**If behind, cut in this order:** `see_screen`, several tasks at once, Tasks page, OpenCode. **Protect:** Claude Code, approvals and the spoken result.

**Dropped from SPEC.md:** focus sessions, the distraction check, `vox focus`, and storing provider API keys in Vox.

### Demo

1. While reading something else, say "Claude se bolo login page ka bug theek kare aur tests chala de".
2. Keep working, and play a song by voice. The pill shows Claude editing.
3. Vox asks "Tests chala dun?" Answer "Haan, kar do".
4. Vox says, in Hinglish, what was fixed and that the tests pass.
5. "Codex se bolo isko review kare." A second agent takes over.

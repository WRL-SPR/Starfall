
![Starfall — Voice and text for your Mac](assets/starfall-banner.svg)

<p align="center">
  <a href="README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <a href="https://github.com/walidboulanouar/freefall/tree/v0.3.1"><img src="https://img.shields.io/badge/based%20on-Freefall%200.3.1-6b5bff" alt="Based on Freefall 0.3.1"></a>
</p>

<p align="center"><b>A Mac assistant that acts the moment you ask, on the AI plan you already pay for.</b></p>

<p align="center">
  <a href="#install">Install</a> · <a href="#how-it-works">How it works</a> · <a href="#features">Features</a> · <a href="#choose-a-model">Models</a> · <a href="#safety">Safety</a> · <a href="#development">Development</a>
</p>

<img align="right" src="assets/starfall-icon.png" width="108" alt="Starfall app icon">

**Starfall** is a free, open source beta that controls Mac apps from what you say or type. It is based on [Freefall](https://github.com/walidboulanouar/freefall) 0.3.1, an open source screen and voice agent. Tell the widget "find Apple's list of Mac keyboard shortcuts": it looks for the page, opens it in your browser and says so in a caption at the bottom of the screen. When a task needs clicks, a separate pointer shows where they go.

### Goal

Anyone should be able to control their computer easily and quickly **with a plan they already pay for, or with a local LLM**. The project is not trying to beat another product.

- **Fast and accurate.** It aims for low latency and a feel close to OpenAI Skydive.
- **Light on usage.** It cuts the tokens each task takes.
- **With what you have.** It is not tied to one plan: choose ChatGPT, Claude, a local LLM or another agent.

It is still a beta, and work on speed and token use continues.

| From Freefall | Added or changed in Starfall |
| --- | --- |
| Screen capture, task engine, command grammar, safety checks, MCP server | On-screen widget, a nebula animation that follows your voice, captions |
| Four control modes and many model providers | Korean and English interface |
| ChatGPT plan through Codex | ChatGPT plan through OpenAI's official sign-in, Claude plan through Claude Code |

The Windows and Linux code comes from the original. Starfall is only checked on the Mac.

## Install

You need **Apple silicon (M1 or later) and macOS 14 or later**. It does not run on Intel Macs.

1. Download `Starfall-…-arm64.dmg` from [Releases](https://github.com/jinquell/Starfall/releases).
2. Open the DMG and drag **Starfall** to the **Applications** folder.
3. Open Starfall. The first time, macOS blocks it as an app from an unidentified developer. Close the warning, go to **System Settings → Privacy & Security**, click **Open Anyway** near the bottom, and confirm.

The warning appears because the app is not signed with a paid Apple developer certificate or notarized by Apple. Only open files you downloaded from the Releases page above. To check that a file is the original, run `shasum -a 256 <file>` in Terminal and compare the result with the value in the release.

There are no automatic updates. To update, download the new version and replace the app the same way. The original project's install command and DMG install Freefall, not Starfall.

### First setup

1. Right-click the star in the menu bar, open **Settings → General**, and choose the interface language and the widget's position.
2. In **Settings → Voice**, set up a local speech model. The language you speak is a separate choice from the interface language.
3. In **Settings → Models**, choose the model that handles your requests. You can also click the model icon in the widget.
4. Click the widget to type, or press the microphone to talk. The voice shortcut is in **Settings → Shortcuts**. A conversation started with the microphone listens again after each answer; click the widget, press Esc twice or say "stop" to end it. With macOS speech recognition it also listens while it works: what you say then is handled after the current task, and starting with "no," changes the task right away. While another app plays sound during a conversation, it only takes words that start with "Starfall".

| Permission | Used for |
| --- | --- |
| Screen Recording | The screen sent to the model |
| Accessibility | Pressing buttons, choosing text fields, typing |
| Microphone | Voice requests |

Give these permissions to **Starfall**, not to Terminal. After allowing Screen Recording, quit the app and open it again.

## How it works

```mermaid
flowchart LR
    W[Widget<br/>voice or text] --> P
    S[Screen<br/>only what changed] --> P
    P[Model<br/>one command per line] --> G
    G[Safety check<br/>rules, risk, confirmation] --> E[Run<br/>clicks and typing]
    E --> M[Mac app]
    M -->|new screen| S
    U[Esc twice or the widget] -.->|stop| E
```

The macOS app (Swift) collects the screen and your voice and passes them to a task engine (Python) running on your Mac. The engine checks each command line the model writes before it asks the app to run it.

## Features

- **Widget and captions.** Ask by voice or text and read the result in a caption.
- **Works without getting in your way.** In Background mode it controls the target app without moving your own pointer.
- **Your choice of model.** Use a ChatGPT or Claude plan, a service with an API key, or a model running on your computer.
- **Speech recognition on your Mac.** With a local speech model your voice never leaves the Mac.
- **Instant commands.** Simple English commands such as "scroll down", "next tab" and "open Safari" run without calling a model.
- **MCP server.** Other agents can see the screen and ask for actions through the same safety checks.

| Widget state | What to do |
| --- | --- |
| Waiting for input | Click the field to expand it. Bring back a closed widget from the menu bar. |
| Listening | The star in the blue-violet nebula follows your voice. The request is sent when you stop talking. |
| Working | A separate pointer shows where it is acting. Click the widget to stop. |
| Awaiting approval | Allow or refuse in the dialog. |
| Answer | A dark translucent caption rises from the bottom. It shows up to three lines, and closing it also clears the lines still waiting. |

### Languages

- **Interface:** Korean and English. On a Mac set to any other language it appears in English.
- **Requests:** Speak or type in any language your chosen model understands.
- **Speech recognition:** Automatic detection, or English, Spanish, French, German, Portuguese, Arabic, Hindi, Chinese, Japanese, Korean or Russian. Parakeet, the default local model, only knows 25 European languages; for others, choose Whisper, or Apple's speech recognition on macOS 26 or later.
- **Talking while it works:** Interruptions such as "stop" and "no," are understood in Korean and English only.

### Control modes

| Mode | What it does | Your pointer |
| --- | --- | --- |
| Dry-run | Shows the plan and positions, and presses nothing. | Stays put |
| Background (recommended) | Acts only in the target app. You can keep using other apps. | Stays put |
| Drive | Uses the real mouse and keyboard. Must be allowed in Settings. | Moves |
| Guide | Only points at things and explains. | Stays put |

Claude widget requests work in Background mode only.

## Choose a model

| | ChatGPT | Claude Code |
| --- | --- | --- |
| Connection | OpenAI's official "Sign in with ChatGPT" (the older Codex way also works) | The sign-in session of the official Claude Code |
| Choose it | ChatGPT in **Settings → Models** or the widget's model icon | Claude in **Settings → Models** or the widget's model icon |
| Voice | Local recognition and continuous conversation | Local recognition and continuous conversation |
| Confirmation | Never asks. Payments, signatures and passwords are left to you | Never asks. Payments, signatures and passwords are left to you |

OpenAI, Anthropic, Gemini, OpenRouter and DeepSeek with an API key, and local servers such as Ollama and LM Studio, also work as they do in Freefall. See the [original model guide](README-Freefall.md#use-any-model) for connection strings. Each service sets its own prices.

### Use your Claude plan

Widget requests run **without a terminal**. For each request Starfall starts the official, signed-in Claude Code in the background and ends it once the answer arrives. It sends along a few recent exchanges from the last 15 minutes so that short replies make sense. To start the next request sooner, it keeps a fresh Claude Code ready and closes it after 10 minutes without use; nothing is sent to the model while it waits. When you ask, it looks at the screen and controls apps **without asking for approval**. It presses buttons in the background where it can. Where it cannot, it briefly brings the app to the front, clicks with the real pointer, and then puts back the pointer and the app you were using. Stopping in Starfall also ends the running Claude Code at once.

If Claude Code is missing or not signed in with Pro, Max or Ultra, the widget says why. Install it, sign in, and ask again.

Starfall does not offer a Claude sign-in or read your sign-in details. It only runs the unmodified, official Claude Code that you installed and signed in to on your own Mac. Anthropic does not allow other apps to offer Claude sign-in or to send requests on a plan on a user's behalf. The documents do not say clearly whether running it in the background as this app does counts, so please check the terms yourself and use only your own account. [Official notice](https://code.claude.com/docs/en/legal-and-compliance)

Plan usage and extra usage charges follow your account settings. Providers that use a separate API key are billed differently. [Claude connection script](app/Resources/Starfall-Claude.command) · [Background runs](src/freefall/server/claude_code.py) · [MCP tools](app/Resources/starfall_mcp.py)

### Claude's own computer use (optional)

The `computer-use` feature built into Claude Code works with the same plan sign-in, with no API key. It needs macOS 14 or later and a Pro, Max or Ultra plan, and it is off by default.

1. Open the Claude Code terminal from the Starfall menu, then choose `computer-use` in `/mcp` and turn it on. This feature only works in the terminal.
2. Follow the instructions to give **your terminal app** the Accessibility and Screen Recording permissions. They also apply to every other program you run in that terminal, so turn them on only when needed.
3. Ask in that terminal. You approve each app and each action there.

Widget requests do not use this feature. Starfall's payment and delete confirmations and its stop control do not cover it either: read each request before you approve it, and press Esc in the terminal to stop. [Official guide](https://code.claude.com/docs/en/computer-use)

## Your screen and privacy

- Your screen, the final text of what you say, and the app details a task needs may be sent to the model service you chose. Close sensitive windows before sharing the screen.
- With local speech recognition, your voice is processed on the Mac.
- Values in password fields are never read or sent. Windows of major password managers are hidden from the screen that is sent. Browser extension windows cannot be hidden.
- Private mode sends the screen of one app you choose.
- Claude widget requests send one window of the app being used and the names of its buttons and links, not the whole screen. If no window is found, the whole screen is sent.
- In Background mode with the whole screen, capture starts when a request arrives. If another app covers a button it needs, it may stop the task.

## Safety

- **With an API key or a local model, it asks before actions that are hard to undo:** sending messages, deleting, paying and entering sign-in details. You can turn this off in **Settings → Safety**, but quitting apps and closing windows or tabs always asks.
- **Requests on a ChatGPT or Claude plan are never asked about.** Sending and deleting also run without a dialog, so be clear about what you want. It does not pay, sign or enter passwords, and tells you to do those yourself.
- **No answer means no action.** An ordinary confirmation counts as refused once the approval time you set has passed (1 to 10 seconds, 3 by default).
- **You can stop it at any time.** Press Esc twice within a second or click the widget.
- **What it types is not logged.** Logs keep only the number and kind of characters.

For security problems, see [SECURITY.md](SECURITY.md).

## What has been checked

| Checked on a real Mac | Result |
| --- | --- |
| Calculator through Claude Code | Entered 7 + 6 and equals, and confirmed 13 |
| A widget request to Claude | The earlier result 13 changed to 8 + 9 and 17, and the caption showed it was done |
| Captions and stopping | Confirmed the three-line limit, closing everything, and starting a new request after a stop |

**Still to be checked:** the whole path from Claude voice input to captions, controlling windows covered by other apps, and long sessions on high refresh rate displays. Running Claude without a terminal was checked by using the installed app. Clicks may not work in some apps, and success rates per app have not been measured. Claude Code opened in the terminal asks before every screen check and click.

## Development

Starfall uses a Swift client for macOS together with a Python task engine. Run these from the root of the repository.

```sh
python3.13 -m venv .venv
source .venv/bin/activate
python -m pip install -e '.[dev]'
python -m unittest discover -s tests -p 'test_starfall_claude.py'
cd app
swift build -c release --product FreefallApp
swift test --filter 'AnswerLayoutTests|WidgetDockTests'
```

The Swift build produces only an executable. [build_starfall_dmg.sh](scripts/build_starfall_dmg.sh) makes the full app with Python inside, and the DMG. It downloads pinned versions of Python and the packages and checks their hashes, so it needs a network connection and Python 3.11 or later. [stage-starfall.sh](app/scripts/stage-starfall.sh), which reuses the Python of an installed app, needs `uv`. Both [sign](app/scripts/sign-starfall.sh) with a code signing certificate named `Starfall Local Development`. The certificate and its private key are not in the repository, so you have to create your own. Before updating, make a [compressed backup](app/scripts/backup-starfall.sh).

| Code | Role |
| --- | --- |
| [VoiceWidget.swift](app/Sources/FreefallApp/VoiceWidget.swift) | Input field, nebula animation, captions |
| [AppState.swift](app/Sources/FreefallApp/AppState.swift) | Passing on voice and text, stopping, choosing the model |
| [ClientSession.swift](app/Sources/FreefallClient/ClientSession.swift) | Screen capture and actions on the Mac |
| [session.py](src/freefall/server/session.py) | Task state, request lifetime, delivering answers |

The command grammar, MCP connection and terminal commands are the same as in Freefall. [Command grammar](README-Freefall.md#command-grammar) · [MCP](README-Freefall.md#use-it-from-other-agents-mcp) · [Command line](README-Freefall.md#command-line)

## Credits and license

Starfall is an independent project based on [Freefall 0.3.1](https://github.com/walidboulanouar/freefall/tree/v0.3.1), not an official version of Freefall. It keeps the original copyright and the [MIT license](LICENSE). Some modules and build targets keep their original names so that settings stay compatible. The original README is in [README-Freefall.md](README-Freefall.md), and the original website is in [docs](docs/README.md).

Starfall is a personal project with no connection to OpenAI, Anthropic or Google, and is not endorsed or sponsored by them. ChatGPT, Claude, Gemini and other names are trademarks of their owners, used only to say which service the app connects to.

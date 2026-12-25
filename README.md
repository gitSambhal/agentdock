# Suhail Akhtar's AgentDock

Made by [Suhail Akhtar](https://github.com/gitSambhal). [Try the live demo](https://gitsambhal.github.io/agentdock/).

A small card at the macOS Dock or the notch that shows Claude Code permission requests and questions. Click Allow or Deny, or click an answer.

![The notch grows into a card with a command. After a click on Allow, the card goes back into the notch.](docs/notch.gif)

- In the Folder design, the colored tab shows the project. Tabs behind it show other projects that wait, and a click on one shows its request.
- Ten designs and three places. See [Designs](#designs) and [Position](#position).
- The card also shows the folder, the Git branch, the session title and the app.
- A line, a ring or a number shows the time that is left. In the Folder design, the line under the tab gets shorter as the time runs out. The ring at the notch and in Liquid and Island can also have the seconds inside it: turn on **Show seconds in the time ring** in the menu.
- Point at the card to see the full command or change. At the notch, the card always shows it.
- AgentDock never answers for you. After 60 seconds without an answer, or when the app is paused or closed, only the normal Claude Code prompt remains.
- Multiple-choice questions show one button for each option. You can also type your own answer. The card takes the keyboard only while you type in it.
- For questions, the 60 seconds start again when you click, type or point at the card. The limit for one request is about 10 minutes.
- A sound tells you when a request arrives, and a different one when Claude finishes. Requests that arrive together make one sound. Turn off **Play sounds** in the menu if you do not want them.
- Optional: a card shows when Claude finishes its answer, and a click takes you to the session. See [Finished answers](#finished-answers).
- Plans (`ExitPlanMode`) and questions with previews stay in the agent session.
- It works in the terminal and in the Code tab of the Claude desktop app. In auto mode, cards are rare, because Claude Code asks for few permissions. Questions still show.

## Designs

Click the hand icon in the menu bar. The small screen in the menu shows your card in its place. Point at a design to see it there, and click the design to use it. Click the small screen to show a sample card on your real screen.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/menu-dark.webp">
  <img src="docs/menu-light.webp" width="380" alt="The menu: a small screen with the card at the notch, three positions, ten designs and five switches">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/themes-dark.png">
  <img src="docs/themes-light.png" alt="The ten AgentDock designs: Folder, Aurora, Liquid, Halo, Ticket, Glass, Line, Sentence, Island and Rail. Each one shows the same request to run npm test.">
</picture>

| Design | Look |
|---|---|
| **Folder** | A folder for the project. The projects that wait are the tabs behind it. |
| **Aurora** | Soft light in the color of the project. The light sinks as the time runs out. |
| **Liquid** | Apple's Liquid Glass in separate pieces, on macOS 26 or later. Before that, a blur. |
| **Halo** | A plain card with large text. Its bright edge is the countdown. |
| **Ticket** | A boarding pass. The seconds and the buttons are on the part that you tear off. |
| **Glass** | The material of the Dock, with two large halves to answer. |
| **Line** | One row. The details open above it when you point at it. |
| **Sentence** | Says what happens in one sentence. |
| **Island** | A small dark pill that opens into a card. |
| **Rail** | A column of projects. The mark of the visible project empties as the time runs out. |

In the app, Glass and Liquid also show the blurred desktop behind them.

## Position

Click the hand icon in the menu bar and select one of the three positions.

- **Beside the Dock** (the default): beside the Dock when there is space, and above the Dock when there is not.
- **Bottom Center**: always in the center, above the Dock.
- **Notch**: the notch grows until it holds the card. The top stays black and the color of the design fades in below it, so the two are one shape. A light in the color of the project runs along the edge. After your answer, the card goes back into the notch. Each design is dark there. On a screen without a notch, the app draws one.

## Finished answers

This option is off at first. When it is on, a card shows a short summary of each finished answer for 20 seconds. Scroll down in the card to read the full answer. At the Dock, first move the mouse onto the card to open it. The card stays open while the mouse is on it. The summary is the "TL;DR" of the answer if it has one, or its first paragraph, so the app sends nothing to a model. A green check and the words "Claude finished" show that it is not a request. At the notch, the light along the edge is green too, and the icon in the menu bar is a check until the card closes. Click the icon, the card or **Open session** to go to the session. A request that waits for your answer always comes first.

1. Click the hand icon in the menu bar and turn on **Show when Claude finishes**.
2. Add this part to `hooks` in your [Claude Code user settings](https://code.claude.com/docs/en/settings), after the `PermissionRequest` part from the installation:

```json
"Stop": [
  {
    "hooks": [
      {
        "type": "command",
        "command": "\"$HOME/Library/Application Support/AgentDock/agentdock-hook\"",
        "timeout": 10
      }
    ]
  }
]
```

| Session in | A click opens |
|---|---|
| Claude desktop app | The session |
| iTerm | The iTerm session |
| Terminal | The tab. macOS asks one time if AgentDock can control Terminal. |
| Rex | The pane. macOS asks one time if AgentDock can control Rex. |
| VS Code | The window of the folder |
| Other apps | The app |

The link into the Claude desktop app is not documented. If it changes, the click only brings the app to the front.

## Install

1. [Download AgentDock.dmg](https://github.com/gitSambhal/agentdock/releases/latest/download/AgentDock.dmg), open it, and drag AgentDock to Applications. It works on macOS 15 or later, on Apple silicon and Intel. Or use Homebrew:

   ```bash
   brew install --cask gitSambhal/tap/agentdock
   ```

2. Open AgentDock. Apple did not notarize it, so macOS blocks the first start. In System Settings, open Privacy & Security and click **Open Anyway**. If you used Homebrew, macOS does not block it, because the cask removes the quarantine flag.
3. Add this hook to your [Claude Code user settings](https://code.claude.com/docs/en/settings). If the file already has `hooks`, add only the `PermissionRequest` part to it. Keep the 600 second timeout, because the hook must stop after the app does.

```json
{
  "hooks": {
    "PermissionRequest": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "\"$HOME/Library/Application Support/AgentDock/agentdock-hook\"",
            "timeout": 600
          }
        ]
      }
    ]
  }
}
```

To check your installation, [test each card with a prompt](https://gitsambhal.github.io/agentdock/test.html).

To build it yourself, run `./build.sh install`. You need Xcode. `scripts/package.sh` makes the DMG.

## Remove

1. Remove the `agentdock-hook` entry from your Claude Code user settings.
2. Turn off "Start at login" in the menu of the hand icon, then quit AgentDock.
3. Delete `AgentDock.app` from your Applications folder, and delete `~/Library/Application Support/AgentDock`. If you used Homebrew, run `brew uninstall --zap --cask agentdock` instead.

## How it works

At its start, the app copies `agentdock-hook` to `~/Library/Application Support/AgentDock`. Claude Code runs it for each `PermissionRequest` event. The hook sends the request to the app through a Unix socket that only your user can open, and prints the answer.

Run the tests with `swift test`.

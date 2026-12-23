# Suhail Akhtar's AgentDock

Made by [Suhail Akhtar](https://github.com/gitSambhal). [Try the live demo](https://gitsambhal.github.io/agentdock/).

A small card at the macOS Dock that shows Claude Code permission requests and questions. Click Allow or Deny, or click an answer.

![Two AgentDock cards. The first asks to run npm test in the harbor project. The second asks which database to use.](docs/cards.png)

- The colored tab shows the project. Tabs behind it show other projects that wait, and a click on one shows its request.
- The card also shows the folder, the Git branch, the session title and the app.
- The line under the tab gets shorter as the time runs out.
- Point at the card to see the full command or change.
- The card shows beside the Dock when there is space, and above the Dock when there is not.
- AgentDock never answers for you. After 60 seconds without an answer, or when the app is paused or closed, only the normal Claude Code prompt remains.
- Multiple-choice questions show one button for each option. You can also type your own answer. The card takes the keyboard only while you type in it.
- For questions, the 60 seconds start again when you click, type or point at the card. The limit for one request is about 10 minutes.
- Plans (`ExitPlanMode`) and questions with previews stay in the agent session.
- It works in the terminal and in the Code tab of the Claude desktop app. In auto mode, cards are rare, because Claude Code asks for few permissions. Questions still show.

## Install

1. [Download AgentDock.dmg](https://github.com/gitSambhal/agentdock/releases/latest/download/AgentDock.dmg), open it, and drag AgentDock to Applications. It works on macOS 15 or later, on Apple silicon and Intel.
2. Open AgentDock. Apple did not notarize it, so macOS blocks the first start. In System Settings, open Privacy & Security and click **Open Anyway**.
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

To build it yourself, run `./build.sh install`. You need Xcode. `scripts/package.sh` makes the DMG.

## Remove

1. Remove the `agentdock-hook` entry from your Claude Code user settings.
2. Turn off "Start at Login" in the menu bar icon, then quit AgentDock.
3. Delete `AgentDock.app` from your Applications folder, and delete `~/Library/Application Support/AgentDock`.

## How it works

At its start, the app copies `agentdock-hook` to `~/Library/Application Support/AgentDock`. Claude Code runs it for each `PermissionRequest` event. The hook sends the request to the app through a Unix socket that only your user can open, and prints the answer.

Run the tests with `swift test`.

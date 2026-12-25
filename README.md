# Usage Ring

A free macOS widget and menu bar app that shows how much of your Claude session and weekly limits you have left.

> Unofficial. Not made, endorsed or supported by Anthropic. Claude is a trademark of Anthropic.

- Small and medium desktop widgets with the percentage left and the reset time
- Menu bar number for whichever limit will run out first
- Refreshes every 5, 10, 15 or 30 minutes

## Requirements

- macOS 14 or later
- A paid Claude plan with usage limits
- [Claude Code](https://code.claude.com/docs/en/setup). The Claude desktop app alone is not enough, but Usage Ring can install Claude Code for you.

## Install

1. Download `UsageRing.zip` from [Releases](https://github.com/razvy2010/usage-ring/releases/latest) and unzip it.
2. Move **UsageRing** to your Applications folder and open it.
3. macOS blocks the first launch because the app is not notarized by Apple. Go to **System Settings > Privacy & Security** and click **Open Anyway**. If you would rather not, build it from source.
4. Answer whether Claude Code is installed, then sign in through your browser if asked.
5. Right-click the desktop, choose **Edit Widgets** and search for **Usage Ring**.

The widget updates only while the app is running. The app turns on **Open at login** after its first successful reading; you can turn it off in the menu.

## Privacy

Usage Ring runs Claude Code's own `/usage` command and reads the text it prints. You sign in with Claude Code, on Anthropic's page. The app does not read your password or token, and has no analytics or server of its own. The latest percentages are saved in `~/Library/Application Support/UsageRing`.

## Known limits

- The text of `/usage` can change with a Claude Code update, which may break the readings until Usage Ring is updated.
- Numbers can be a few minutes old.

## Build from source

Open `UsageRing.xcodeproj` in Xcode 16 or later and press Run, or run:

```
bash build.sh
```

The script builds the app, installs it in Applications and creates `UsageRing.zip`.

## License

[MIT](LICENSE)

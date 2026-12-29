# RelayShelf · 交接台

[简体中文](README.md) · [Download](https://github.com/terrence1101-sudo/RelayShelf/releases/latest) · [Issues](https://github.com/terrence1101-sudo/RelayShelf/issues) · [Contribute](CONTRIBUTING.md)

A native macOS app for picking up a project after time away. Link your existing notes, status files and deliverables. See the changes since you last looked, check who owns the next step and open the originals. The interface is currently in Simplified Chinese.

> **[Help improve RelayShelf](https://github.com/terrence1101-sudo/RelayShelf/discussions/4)** · Try a [three-minute usability test](https://github.com/terrence1101-sudo/RelayShelf/issues/3) without writing code, help with [VoiceOver](https://github.com/terrence1101-sudo/RelayShelf/issues/1) or work on the [English interface](https://github.com/terrence1101-sudo/RelayShelf/issues/2). First-time contributors are welcome to ask for guidance.

![A three-pane project inbox showing a fictional bookshop and its proofing notes](Docs/preview.png)

## Try it

Requires macOS 14 or later. The [universal ZIP](https://github.com/terrence1101-sudo/RelayShelf/releases/latest) includes arm64 and x86_64. Extract it and move `RelayShelf.app` to Applications. This build is ad-hoc signed and has no Apple Developer ID signature or notarization. If macOS blocks it, review and build the source locally. Keep system protections enabled.

1. Use **试用示例** in the bottom left to explore a temporary demo. Select **变化** to compare records. **回到我的工作区** returns to your own projects.
2. Copy [the sample files](Examples) to a temporary folder and drop both copies into the window. Save with **保存**. Mark the record as read with **标为已读**.
3. Edit `active_version` in the copy of `status.json`, then refresh with **⌘R**. Compare it with the recorded platform version. Choose **查看原件** to open the original.
4. Use **⌘F** to search current records, **⌘N** to add a project and **⌘E** to edit one. **⇧⌘C** previews a single handoff. **⇧⌘B** prepares a brief for the filtered list. Review the text before copying.

![Field-level comparison in dark mode](Docs/changes.png)

## Local data

- Markdown, plain text and logs use the first or last substantive line. JSON supports selected scalar fields and nested keys such as `progress.total`. The limit is 2 MiB per parsed file. Other formats use file metadata by default.
- One wildcard in a path component, such as `~/Documents/Journal/week-*.md`, selects the most recently modified match. There is no recursive scan.
- The app checks on launch, manual refresh and return to the foreground after 20 seconds. Archived projects pause. Dates use Beijing time. No scheduled agent, accounts, analytics or network client.
- Each project keeps up to twelve change snapshots plus its last read baseline. Text files use SHA-256 over all bytes, even if only selected fields are displayed. File metadata alone cannot establish content equality.
- The local JSON workspace and its previous save live in `~/Library/Application Support/RelayShelf/`. They can contain sensitive excerpts, notes, names, paths and optional conversation IDs. Keep them private. File opening, external app links, clipboard sharing and synced folders follow your system settings.

## Build

On macOS with Swift 6 and an Apple SDK targeting macOS 14, clone this repository, then run the commands below. There are no third-party package dependencies.

```sh
swift test
swift run RelayShelf
./Scripts/build.sh
```

The script builds a universal app, verifies the local signature and creates a ZIP and `SHA256SUMS.txt` under `dist/`. To check a download, place both release files in one directory and run `shasum -a 256 -c SHA256SUMS.txt` there.

[Contributions](CONTRIBUTING.md) in English or Chinese are welcome. Please reproduce issues with fictional records. See the [privacy notes](SECURITY.md) and [MIT license](LICENSE).

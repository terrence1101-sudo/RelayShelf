# RelayShelf · Pick up a project where you left off

**[Download for Mac](https://github.com/terrence1101-sudo/RelayShelf/releases/latest)** · [Try the three-minute demo](https://github.com/terrence1101-sudo/RelayShelf/issues/3) · [Contribute](CONTRIBUTING.md) · [Issues](https://github.com/terrence1101-sudo/RelayShelf/issues) · [简体中文](README.md)

What changed since you last opened the project? Drop in your notes and status files, compare versions, see which decisions need you and open the original documents. An [optional GitHub inbox](#optional-github-inbox) brings issue replies and pull requests into the same window.

> **Start with a fictional bookshop.** Choose **试用示例**, select **沿河书店**, then open **变化** to compare two proofs. [Tell us which step was hard to find](https://github.com/terrence1101-sudo/RelayShelf/issues/3). No account or personal files are needed for the demo. The interface is in Simplified Chinese.

![A three-pane project inbox showing a fictional bookshop and its proofing notes](Docs/preview.png)

## Try it

Requires macOS 14 or later. The [universal ZIP](https://github.com/terrence1101-sudo/RelayShelf/releases/latest) includes arm64 and x86_64. Extract it and move `RelayShelf.app` to Applications. This build is ad-hoc signed and has no Apple Developer ID signature or notarization. If macOS blocks it, review and build the source locally. Keep system protections enabled.

1. Use **试用示例** in the bottom left to explore a temporary demo. Select **变化** to compare records. **回到我的工作区** returns to your own projects.
2. Copy [the sample files](Examples) to a temporary folder and drop both copies into the window. Save with **保存**. Mark the record as read with **标为已读**.
3. Edit `active_version` in the copy of `status.json`, then refresh with **⌘R**. Compare it with the recorded platform version. Choose **查看原件** to open the original.
4. Use **⌘F** to search current records, **⌘N** to add a project and **⌘E** to edit one. **⇧⌘C** previews a single handoff. **⇧⌘B** prepares a brief for the filtered list. Review the text before copying.

![Field-level comparison in dark mode](Docs/changes.png)

## Optional GitHub inbox

![Fictional issue with a volunteer, a formal assignment and subsequent replies](Docs/github.png)

The local project view works offline. For GitHub, install [GitHub CLI](https://cli.github.com/) and sign in using `gh auth login --hostname github.com`. In your own workspace press **⇧⌘G**, select **连接 GitHub**, enter one public repository and optionally a single pull request URL from another public repository. Save with **保存**. Use **GitHub → 试发本地提醒** to test macOS notifications.

- The first sync is silent. Other people's assignments, issue comments, discussions, replies, PRs, reviews, inline comments and new commits appear in the inbox. A volunteer's comment is a hint. The assignees field shows formal assignments. Click **回复** under a message, or **⇧⌘R** to add a top-level reply. Press **⌘Return** to preview the exact content. Only **确认公开发送** posts it publicly.
- To assign an open issue, choose **指派给** below a comment. Use **⇧⌘A** to select a commenter or enter a username. From a discussion, choose an open issue first. **确认指派** adds one person without replacing existing assignees.
- Sync runs only while the window is open. The minimum interval is 60 seconds or the longer interval returned by GitHub. Requests back off on errors. Closing the window stops sync. The pause control keeps the local cache.
- This is a recent-activity view. Only the latest 36 issues, 18 pull requests, 12 discussions and 20 default-branch commits are fetched, with bounded timelines and excerpts. Large bursts and long offline periods can leave gaps. Keep your GitHub notification channels enabled.
- Background sync only reads. Posting a reply or adding an assignee requires separate confirmation and sufficient GitHub permissions. The app never changes subscriptions or marks GitHub threads read. Local read markers, account name, public excerpts and timing are stored in `github.json` and `github-refresh.json` alongside the workspace. Authentication stays with the CLI.

## Local data

- Markdown, plain text and logs use the first or last substantive line. JSON supports selected scalar fields and nested keys such as `progress.total`. The limit is 2 MiB per parsed file. Other formats use file metadata by default.
- One wildcard in a path component, such as `~/Documents/Journal/week-*.md`, selects the most recently modified match. There is no recursive scan.
- The app checks on launch, manual refresh and return to the foreground after 20 seconds. Archived projects pause. Dates use Beijing time. No background service or analytics. Only the opt-in GitHub inbox needs network access and a signed-in CLI. If a write response is lost, check the original thread before trying again. The app does not automatically retry writes.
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

[Ask a question](https://github.com/terrence1101-sudo/RelayShelf/discussions/4) · [Improve VoiceOver](https://github.com/terrence1101-sudo/RelayShelf/issues/1) · [Help translate the interface](https://github.com/terrence1101-sudo/RelayShelf/issues/2)

[Contributions](CONTRIBUTING.md) in English or Chinese are welcome. Please reproduce issues with fictional records. See the [privacy notes](SECURITY.md) and [MIT license](LICENSE).

---

**More from the same developer**

- [ShotFinder](https://github.com/terrence1101-sudo/ShotFinder/blob/main/README.en.md) finds a shot from a line of dialogue on your Mac.
- [Meridian Epoch](https://github.com/terrence1101-sudo/meridian-epoch-community/blob/main/README.en.md#try-a-five-season-chapter) lets you play through five seasons of a strategy game on GitHub.

# 参与开发 · Contributing

中文和英文都可以。欢迎先用 [示例资料](Examples) 复现问题，再提交 [Issue](https://github.com/terrence1101-sudo/RelayShelf/issues/new/choose) 或从自己的 Fork 提交 Pull Request。讨论区里请用虚构数据。

Contributions in English and Chinese are welcome. Reproduce issues with the [fictional examples](Examples). Check [open issues](https://github.com/terrence1101-sudo/RelayShelf/issues) first to avoid duplicating work.

## Starter tasks

| 想参与的部分 / Interest | 第一步 / First step |
| --- | --- |
| [试用反馈 / Usability test](https://github.com/terrence1101-sudo/RelayShelf/issues/3) | 只用内置示例，在任务下写出最难找到的一步。Try the demo and comment on where you hesitated. No code required. |
| [无障碍 / VoiceOver](https://github.com/terrence1101-sudo/RelayShelf/issues/1) | 选一行项目，检查朗读的选中和未读状态。Test the selected and unread states of a single project row. |
| [英文界面 / English interface](https://github.com/terrence1101-sudo/RelayShelf/issues/2) | 先认领一个界面区域，再讨论资源加载。Start with a menu or a window and describe how localization resources will load. |

**第一次参与开源**　可以在[招募讨论](https://github.com/terrence1101-sudo/RelayShelf/discussions/4)里说说想试哪一项。维护者愿意帮助你找到对应文件、缩小第一份改动的范围，并审阅你的提交。试用任务欢迎多人分别反馈。开发前先看任务里的留言，说清打算改哪一部分，避免重复。

**New to open source?** Ask for a starting point in [the welcome discussion](https://github.com/terrence1101-sudo/RelayShelf/discussions/4). The maintainer can help locate the relevant files, narrow the first change and review your work. Multiple usability reports are welcome. For development tasks, check existing comments and describe your intended scope before starting.

For another idea, open a [feature request](https://github.com/terrence1101-sudo/RelayShelf/issues/new/choose) and explain the problem you want to solve.

## Build and test

Use macOS, Swift 6 and an Apple SDK with a macOS 14 deployment target. The package uses Apple frameworks only.

```sh
swift test
swift run RelayShelf
./Scripts/build.sh
```

- `Sources/RelayCore` contains the models, local reader, comparison logic, briefing text and workspace storage.
- `Sources/RelayShelf` contains the SwiftUI views, app state, example projects and AppKit integration.
- `Tests/RelayCoreTests` covers the reader, privacy defaults, version comparisons and safe persistence. `Tests/RelayShelfTests` exercises store transitions with isolated temporary files.
- GitHub is optional. Use the synthetic GraphQL data in `Tests/RelayCoreTests/GitHubTests.swift` and the injected reader and alert spies in `Tests/RelayShelfTests/GitHubCenterTests.swift`. Use `Tests/RelayCoreTests/GitHubPostingTests.swift` for write fixtures. Keep the background reader independent of the confirmed writer. Tests must work without an account, without network calls and without posting to a live project.
- `Scripts/artwork.sh` regenerates screenshots and icons from the built-in demo in a logged-in Mac session. Inspect the results. UI changes do not need to regenerate artwork unless the examples change.
- `Scripts/build.sh` creates a universal archive with an ad-hoc signature. It does not upload anything.

## Pull requests

1. Fork this repository and create a short-lived branch. Keep each change focused.
2. Include a regression test for changed behavior. Use temporary folders for fixture data. Run `swift test` and describe manual UI checks if applicable.
3. Check both light and dark appearances and a 990 × 646 window when changing layout. Use the in-app demo if you include screenshots.
4. Keep source documents read-only, copying explicit and local history bounded. Explain schema changes and how existing records will migrate.
5. Review `git diff --cached` before publishing. Exclude workspace files, personal paths, tokens, account data, build outputs and real conversation IDs.
6. Open a pull request against `main`. State the problem, scope, verification and remaining limitations. Work submitted for inclusion is under the [MIT license](LICENSE).

首次参与可从一个界面标签、一条测试或一段文档说明做起。请说明实际验证过哪些情况，无法验证的部分直接注明。提案和修复在合并前接受审阅。

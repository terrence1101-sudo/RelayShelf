# 参与开发 · Contributing

中文和英文都可以。欢迎先用 [示例资料](Examples) 复现问题，再提交 [Issue](https://github.com/terrence1101-sudo/RelayShelf/issues/new/choose) 或从自己的 Fork 提交 Pull Request。讨论区里请用虚构数据。

Contributions in English and Chinese are welcome. Reproduce issues with the [fictional examples](Examples). Check [open issues](https://github.com/terrence1101-sudo/RelayShelf/issues) first to avoid duplicating work.

## Starter tasks

- **英文界面 / English interface** — Move user-visible labels and help text to localized resources. Keep existing Chinese labels and storage keys stable. Check the smallest supported window and both color schemes.
- **键盘与 VoiceOver / Keyboard and VoiceOver** — Make the selected project, unread marker and active comparison tab easy to identify without color. Include a short test sequence using the built-in demo.
- **时间显示 / Time zone display** — Offer an optional local time zone while keeping Beijing time as the default. Cover calendar boundaries, date-only follow-ups and daylight saving transitions with tests.

These are starting points. Suggest alternatives in an issue and explain the user problem before proposing a larger change.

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

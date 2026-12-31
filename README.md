# 交接台 · RelayShelf

**[下载 Mac 版](https://github.com/terrence1101-sudo/RelayShelf/releases/latest)**　·　[三分钟试用](https://github.com/terrence1101-sudo/RelayShelf/issues/3)　·　[参与开发](https://github.com/terrence1101-sudo/RelayShelf/blob/main/CONTRIBUTING.md)　·　[报告问题](https://github.com/terrence1101-sudo/RelayShelf/issues/new/choose)　·　[English](https://github.com/terrence1101-sudo/RelayShelf/blob/main/README.en.md)

**几天没碰的项目，今天该从哪里接手？** 把进度文件拖进交接台，在 Mac 上对照上次已读的版本，找出谁在跟进、哪些事等你决定，再点开原件。也可以按需接入 [GitHub 收件箱](#跟进-github-协作)，集中查看议题和 PR 的新回复。

> **先用虚构项目试一次。** 在「试用示例」里打开「沿河书店」，对照两版校样，看看你能否找到待决定的事。把最难找的那一步[写在这里](https://github.com/terrence1101-sudo/RelayShelf/issues/3)。无需登录 GitHub 即可用本地示例。

![浅色界面，左侧按待决定和工作组筛选，中间为项目列表，右侧显示下一步及原件](https://raw.githubusercontent.com/terrence1101-sudo/RelayShelf/main/Docs/preview.png)

*截图使用应用内的虚构示例。适用于 macOS 14 及以上，界面为简体中文。*

## 第一次使用

1. 下载 [最新发行版](https://github.com/terrence1101-sudo/RelayShelf/releases/latest) 的 `macOS-universal.zip` 压缩包，解压后将 `RelayShelf.app` 放进「应用程序」。也可以在下方从源码构建。
2. 打开「交接台」，点左下方「试用示例」，选「沿河书店」，在「变化」里看两版校样的区别。退出示例后，这里的操作会丢弃。
3. 回到自己的工作区。将一份进度文件拖进窗口，或按 **⌘N** 新建。可为同一项目关联多份资料，把最重要的记录排在前面。
4. 标为已读，改动一份自己的测试记录，按 **⌘R**。打开「变化」查看更新，点「查看原件」回到文件。
5. **⇧⌘C** 预览单项交接单。选中「待我决定」或搜索一组项目，按 **⇧⌘B** 生成该列表的简报。两种文本都可以在复制前手动修改。

发行包包含 Apple 芯片和 Intel 两种架构，采用本地临时签名，未使用 Apple Developer ID 签名，未经 Apple 公证。macOS 可能会拦截下载版。可先审阅代码，再按下方步骤本地构建，无需关闭系统安全功能。

### 用示例文件试一次

把 [Examples](https://github.com/terrence1101-sudo/RelayShelf/tree/main/Examples) 中的 `status.json` 和 `notes.md` **复制到自己的临时目录**，将这两份副本一起拖进交接台。保存并标为已读后，把 `active_version` 从 `R3.2` 改为 `R3.3`，保留 `platform_version`，刷新。概览会提醒你核对两个版本，变化页会列出具体字段。将 `needs_decision` 改为 `false`，可以取消来自这份记录的待决定标记。

![深色界面，展示从上次已读到当前状态的逐项差异](https://raw.githubusercontent.com/terrence1101-sudo/RelayShelf/main/Docs/changes.png)

## 能跟进什么

| 资料 | 读取方式 |
| --- | --- |
| Markdown、TXT、LOG | 默认选最后一条有效文本行，可改看开头。跳过常见标题和表格行 |
| JSON 对象 | 自动提取状态、版本和下一步，也可用英文逗号指定最多 12 个字段，支持 `progress.total` 等逐层取值 |
| PDF、EPUB、音视频、其他格式及文件夹 | 默认只记录名称、修改时间及大小或类型，不提取正文 |
| 每次另存的记录 | 如 `~/Documents/Journal/week-*.md`，用一个带前缀或后缀的星号匹配，按目标文件的修改时间选最新一份 |

- **查版本**　用 ⌘F 按名称、分组、跟进人、版本、路径或当前摘要搜索。多个词用空格分隔。⌘↑ 和 ⌘↓ 切换项目，⌘E 编辑。
- **查进度**　启动、前台激活或手动刷新时读取资料。回到前台距上次核对不足 20 秒会跳过。归档会暂停读取。本地项目的刷新方式与可选的 GitHub 收件箱相互独立。
- **查待办**　手选「待决定」，或 JSON 中 `needs_decision`、`author_review_pending`、`待确认` 为布尔值 `true`。标为已读只改变本机标记。复查日期按北京时间显示，筛选包括过期的未办结项目。
- **查变化**　每个项目保留最近 12 次有变更的摘要和上次已读基准。文本和 JSON 按原始字节计算 SHA-256。未选字段或空白变化也能产生更新。仅看文件信息的资料靠修改时间与大小判断，无法证明内容相同。

## 跟进 GitHub 协作

![虚构的 GitHub 收件箱，左侧显示未读数，中间按任务与修改筛选，右侧显示认领意向和正式指派](https://raw.githubusercontent.com/terrence1101-sudo/RelayShelf/main/Docs/github.png)

1. 使用本地项目无需账号。要接入 GitHub，先安装 [GitHub CLI](https://cli.github.com/)，在终端运行 `gh auth login --hostname github.com` 登录。
2. 在自己的工作区按 **⇧⌘G**，点「连接 GitHub」。填写一个公开仓库，也可以附加一个其他公开仓库的修改请求链接。点击保存。
3. 第一次只载入历史。之后有他人认领任务、评论、回复、提交修改或审查代码时，侧栏和程序坞显示未读数。允许 macOS 通知后，可在「GitHub」菜单点「试发本地提醒」。
4. 点留言下方的「回复」或按 **⇧⌘R** 给当前条目留言。写好后按 **⌘↩** 预览，核对账号、仓库、原留言和文字，点「确认公开发送」。
5. 认领人留言后，点「指派给 @用户名」。也可按 **⇧⌘A** 为当前任务选择留言者或输入 GitHub 用户名。核对后点「确认指派」，保留原有负责人。在招募讨论中指派时需先选一项开放任务。

自动核对只读取动态。「标为已读」只影响交接台。每次公开回复和添加负责人都由你单独确认。GitHub 的账号与仓库权限决定能否提交。

窗口打开期间按 GitHub 返回的间隔核对，每次至少相隔 60 秒，关闭即停。离线、睡眠、网络耗时和限流会影响送达。仅显示近期动态，详见[范围与排查](https://github.com/terrence1101-sudo/RelayShelf/blob/main/Docs/Guide.md#github-收件箱)。

## 资料边界

本地项目无需联网。只有启用 GitHub 收件箱时，程序才通过本机 gh 查询 GitHub。没有遥测，不读取或保存令牌，不自动上传项目资料或代发留言，不改变 GitHub 的订阅或已读状态。你确认的回复将公开，指派也可能通知对方。点击文件或可选的 Codex 会话跳转时，macOS 会调用相应应用。系统剪贴板、文件同步和其他应用可能有各自的共享设置。

本地工作区是明文文件，位置为 `~/Library/Application Support/RelayShelf/workspace.json`。它可能包含路径、摘要、跟进人、备注、会话编号和历史。相邻的 `workspace.json.bak` 保留上一次保存内容。可选收件箱把账号名、仓库、近期动态摘要和未读标记保存在 `github.json`，将计时与变化标记保存在 `github-refresh.json`。请勿公开这些文件。预览默认不附加资料路径，常见敏感格式会尝试遮挡，**复制前仍需逐字检查**。

只解析本机普通文件，文本和 JSON 上限为 2 MiB。路径选择、字段映射、备份恢复和限制见 [使用指南](https://github.com/terrence1101-sudo/RelayShelf/blob/main/Docs/Guide.md)。

## 从源码构建

需要 Mac、Swift 6 和支持 macOS 14 目标的 Apple 开发工具。无第三方包依赖。

```sh
git clone https://github.com/terrence1101-sudo/RelayShelf.git
cd RelayShelf
swift test
swift run RelayShelf
```

构建通用应用并验证归档可运行 `./Scripts/build.sh`，成品位于 `dist/`。核对发布页下载的两个文件时，在同一目录运行 `shasum -a 256 -c SHA256SUMS.txt`。

## 一起改进

[在讨论区提问](https://github.com/terrence1101-sudo/RelayShelf/discussions/4) · [改善 VoiceOver 朗读](https://github.com/terrence1101-sudo/RelayShelf/issues/1) · [加入英文界面](https://github.com/terrence1101-sudo/RelayShelf/issues/2)

欢迎中文或英文反馈。可以从 [新手任务](https://github.com/terrence1101-sudo/RelayShelf/blob/main/CONTRIBUTING.md#starter-tasks) 中选一项，或 [提出自己的想法](https://github.com/terrence1101-sudo/RelayShelf/issues/new/choose)。请使用虚构示例复现问题。设计和提交流程见 [贡献指南](https://github.com/terrence1101-sudo/RelayShelf/blob/main/CONTRIBUTING.md)。

[MIT 许可证](https://github.com/terrence1101-sudo/RelayShelf/blob/main/LICENSE) · [隐私与安全](https://github.com/terrence1101-sudo/RelayShelf/blob/main/SECURITY.md)

---

**同一作者的其他项目**

- [镜头找片](https://github.com/terrence1101-sudo/ShotFinder#一分钟试用)用一句台词找回原片。
- [经纬纪元](https://github.com/terrence1101-sudo/meridian-epoch-community/blob/main/play/CHN-build.md)让你在浏览器里挑战五季筑城。

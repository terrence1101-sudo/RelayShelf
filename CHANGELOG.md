# 版本记录 · Changelog

## 0.3.0

- 在任务、修改请求、讨论和代码审查对话内回复。预览显示公开内容、账号和目标，逐次确认。
- 从认领留言直接添加任务负责人，支持从讨论选任务、从任务选留言人或输入用户名。保留已有负责人。
- 核对登录账号、原帖和返回结果，阻止快速重复提交。连接中断时保留核对入口，不自动重试写入。
- 兼容 0.2.0 的本机收件箱。首次成功核对后补齐用户和审查对话编号。原有项目、未读记录和核对节奏保留。

Direct GitHub replies and additive issue assignments with preview, per-action confirmation, server receipt checks and offline tests. The background inbox remains read-only.

## 0.2.0

- 新增可选 GitHub 收件箱，跟进公开任务、认领、讨论、回复、修改请求、代码审查和提交。
- 区分认领意向和正式指派。支持按作者、编号和摘要搜索，从动态跳到原帖。
- 加入本机未读标记、程序坞角标、系统通知和测试提醒。首次仅导入，重启去重，多条动态合并提醒。
- 按 GitHub 的请求间隔核对，遇到限流延后，暂停或关闭即停。原本地项目数据格式不变。

Optional read-only GitHub inbox with local alerts while the window is open. Requires a signed-in GitHub CLI only for this feature. No workspace migration.

## 0.1.0

首个公开版本。支持 macOS 14 及以上的 Apple 芯片和 Intel Mac，界面为简体中文。

- 关联 Markdown、TXT、日志、JSON 和交付件，保留本机来源。
- 按分组、跟进人、版本、未读、待决定和复查日期查找项目。
- 比较上次已读与当前快照，提示版本不一致、资料异常和较新的进展。
- 预览单项交接单与筛选列表简报。默认不附资料路径。
- 提供隔离的虚构示例、使用指南和贡献入口。

Universal macOS build with a local ad-hoc signature. No Developer ID signature or Apple notarization. English setup and build instructions are in [README.en.md](README.en.md).

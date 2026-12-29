# 隐私与安全 · Privacy and security

交接台在本机保存明文工作区及上一份备份。不要把工作区、真实资料、真实截图、会话编号、密钥或完整运行日志发到公开 Issue。公开复现请使用 Examples 内的虚构文件。

- The app stores local project metadata, selected excerpts, file paths, optional conversation IDs, read markers and history under `~/Library/Application Support/RelayShelf/`. The previous save may retain data removed from the current workspace.
- Workspace files are plaintext. The app requests owner-only permissions for files it saves. Local device access, system backups, cloud file providers, clipboard sharing and external applications are outside its control.
- Only use workspaces and source paths that you trust. The reader can access files available to your user account. Do not run `--check` on a workspace supplied by a stranger.
- The app does not contain a network client or telemetry. Explicitly opening a file or conversation hands control to the operating system and the selected application.
- Sensitive-pattern filtering is best effort. Review every preview before copying it. Keep private materials out of issues, pull requests and screenshots.

For a suspected security problem, use **Security → Report a vulnerability** if GitHub offers it for this repository. Otherwise open a minimal issue asking for a private contact route without attaching confidential details. Include the affected version and platform only. Do not publish sensitive reproductions.

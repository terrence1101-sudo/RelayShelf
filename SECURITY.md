# 隐私与安全 · Privacy and security

交接台在本机保存明文工作区及上一份备份。不要把工作区、真实资料、真实截图、会话编号、密钥或完整运行日志发到公开 Issue。公开复现请使用 Examples 内的虚构文件。

- The app stores local project metadata, selected excerpts, file paths, optional conversation IDs, read markers and history under `~/Library/Application Support/RelayShelf/`. The previous save may retain data removed from the current workspace.
- Workspace files are plaintext. The app requests owner-only permissions for files it saves. Local device access, system backups, cloud file providers, clipboard sharing and external applications are outside its control.
- Only use workspaces and source paths that you trust. The reader can access files available to your user account. Do not run `--check` on a workspace supplied by a stranger.
- Local projects work offline. GitHub sync is opt-in and uses the installed GitHub CLI to make read-only API requests to github.com. Project paths, handoffs and file contents are never included in those requests. No telemetry, shell evaluation of remote content or credential storage is involved. Opening a file, conversation or GitHub link hands control to the operating system.
- Use a trusted `gh` installation in `/opt/homebrew/bin`, `/usr/local/bin` or `~/.local/bin`. The app validates the configured repository names, limits external links to the configured scope, rejects private results and treats excerpts as plain text. The CLI runs with its existing account permissions.
- The optional, plaintext `github.json` and `github-refresh.json` contain the configured scope, GitHub account name, public activity excerpts, event IDs, local read state and timing metadata. Keep them out of bug reports. Alert previews may display public comments on the lock screen. Control previews in macOS Notifications settings.
- To disconnect and clear this inbox, close RelayShelf and move only those two GitHub files out of the application support directory. Keep the workspace and its backup in place.
- Sensitive-pattern filtering is best effort. Review every preview before copying it. Keep private materials out of issues, pull requests and screenshots.

For a suspected security problem, use **Security → Report a vulnerability** if GitHub offers it for this repository. Otherwise open a minimal issue asking for a private contact route without attaching confidential details. Include the affected version and platform only. Do not publish sensitive reproductions.

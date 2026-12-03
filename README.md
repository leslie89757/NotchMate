# NotchMate

**One notch for everything your Mac is doing — including your AI coding agents.**

NotchMate turns the MacBook notch into a small control surface: media and calendar,
a file shelf, battery and system stats, a focus timer, clipboard history with on-device
AI, screenshot/recording tools, and live Claude Code / Codex sessions with approvals
you can answer without leaving the notch.

It is a merge of two GPL-3.0 projects, [boring.notch](https://github.com/TheBoredTeam/boring.notch)
and [Open Island](https://github.com/Octane0411/open-vibe-island), built on the
[FusionNotch](https://github.com/bibistellar/FusionNotch) merge. Running both upstreams
means two overlays fighting over the same strip of screen, so Open Island's agent
tracking is folded into boring.notch as one more tab.

Official website: **[mynotchs.com](https://www.mynotchs.com/)**

![NotchMate agents tab](website/assets/agents-2x.png)

## Features

### AI agents

- **Live session list** for Claude Code and Codex: which agent, which workspace, what it is doing.
- **Approvals in the notch.** When an agent asks for permission, the notch opens and you can
  Allow or Deny there instead of switching back to the terminal.
- **Task progress.** Todo lists written through `TodoWrite`, `TaskCreate` and `TaskUpdate`
  become a progress bar and current-task line in the Agents tab.
- **Closed-notch live activity.** While an agent is running, the collapsed notch shows the
  agent, its workspace and `completed/total · current task`.
- **Jump back to the terminal** running a session — the right window or tmux pane.
- **Dead sessions are culled** by watching the agent processes.
- **Attention and completion sounds**, each toggleable in Settings → Agents.
- **Token and cost estimates** per Claude Code session, read locally from its transcript.

### The rest of the notch

- Media controls, calendar, file shelf and HUDs from boring.notch.
- **Battery panel** in the style of Stats: live wattage in the header, power/current/voltage,
  health, cycles, temperature, adapter details and 3h/24h/7d history.
- **System tab**: CPU, memory, disk and network tiles with 3h/24h/7d sparklines.
- **Focus tab**: a pomodoro timer whose ring stays visible in the closed notch.
- **Next-meeting countdown** in the closed notch.
- **Bluetooth battery alerts** for connected devices.
- **Clipboard panel**: memory-only history (50 entries) plus Summarize / Translate / Polish /
  Explain actions powered by a local model.
- **Capture tab**: full-screen and region screenshots, screen recording, audio recording and
  OCR. Screenshots go to `~/Pictures/NotchMate`, recordings to `~/Movies/NotchMate`;
  shortcuts are configurable in Settings → Capture.

The clipboard AI is optional: it runs [MiniCPM5-1B](https://huggingface.co/openbmb/MiniCPM5-1B-GGUF)
(Apache-2.0) fully on-device. The 657 MB model is not committed to this repository — fetch it
with `scripts/fetch-model.sh`. Without it everything else still works; the AI actions report
that the model is missing.

## Requirements

- macOS 14 or newer.
- A Mac with a notch (the UI is built around the physical cutout).
- Xcode 16 or newer to build.

## Build

```sh
xcodebuild -project NotchMate.xcodeproj -scheme NotchMate \
  -configuration Release -destination 'platform=macOS' \
  -derivedDataPath build -skipMacroValidation \
  CODE_SIGN_IDENTITY="-" build
open build/Build/Products/Release/NotchMate.app
```

- `-skipMacroValidation` is needed because the bundled `LLM.swift` package uses Swift macros.
- `ENABLE_USER_SCRIPT_SANDBOXING` is deliberately off: the build phase that embeds the hook
  helper runs a nested `swift build` and cannot read `Vendor/` from inside the script sandbox.
- The app is not sandboxed. It needs a Unix socket in Application Support, process discovery
  and Apple Events for jump-to-terminal, none of which fit the App Sandbox.

For the optional clipboard model:

```sh
./scripts/fetch-model.sh
```

CI builds every push and launches the result to prove it survives startup
(`.github/workflows/ci.yml`).

## Hooks are the whole ballgame

**Without hooks the Agents panel stays empty.** Nothing writes to the bridge socket except
the agents' own hook processes.

The `OpenIslandHooks` helper is compiled by the *Embed OpenIslandHooks* build phase and
shipped inside `Contents/Helpers/`. On first launch it is installed into the agents' configs:

| Agent | Config file | Backup taken |
|---|---|---|
| Claude Code | `~/.claude/settings.json` | `settings.json.pre-notchmate.bak` |
| Codex | `~/.codex/hooks.json` | `hooks.json.pre-notchmate.bak` |

Installation **merges** into the existing config — other tools' hooks are left alone — and the
original file is backed up next to it first. You can turn either agent off in Settings → Agents.

Everything stays on the machine. The bridge is a Unix socket under
`~/Library/Application Support/OpenIsland`; there is no telemetry and no network service.

**Known limitation:** Claude Code does not fire the `PermissionRequest` hook for the
Agent/Task (sub-agent) tool, so those approvals never reach the notch. Bash / Edit / Write
work fine. This is upstream behaviour and cannot be fixed from here.

## Architecture

```
NotchMate.xcodeproj
├── boringNotch/                 upstream boring.notch, with integration seams
│   ├── enums/generic.swift          NotchViews gains agents / capture / system / focus
│   ├── components/Tabs/…            tab array gains the new entries
│   ├── ContentView.swift            tab switch + closed-notch live activity
│   ├── boringNotchApp.swift         starts the bridge; opens the notch on attention
│   └── components/Settings/…        settings panes for the new features
├── AgentsIsland/                agent session model, rows, approvals, settings
├── Capture/                     screenshots, recordings, OCR, region selection
├── boringNotch/managers/        system stats, focus timer, clipboard, battery, local model
└── Vendor/OpenIslandCore/       local SwiftPM package carved out of Open Island,
                                 plus the OpenIslandHooks CLI
```

Open Island's own notch window (`OverlayPanelController`, `NotchShape`, `IslandSurface` —
roughly 1,750 lines) is dropped entirely; it duplicated what boring.notch already does.

**The bridge loopback.** `BridgeServer` has no callback or delegate — it only broadcasts onto a
Unix socket. The host app connects back to *its own* socket as a `LocalBridgeClient` and sends
`registerClient(role: .observer)` to see anything. That loopback is the crux of the
integration; see `AgentSessionsModel.connect()`.

**Auto-update is disabled.** The upstream Sparkle feed would happily "upgrade" this build back
into stock boring.notch and remove the Agents tab, so no feed URL is configured.

## Credits & license

- [TheBoredTeam/boring.notch](https://github.com/TheBoredTeam/boring.notch) — GPL-3.0
- [Octane0411/open-vibe-island](https://github.com/Octane0411/open-vibe-island) — GPL-3.0
- [bibistellar/FusionNotch](https://github.com/bibistellar/FusionNotch) — the GPL-3.0 merge this
  project started from

NotchMate is a derivative work of all three and is released under the **GPL-3.0**; see
[LICENSE](LICENSE). Third-party components and their licenses are listed in
[THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES). The MiniCPM model is Apache-2.0 and is
downloaded separately, not bundled.

The Anthropic and OpenAI marks are used nominatively, to identify whose session a row belongs
to. They are their owners' trademarks; this project is not affiliated with or endorsed by
either.

---

## 中文说明

NotchMate 把 MacBook 刘海变成一个常驻控制面板：媒体、日历、文件暂存、电池与系统监控、
专注计时、剪贴板历史与本地 AI、截图录屏 OCR，以及 Claude Code / Codex 的实时会话与审批。

它基于两个 GPL-3.0 项目 [boring.notch](https://github.com/TheBoredTeam/boring.notch) 和
[Open Island](https://github.com/Octane0411/open-vibe-island)，并建立在
[FusionNotch](https://github.com/bibistellar/FusionNotch) 的合并成果之上。

官网：**[mynotchs.com](https://www.mynotchs.com/)**

**Agents 标签页**

- 实时列出正在运行的 Claude Code / Codex 会话
- agent 请求权限时自动弹开刘海，可直接 Allow / Deny
- `TodoWrite` / `TaskCreate` / `TaskUpdate` 的任务清单变成进度条和当前任务
- 会话运行时，收起的刘海显示 agent、工作区和 `已完成/总数 · 当前任务`
- 一键跳回对应终端窗口或 tmux 分屏
- 进程存活检测，自动剔除已结束的会话
- 提醒 / 完成提示音，可在设置中关闭

**其他功能**：媒体控制、日历、Shelf、HUD、电池详情与历史、系统监控、番茄钟、会议倒计时、
蓝牙电量提醒、剪贴板历史、截图 / 区域截图 / 录屏 / 录音 / OCR。

**构建**

```sh
xcodebuild -project NotchMate.xcodeproj -scheme NotchMate \
  -configuration Release -destination 'platform=macOS' \
  -derivedDataPath build -skipMacroValidation \
  CODE_SIGN_IDENTITY="-" build
open build/Build/Products/Release/NotchMate.app
```

需要 macOS 14+、带刘海的 Mac、Xcode 16+。

可选的本地剪贴板模型（MiniCPM5-1B，Apache-2.0，约 657 MB，不随仓库分发）：

```sh
./scripts/fetch-model.sh
```

**Hooks 是数据来源。** 没有 hook，Agents 面板就是空的。首次启动会把 `OpenIslandHooks`
合并写入 `~/.claude/settings.json` 和 `~/.codex/hooks.json`，不影响其他工具已有的 hook，
并先把原文件备份为 `.pre-notchmate.bak`。所有数据都在本机 Unix socket 上流转，无遥测、无
网络服务。

已知限制：Claude Code 不为 Agent（子任务）工具触发 `PermissionRequest` hook，那类审批不会
出现在刘海里；Bash / Edit / Write 正常。这是上游行为。

**许可证**：GPL-3.0，见 [LICENSE](LICENSE)。第三方组件许可见
[THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES)。

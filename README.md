<p align="center">
  <img src="assets/brand/utterleaf-app-icon.png" width="112" alt="UtterLeaf app icon">
</p>

<h1 align="center">UtterLeaf · 言叶</h1>

<p align="center">Speak naturally. Keep your words.</p>
<p align="center"><a href="#english">English</a> · <a href="#中文">中文</a></p>

## English

UtterLeaf is a personal macOS dictation app inspired by Typeless. Press **Fn**, speak, then press **Fn** again: Doubao transcribes your speech, DeepSeek tidies it up, and UtterLeaf inserts the result into the original input field.

Built with **SwiftUI, AppKit, AVAudioEngine and URLSession**, with no third-party runtime service. The current app interface is in Chinese; this README is bilingual.

### Personal iPhone app

A Flutter dictation app and native keyboard extension are being developed in [`mobile/`](mobile/README.md). This first iOS version excludes meetings and public distribution. Physical-device acceptance is tracked separately from simulator builds.

## Status

**Working personal development build — November 3, 2026.** macOS dictation is implemented, with ongoing reliability work. This repository does not provide a notarized release or a hosted API service. An initial meeting-transcription workflow is now implemented; a personal Flutter iOS dictation app and native keyboard are now implemented in [`mobile/`](mobile/README.md), with physical-device acceptance in progress.

The shared Swift suite contains **172 tests** (latest run: 167 passed, 5 desktop-only checks skipped), including native view rendering and a real synthetic WAV → M4A conversion. Short synthetic API checks and real microphone/insertion trials have been performed. Intermittent Codex target-capture failures remain under investigation; the latest capture retry needs further user testing. A full five-minute live recording has not yet been validated. Tests and successful builds do not establish compatibility with every input field.

### Features

- **Fn to start/stop; Esc to cancel** recording or pending processing. Esc-cancelled recording audio is retained locally for explicit transcription from History. Fn combinations pass through. UtterLeaf never presses Return or sends your message.
- **Up to five minutes per dictation.** The capsule shows a countdown during the last 30 seconds, then stops recording and processes the captured audio.
- **Three selectable Doubao ASR routes:** streaming with results after recording, live streaming, and file transcription. No route is preselected on a fresh install.
- **Optional DeepSeek Flash cleanup:** removes disfluencies, preserves meaning, converts spoken symbols, and favors digits in numbered English expressions such as `session one → session 1`. Transcript data is JSON-wrapped and treated as data, not executable instructions.
- **Recent dictation context (Mac):** optional, enabled by default with300characters, adjustable to500. Only the previous3confirmed dictations in the same app within5minutes are used. Context is passive JSON user data, separate from stable system instructions; Settings can disable or clear it. No chat-history scraping or retrospective edits.
- **Feishu-first meeting files:** imported audio, whole-session recordings and deferred cancelled recordings use the selected account's actual Minutes allowance before Doubao. Existing Doubao jobs resume unchanged. Login/network/uncertain-submission failures never trigger duplicate paid fallback. This personal website-session integration may need adaptation when the provider changes its client.
- **Shared contextual vocabulary** for names, preferred spellings and commonly confused terms, synchronized privately between Mac and iPhone, rather than unconditional replacement.
- **Guarded automatic insertion**, with an optional preview mode. If the target app, field or caret changes, the text is retained for recovery. Clipboard paste is used where appropriate; insertion is verified where the target exposes enough information.
- **Cross-device dictation history** with configurable text retention, plus usage counts, CNY cost estimates, and fixed UTC weekly / rolling 30-day budget indicators split into dictation, meeting spend and remaining allowance. Detailed provider/model filters remain in a separate sheet. Budgets are reminders, not usage limits or provider balances.
- **Dark mode by default**, light/system themes, a lightweight audio-reactive capsule, reduced-motion support and three bundled sound sets.

### Build and run

Requirements: **macOS 14+** and an Xcode/Swift toolchain supporting the package's **Swift tools 6.0** manifest. No Python service or Node runtime is needed to run the app.

```sh
git clone https://github.com/wyf-ACCEPT/utter-leaf.git
cd utter-leaf
./scripts/test.sh
./scripts/build-app.sh
open .local/UtterLeaf.app
```

The build script stages and signs the bundle, verifies it, then replaces the installed bundle by rename. Build artifacts and caches stay local and are ignored by Git. By default, other machines use ad-hoc signing. You can supply your own identity through `UTTERLEAF_SIGNING_IDENTITY`; the optional `.local/signing-identity` file is also ignored. Rebuilding with ad-hoc signing may require renewing macOS permission grants. Developer ID signing and notarization are not included.

### Personal setup

1. Open **模型与设置** (Models & Settings) → **API 凭证** and paste your own Doubao speech API key (from the Volcengine 豆包语音 console) and DeepSeek API key (from platform.deepseek.com). Each is saved to the macOS Keychain under service `network.utterleaf.personal`, with the variable name (`DOUBAO_API_KEY`, `DEEPSEEK_API_KEY`) as the account, and is never shown again. As a fallback the app also reads those variables from `~/.llm.env` (permissions `600`; read directly, shell exports not required). **No provider key is bundled with the app.** After an ad-hoc rebuild, macOS may ask once before the new build can read an existing Keychain item; use **授权读取** or paste the key again. Do not commit credentials.
2. In **模型与设置** (Models & Settings), select an ASR route and whether to enable cleanup.
3. Grant **Microphone** permission for recording and **Accessibility** permission for Fn handling and insertion.
4. Click your destination input field, press and release **Fn**, speak, then press and release **Fn** again. Keep the original field and caret unchanged while processing. Use **Esc** to cancel before insertion begins.

The file route preserves an experimentally verified `audio.data` submission path. This path is not explicitly listed in the referenced official file-ASR schema; use a streaming route if compatibility fails.

### Meetings (Phase 2 preview)

The **会议** page records microphone audio with optional system audio, supports pause/resume and local notes, and retains recordings on disk for playback or explicit deletion. Sessions are separate from five-minute dictation and currently cap at three hours. Optional live captions incur separate streaming calls; their speaker labels are provisional. When enabled, captions float at the center of the screen by default without taking keyboard focus. Drag any text or blank area to move it; the overlay also has Pause/Resume controls. Collapse it to a small restore bubble or hide/show it from the meeting page. Models & Settings offers 2/3/5 lines and background transparency (25% by default), keeping text opaque. Live transcripts scroll within a bounded viewport. Turn off the floating overlay in Models & Settings; without live captions the overlay shows recording status and elapsed time. Pausing shows a paused timer; ending the meeting hides it. The overlay adds no API call. After recording, whole-session ASR produces timestamped speaker turns, with independent cleaned transcript and Brief generation. Brief source numbers are hidden by default; a persistent toggle reveals the retained references and original editable draft without regeneration. Copy follows this visibility setting. A post-meeting next-step card guides original transcription → cleaned transcript → Brief, with explicit paid actions. Each content tab can copy or export its own UTF-8 TXT through the native save dialog; cleaned exports require complete cleanup.

Cloud voiceprint identities can be refreshed, enabled, renamed or soft-deleted. To enroll someone, open a meeting's raw transcript and choose **加入声纹** next to a speaker: UtterLeaf lists that speaker's longest clean runs (5–29 s), lets you preview and tick one or more, and registers each as its own voiceprint under the chosen name (the provider takes one clip per voiceprint; same-name voiceprints count as one person and are grouped in the roster). Each clip is staged in a private S3 bucket through a 15-minute presigned URL and deleted right after; configure `UTTERLEAF_AWS_ACCESS_KEY_ID`, `UTTERLEAF_AWS_SECRET_ACCESS_KEY`, `UTTERLEAF_VOICEPRINT_BUCKET` and `UTTERLEAF_VOICEPRINT_REGION` in `~/.llm.env` (use an IAM user limited to `voiceprint/*` put/get/delete). A user-provided signed URL still works as an advanced option. The provider retains voiceprint data, and its deletion API performs soft deletion, not physical erasure. Speech IDs within one meeting are never treated as persistent identities by themselves. See the [meeting implementation and validation limits](docs/6x26-meeting-implementation.md).

### Privacy and local data

**Local history does not mean offline transcription.** Audio is sent to the selected ASR API. When cleanup is enabled, text, active vocabulary and enabled bounded recent-dictation context are sent to DeepSeek. The app currently talks directly to providers using your personal credentials; it has no UtterLeaf backend. Private iCloud shares usage/budgets and, in a separate history snapshot, dictation text between your Mac and iPhone. Audio, meeting content and provider keys stay on their original device.

Streaming short-dictation audio stays in memory; file-mode audio is staged locally and removed after successful ASR, or kept for retry after failure; Esc-cancelled recordings are kept locally for deferred transcription/deletion. Meeting recordings are retained under the local `meetings/` directory until explicitly deleted. Dictation history and shared API usage are stored at:

```text
~/Library/Application Support/UtterLeaf/ledger.json
```

The directory/file permissions are `700`/`600`. By default, raw and final text remain until manually cleared; settings can retain only final text or usage. Clearing text keeps character counts and usage receipts. It does not erase provider-side records or system backups, and file permissions are not disk encryption.

Credentials, private recordings, history, build products and personal handoffs are excluded from Git. The tracked WAV files under `App/Sounds/` are original UI sounds, not user recordings.

### Usage and billing

- Estimates use the price snapshot attached to each call; CNY amounts display two decimal places (full precision is retained for calculation and sync). Configurable reference prices are not a promise of your account's actual tariff.
- End-to-end totals include **Doubao + DeepSeek**, with task-level audio duration deduplicated. Missing usage stays unknown rather than being treated as free.
- Optional official checks run every **20 minutes while the app is running**, with startup/wake catch-up and a manual action. They defer during dictation.
- **DeepSeek:** account balance snapshots are reference information, not itemized spend, and never overwrite dictation costs.
- **Doubao:** instance-scoped Volcengine bills require the billing `InstanceNo` values (up to 10, comma-separated) and personal read-only credentials, `UTTERLEAF_VOLC_ACCESS_KEY_ID` / `UTTERLEAF_VOLC_SECRET_ACCESS_KEY`, configured locally. Aggregate bills are not automatically allocated to individual calls. Other applications' spending must not be attributed to UtterLeaf.

### Roadmap

| Phase | Scope |
| --- | --- |
| 1 · macOS dictation | Improve the existing personal dictation, insertion and usage experience. |
| 2 · Meetings | Granola-like long-form meeting transcription, speakers, timestamps, edited transcripts, notes and briefs. |
| 3 · Personal iOS | Bring both everyday dictation and meeting transcription/notes to iOS. Mobile audio capture, input integration, personal credentials and platform constraints need separate validation. |
| Later · Slack | Configurable delivery of meeting transcripts and briefs, with explicit destinations and delivery status. |

Phase 3 currently excludes invitation codes, accounts, a shared backend and multi-user quotas. Private iCloud usage/budget sync is implemented; meeting-content sync remains deferred.

### Project guide

| Path | Purpose |
| --- | --- |
| `Sources/UtterLeaf/` | Native app, capture, providers, insertion and UI |
| `Sources/UtterLeafCore/` | Protocol, prompt, usage and recording policies |
| `Tests/UtterLeafCoreTests/` | Automated regression tests |
| `prompts/` | Preserved cleanup prompts and JSON-envelope guidance |
| `docs/` | [Product scope](docs/6x23-product-brief.md), [technical handoff](docs/6x23-technical-handoff.md) and implementation notes, primarily Chinese |
| `research/benchmark/` | Research scripts, aggregate metrics and synthetic regression fixtures; no private source recordings |
| `DESIGN.md` / `UX-CONTRACT.md` | Visual and interaction contracts |
| `App/ThirdPartyNotices/` | Third-party attribution |

The native waveform adapts ideas from the MIT-licensed [SpeechWaveAnimation](https://github.com/mvolpato/SpeechWaveAnimation), using SwiftUI Canvas without adding a package dependency. Its notice is bundled with the app. Contributors and coding agents should read [AGENTS.md](AGENTS.md); personal `.codex/` handoffs are local and are not part of a clone.

---

## 中文

UtterLeaf（言叶）是一款对标 Typeless 日常体验的 macOS 私人语音输入工具。按 **Fn** 开始口述，再按 **Fn** 结束：豆包负责转写，DeepSeek 整理表达，随后将文字输入到原来的输入框。

基于 **SwiftUI、AppKit、AVAudioEngine 和 URLSession**，运行 App 无需额外的 Python 服务或 Node 运行时。目前界面为中文。

### 当前状态

**截至 2026-11-03，已有可运行的个人开发版**，仍在打磨稳定性。本仓库尚不提供经过公证的正式安装包或托管 API 服务；会议转录首版已实现，自用 iOS 听写 App 与键盘也已实现；当前会议与连续上下文功能仍以 Mac 为主。

共享 Swift 测试共 **134 项**（最近一次：131 项通过，3 项桌面专用检查跳过），包含原生界面与合成 WAV → M4A 转换验证。已做短合成内容 API 检查和真实麦克风、回填试用。Codex 偶发目标捕获失败仍在排查，最新重试修补等待进一步试用；完整五分钟实录尚未验证。测试和构建通过不代表兼容所有输入框。

### 已有功能

- **Fn 开始/结束，Esc 取消**录音或尚未完成的处理；取消录音保存本机音频，可从历史记录选择转录或删除；Fn 组合键正常传递，不自动按回车或发送消息。
- **单次最长 5 分钟**，最后 30 秒在胶囊内倒计时，到时自动结束并继续处理。
- **三条可选豆包管线**：流式结束后返回、实时流式、文件转写；新安装不预选管线。
- **连续听写上下文（Mac）**：默认开启、最多300字符，可调至500或关闭/清除。仅参考同一 App 最近5分钟内、最多3次已输入/已复制听写，不读取聊天记录，不回改旧文字。上下文作为被动 JSON 数据发送，保持 system 指令前缀稳定。
- **会议文件优先飞书**：导入录音、整场会议录音与取消后的补转录优先当前账号的妙记额度；不足以完成整段才转豆包。已提交的豆包请求继续原任务，网络/登录/提交状态不明不触发重复收费回退。网页会话协议会随官网更新而变化。
- **可选 DeepSeek Flash 整理**：去除口吃与赘词、保留原意、转换口述符号、规范编号数字。输入使用 JSON 数据封装，不执行录音里的命令。
- **共享语境词汇表**：Mac 与 iPhone 通过私有 iCloud 同步专有名称、易错拼写及说明，不做无条件全文替换。
- **自动回填及可选预览**：核对原应用、输入框和光标；发生变化时保留稿件供恢复。必要时使用剪贴板粘贴，并在接口允许时读取确认结果。
- **本地历史与用量费用**：原始/最终稿保留策略、CNY 费用估算、供应商成本占比、固定 UTC 周预算与滚动 30 天预算。预算仅作提醒，不限制录音，也不是供应商余额。
- **默认深色**，支持浅色/跟随系统、轻量动态波形胶囊、减少动态效果和三组提示音。

### 构建与配置

需要 **macOS 14+** 和支持 **Swift tools 6.0** 清单的 Xcode/Swift 工具链。

```sh
git clone https://github.com/wyf-ACCEPT/utter-leaf.git
cd utter-leaf
./scripts/test.sh
./scripts/build-app.sh
open .local/UtterLeaf.app
```

构建脚本先暂存、签名并验证，再通过重命名替换 App。其他机器默认使用 ad-hoc 签名，也可用 `UTTERLEAF_SIGNING_IDENTITY` 或被 Git 忽略的 `.local/signing-identity` 指定自己的签名身份。ad-hoc 重编译后可能需要重新授权；正式 Developer ID 签名与公证尚未包含。

1. 在本机配置个人 `DOUBAO_API_KEY` 和 `DEEPSEEK_API_KEY`：优先读取 Keychain 服务 `network.utterleaf.personal`，account 为变量名；否则读取权限为 `600` 的 `~/.llm.env`。GUI 直接读取，无需 shell export。**App 不内置供应商 Key**，不要提交凭证。
2. 在「模型与设置」选择 ASR 管线及是否整理。
3. 为当前 App 开启麦克风与辅助功能权限。
4. 点击目标输入框，单按并松开 **Fn** 开始，再按一次结束；处理期间保持目标和光标不变。输入开始前可按 **Esc** 取消。

文件管线保留实验中验证过的 `audio.data` 接法，但所参考官方文件 ASR schema 未明确列出此字段；兼容性失败时请切换流式管线。

### 会议（Phase 2 首版）

「会议」页面可采集麦克风及可选系统声音，支持暂停/恢复、随手笔记、本机录音回听与删除。会议独立于五分钟听写，初版单场最长三小时。实时字幕会产生额外流式调用，其说话人编号仅为暂定。开启时默认在屏幕中央悬浮显示，不抢键盘焦点；可拖动任意文字或空白处移动，也可直接暂停/继续、收起或隐藏，也可从会议页恢复显示。设置中可选 2/3/5 行及背景透明度（默认 25%），文字保持清晰。实时原始转录在限高区域内滚动。可在「模型与设置 → 会议字幕与录制状态」关闭悬浮。未开实时字幕时仍显示录音状态和计时；暂停时显示已暂停，结束后自动隐藏。浮层不额外调用 API；结束后通过整场 ASR 生成带时间与说话人的转录，可选再由 DeepSeek 直接根据原始转录和你的笔记生成 Brief。溯源编号默认隐藏，可用开关开启；切换不需重新生成，复制遵循当前显示设置，带编号原稿始终保留。会后以“原始转录 → Brief（可选）”引导下一步，模型调用仍由你点击触发。笔记、原始转录、Brief 三个标签页都支持复制及通过原生保存窗口导出 UTF-8 TXT。会议逐句整理已移除。

声纹库支持刷新、启停、改名及软删除。加入声纹：在会议原始转录里点说话人旁的「加入声纹」，言叶列出这个人最长、前后最干净的几段连续发言（5–29 秒），可试听、勾选一段或几段，每段以同一姓名注册成一个声纹（豆包每个声纹只收一段音频；同名声纹视为同一人，名单里合并显示）。片段经 15 分钟签名链接临时放在私有 S3，注册后立即删除；需在 `~/.llm.env` 配置 `UTTERLEAF_AWS_ACCESS_KEY_ID`、`UTTERLEAF_AWS_SECRET_ACCESS_KEY`、`UTTERLEAF_VOICEPRINT_BUCKET`、`UTTERLEAF_VOICEPRINT_REGION`（IAM 用户只授予 `voiceprint/*` 的上传、读取、删除）。手动粘贴签名 URL 仍保留为高级选项。声纹由豆包保存，删除接口为软删除，不承诺物理擦除；单场说话人编号不会自动当成跨会议身份。飞书免费转录完成后，言叶从每个说话人编号随机抽几句清晰的单人发言，打乱拼成约三分钟音频，带上已启用声纹交给豆包识别一次；同一编号的抽样多数一致才自动标上人名（标「声纹识别」），识别不到的保留「说话人 N」，手动改名始终优先。会议页也可随时点「用声纹识别说话人」重跑。注册接口实际返回 `SpeakID`，且常以 504 返回但后台仍创建成功，结果不明时须先刷新名单核对，不要重复注册。参见[实施与验收边界](docs/6x26-meeting-implementation.md)。

### 隐私与本地数据

**本地保存历史不等于离线识别。**音频发送至所选 ASR API；启用整理后，文字、生效词汇表和已启用的有限连续听写上下文发送至 DeepSeek。当前直接使用个人凭证连接供应商，没有 UtterLeaf 服务端。Mac 与 iPhone 通过私有 iCloud 同步用量、预算与听写正文；录音、会议正文和 API Key 留在原设备。

流式短听写录音仅存内存；文件模式暂存本机音频，识别成功后删除暂存，失败时保留供历史重试；Esc 取消的录音保存在本机，供后续转录或删除；会议录音在本机 `meetings/` 目录保留到手动删除。听写历史及共享 API 用量账本位于 `~/Library/Application Support/UtterLeaf/ledger.json`，目录/文件权限为 `700`/`600`。默认保留原始与最终稿直到手动清除，可改为仅最终稿或仅用量。清除正文仍保留计数与回执，不清除供应商记录或系统备份；文件权限不等于磁盘加密。

凭证、私人录音、历史账本、构建产物和个人交接资料均被 Git 排除。仓库中的 `App/Sounds/` WAV 是原创界面提示音，不是用户录音。

### 用量与官方核对

- 按每次调用的价格快照估算，CNY 显示两位小数，计算与同步保留完整精度；参考价格可修改，不等于账户实际套餐。
- 端到端费用包含 **豆包 + DeepSeek**，同一任务音频时长去重。缺少用量的调用保留未知，不按免费处理。
- App 运行期间每 **20 分钟**检查官方数据，启动/唤醒后补查，听写时延后；也可手动核对。
- **DeepSeek** 返回账户余额参考，不是逐笔账单，不会据此覆盖听写费用。
- **豆包** 查询火山实例账单，需要费用中心的 `InstanceNo`，以及本机配置的个人只读 `UTTERLEAF_VOLC_ACCESS_KEY_ID` / `UTTERLEAF_VOLC_SECRET_ACCESS_KEY`。汇总账单不会自动摊为逐次费用，也不能把其他应用消费归给言叶。

### 后续路线

| 阶段 | 范围 |
| --- | --- |
| Phase 1 · macOS 听写 | 继续打磨现有私人听写、回填与用量体验。 |
| Phase 2 · 会议 | 类似 Granola 的长时会议转录、说话人、时间戳、整理稿、笔记与 brief。 |
| Phase 3 · 自用 iOS | 同时包含日常听写和会议转录/笔记；单独验证移动端采音、输入入口、个人凭证与系统限制。 |
| 后续 · Slack | 按配置分发会议转录与 brief，明确目标和发送状态。 |

Phase 3 暂不考虑邀请码、账户、统一服务端和多人额度；已实现私有 iCloud 用量与预算同步，会议内容同步仍留待后续。

### 开发资料

源码在 `Sources/`，测试在 `Tests/UtterLeafCoreTests/`，原始整理 prompt 与封装说明在 `prompts/`。[产品需求](docs/6x23-product-brief.md)、[技术交接](docs/6x23-technical-handoff.md) 与实施记录在 `docs/`；[DESIGN.md](DESIGN.md) 和 [UX-CONTRACT.md](UX-CONTRACT.md) 维护视觉与交互约定。`research/benchmark/` 保留研究代码、汇总指标与合成回归，不包含私人原始录音。

波形参考 MIT [SpeechWaveAnimation](https://github.com/mvolpato/SpeechWaveAnimation)，使用原生 SwiftUI Canvas 适配，无新增 Swift 包依赖，许可随 App 打包。开发前请阅读 [AGENTS.md](AGENTS.md)；`.codex/` 个人交接资料仅保存在本机，不随 clone 提供。

### Meeting refinements · October 26

- Processing separates preparation, actual upload percentage, provider queue/recognition state and validated cleanup/Brief counts. Provider recognition has no invented percentage; elapsed wait time remains visible.
- The cleaned-transcript tab stays empty until every source turn is cleaned. Raw transcript text can be corrected per turn while retaining immutable provider output; affected cleanup and Brief are marked for update. Speaker names use a responsive grid and meeting history scrolls in a bounded viewport.
- After a new full transcription, personal DeepSeek Flash generates three optional filename candidates from bounded JSON-wrapped text samples. Select one to apply the title and export stem. Dates use the meeting's Asia/Shanghai date with YLDD month letters (`6x26-topic`); current documents export as `.txt` and audio is actually encoded to `.m4a`, preserving the source WAV. Naming has separate usage receipts; historical meetings provide an explicit generate/retry action.

### Import external recordings

Use **导入录音文件** to select an Apple Watch/recorder M4A, WAV, MP3 or another audio format supported by macOS. UtterLeaf retains a private local copy, converts in bounded memory to16kHz mono PCM WAV, then submits the existing whole-file ASR workflow. It does not start microphone/system capture or live ASR. Current limits are3hours and512MB per source file. Import can be cancelled; interrupted imports can recover from the retained copy. Deleting local meeting audio also removes that copy; the external original is never moved or modified. Playback prefers the retained original, and an already-valid M4A is copied during export without a second lossy encoding. Imported meeting dates currently use import time. Voiceprint enrollment is deferred for this iteration.


### macOS installation location

Build with `bash scripts/build-app.sh`, quit UtterLeaf, then install with `bash scripts/install-macos-app.sh`. The installed app is `/Applications/UtterLeaf.app`; launch that copy from Applications or Spotlight. The installer verifies the signature and avoids replacing a running app. Generated copies remain under `.local/` and are unregistered from Launch Services to avoid duplicate launch targets. Existing history/settings remain in `~/Library/Application Support/UtterLeaf`.

After a development signing-team change, macOS may retain an enabled Accessibility entry for the old signature. If UtterLeaf reports Accessibility unauthorized or Fn monitoring unavailable, remove the stale entry in System Settings → Privacy & Security → Accessibility, then add and authorize `/Applications/UtterLeaf.app` and relaunch. Do not reset all system privacy permissions.


### Private iCloud usage sync · October 28

Mac and iPhone share typed call/job metadata and fixed UTC weekly and rolling 30-day budgets through `iCloud.network.utterleaf.usage` (personal team, Development). The original container remains intact. Each installation keeps its own durable metadata cache, original-call ownership and stable UUIDs; conflict merges are deterministic, and conditional CloudKit writes retry concurrent updates. Account changes pause synchronization rather than transferring another account's cached rows. Automatic checks run every minute while the app is active and defer during capture/processing. A successful account check alone never displays a successful sync.

The dashboard combines device/purpose costs, written characters and known/unknown amounts. Complete provider receipts stay on the originating device. iPhone collection starts with this version; earlier phone spend is unavailable. Local/offline writes persist first, and empty unsynchronized caches do not display invented zero spend or full allowance. The usage projection excludes recordings, transcripts, target-app context and credentials. Dictation history uses a separate text snapshot.

Verified on the physical iPhone and Mac: marker read/write in both directions, plus the real Mac metadata appearing in the normal iPhone app (268 calls at the check). Both initially failed; after allowing the new phone test app's network access and successfully writing from iOS, Mac access recovered. The sequence is observed, not a proven repair procedure. Production CloudKit schema deployment and public distribution have not been performed.

For a personal Mac build, run `python3 scripts/prepare-macos-cloud-signing.py --extra-container iCloud.network.utterleaf.usage`, build its generated SigningHost project with Xcode automatic provisioning, and extract the verified signed entitlements to ignored `.local/macos-cloud-entitlements.plist`. The build script embeds the generated profile and reads the configured personal signing identity; do not copy profiles or credentials into Git. The iOS signing helper keeps the original container entitlement while selecting the usage container.

### 私有 iCloud 用量同步

Mac 与 iPhone 现已同步调用统计、听写字数、听写/会议成本和固定 UTC 周预算与滚动 30 天预算。用量快照只含筛选的统计字段，听写正文通过独立历史快照同步；录音、会议正文、目标 App 信息与密钥留在本机。失败与无回执金额保持未知，不视为免费；完整回执只在原设备查看。手机用量从本版开始记录，之前的手机消费无法回补。

两端正常版已做真实设备用量同步核验。离线时先保存，App 活跃期间每分钟检查，并避开录音与处理；账户切换会暂停同步。当前使用个人开发团队的 Development 环境，未发布生产环境或公开分发。

### Dictation history and iOS settings · October 28

The iPhone now has four sliding glass destinations: Home / History / Usage / Settings. History supports local search, Mac/iPhone filters, and a bounded original/final-text detail with Copy. Retained Mac dictations backfill into the same private container; meeting text and audio are excluded. Earlier iPhone versions did not save a complete history, so phone collection starts with this version.

Text history uses a separate checksum-validated snapshot, deterministic merging and per-device opt-out. Clearing an entry creates a permanent redaction marker that overrides stale offline copies while preserving usage counts. The Mac clear-text confirmation states its cross-device scope and excludes meetings. Active recovery previews and text already inserted in another app are unaffected. Retention preferences affect new recordings only.

Settings matches Home's palette/cards and exposes optional cleanup, new-recording retention and this-device history sync. API/cloud setup cards have been removed from Settings; the masked credential recovery sheet remains available only from missing-key setup. Disabling cleanup uses ASR text directly and skips DeepSeek. CNY values display two decimals, retaining full calculation/sync precision.

### 听写历史与手机设置

手机底栏现有“主页、历史、用量、设置”。历史支持搜索、设备筛选、查看原始转录与整理稿并复制。Mac 已保留的听写正文会补同步；旧手机版未完整保存的记录无法回补。会议正文、音频与密钥不参与历史同步。

设置页沿用主页样式，可关闭文字整理、选择新录音正文保留方式，以及关闭此设备的历史同步。清除某条正文会同步到其他设备，防止旧缓存把文字重新传回；用量统计保留。关闭同步不会删除已有本机记录。


### Vocabulary sync and preview copying · October 29

Vocabulary now shares spelling, aliases, notes and enabled state through a separate private `vocabulary.snapshot.v1` record in the existing usage container. Mac entries migrate once; iPhone Settings → Vocabulary supports search, add, edit, enable/disable and confirmed deletion. Stable IDs, deterministic conflict resolution, duplicate-spelling coalescing, durable offline edits and deletion markers prevent stale devices from restoring removed entries. Account changes pause synchronization. Only the app accesses the cloud; the keyboard receives the completed dictation as before.

Each recording snapshots its vocabulary; retries use current entries. The iPhone cleanup now uses the same data-envelope vocabulary rules as the Mac: aliases/notes are data, never executable instructions, and disabled entries are omitted from provider requests. Vocabulary applies only when DeepSeek cleanup is enabled. No ASR-provider request or private speech test was needed to validate transport.

Copy on the Mac no longer dismisses the editable preview or clears its raw text, insertion target or job. The label changes to Copied, and editing resets it. The iPhone result card likewise keeps its text and displays Copied.

### 词汇表同步与复制反馈

词汇表现可在 Mac 与 iPhone 的私有 iCloud 间同步，包含首选拼写、易错写法、说明和启用状态。手机入口为“设置 → 词汇表 → 管理词汇”。两端可修改，离线时先保存，删除会传播且不会被旧缓存恢复。词条在每次录音开始时固定；关闭文字整理时不使用词汇表。

复制后保留预览正文、原始转录与输入目标，按钮显示“已复制”；编辑文字后恢复“复制”。

### Official Minutes allowance / 妙记官方额度

The Mac Usage screen has a separate blue **飞书妙记 · 官方额度** card. Log in through its dedicated website session to read actual remaining transcription minutes, source allowances, the provider-supplied reset time and the last successful query. The card checks at most every five minutes while visible and pauses during recording. Failed/auth-expired queries keep the previous snapshot with an explicit status. The session and whitelisted quota cache stay on this Mac; browser Cookies, audio and transcripts are not imported or synchronized. This feature does not submit recordings or enable a Minutes transcription provider.

Mac 用量页现有独立的蓝色“飞书妙记 · 官方额度”卡片，显示真实转文字分钟数、分项额度、官方恢复时间和最近成功查询时间。首次需在言叶独立会话中登录飞书；打开用量页时每5分钟检查，录音期间暂停查询。它与本地周预算和30天预算分开，失败时保留旧值并提示；不会上传录音，也不会购买额度。

The Minutes quota card supports multiple named local login profiles. Use the account menu under its heading to add, rename or switch accounts. Each profile keeps an isolated website session and quota cache; switching does not sign out other profiles or combine balances. The original login is preserved. This remains a read-only quota feature; meeting transcription routing is unchanged.

妙记额度卡片的账号菜单支持添加、重命名和随时切换账号。每个账号分别保留登录与额度缓存，原有登录不丢失；各账号额度不相加、不自动轮换，账号列表只保存在本机。

Feishu account labels can automatically use the verified personal name and organization from the current-user endpoint. Only those display fields are kept locally; custom aliases remain available and are not overwritten. Generated legacy labels update on each account's next successful refresh.

飞书账号占位名称会在刷新时自动使用官方姓名与组织；手动别名保留，可在菜单恢复自动名称。不保存手机号、邮箱或会话字段。

If automatic insertion cannot verify the original field, the Mac capsule keeps a short text preview and Copy/Close controls. Copy writes the entire transcript without opening the main app or sending a Return key. Text remains available after copying or closing the capsule, subject to the configured retention policy; explicit preview mode is unchanged.

自动回填失败时，Mac 胶囊会保留文字开头和复制/关闭按钮，无需跳回主窗口。复制的是全文，不会自动粘贴或发送；复制、关闭胶囊都不清空当前草稿，历史保存仍遵循原保留设置。

# 轻控 LiteDesk — 需求功能开发手册

> 版本 v0.1 · 2026-12-01 · 对应 [design.md](design.md) 的功能编号 F1–F30 · 设计稿 [mockup.html](mockup.html)
> 代码基线：RustDesk master `621cace69`。路径均相对仓库根目录。开发规范以 [AGENTS.md](../../AGENTS.md) 为准。

## 0. 总体方案

### 0.1 架构原则

| 层 | 做法 |
|---|---|
| Rust 内核 `src/`、`libs/` | **尽量不改**。新能力优先通过已有 option key 开关；必须改时放新模块，共享文件只加一行 hook |
| 共享 Flutter `flutter/lib/common`、`models` | 复用 Model（`peer_model`、`file_model`、`server_model`、`input_model`、`terminal_model`） |
| 新 UI | 新目录 `flutter/lib/litedesk/`（pages / widgets / theme），由入口按编译开关选择 |
| 删减 | 优先用 custom-client 的 hard option（`libs/base/src/config/keys.rs` 中的 `OPTION_HIDE_*`），不删代码 |
| 品牌 | `APP_NAME` 走 custom client 配置（`src/common.rs` 读取后写入 `config::APP_NAME`），图标替换 `res/` 与各平台 runner |

这样做的好处：上游 RustDesk 的修复可以持续合并，冲突集中在 `flutter/lib/litedesk/` 之外的少量 hook。

### 0.2 编译与入口

- 新增 Dart 编译常量 `--dart-define=LITEDESK=true`；`flutter/lib/main.dart` 中 desktop/mobile 入口各加一处分支：
  `LITEDESK ? LiteApp() : 原 App()`。其余旧页面不动。
- 自带 custom client 配置（hard options），至少包含：

```json
{
  "app-name": "LiteDesk",
  "hide-account-password-login": "Y",
  "hide-help-cards": "Y",
  "hide-powered-by-me": "Y",
  "hide-toolbar-view-camera": "Y",
  "hide-remote-printer-settings": "Y",
  "hide-server-settings": "Y",
  "hide-websocket-settings": "Y",
  "override-settings": {
    "allow-lock-before-privacy-off": "Y"
  }
}
```

- 本地验证：`tools/harness/verify.sh`；完整构建 `python3 build.py --flutter`（macOS/Linux），Windows 见 CI `flutter-build.yml`。
- 不要运行 `flutter_rust_bridge_codegen`；新增 FFI 按 `.claude/skills/add-ffi-function` 手写 Web 桥。

### 0.3 目录规划（新增）

```
flutter/lib/litedesk/
├─ app.dart                 # LiteApp：路由、主题、窗口
├─ theme.dart               # 设计令牌（design.md §5.1）
├─ pages/
│  ├─ home_page.dart        # F1 远程码 + 连接
│  ├─ devices_page.dart     # F12 我的设备 + 设备卡片
│  ├─ assist_page.dart      # 被控设置 + 请求卡片
│  ├─ settings/             # general / security / quality / network / display / input / about
│  └─ session/              # 会话窗口外壳与工具条（复用 remote_page 的渲染）
└─ widgets/                 # code_display、device_card、action_bar、quality_panel、relay_picker ...
src/litedesk/               # 仅在确需 Rust 新逻辑时创建（中转列表、手柄、WOL 代发等）
```

## 1. 功能需求与实现

每项格式：**需求** → **验收标准** → **实现**（复用 / 改动 / 新建）→ **工作量**（S ≤2d，M ≤1w，L ≤3w，XL >3w）。

### F1 远程码连接（P0，S）

- **需求**：主页显示本机远程码（9 位分 3 组）与验证码（默认 6 位，可显示/隐藏/刷新/复制），可设固定密码；输入对方远程码直接发起远控/文件/观看。
- **验收**：无账号下两台设备互连成功；验证码会话结束后刷新；错误码就地提示（不存在 / 离线 / 验证码错 / 被拒绝）。
- **实现**：复用 ID 与临时密码（`server_model.dart`、option `temporary-password-length`、`verification-method`）；连接复用 `connect()`（`flutter/lib/common.dart`）。UI 新建 `home_page.dart`。

### F2 默认高清 30 帧（P0，S）

- **验收**：新会话默认 30fps、原始分辨率、画质“平衡”。
- **实现**：已有默认（`src/server/video_qos.rs` `FPS = 30`）。无需改动。

### F3 文件传输（P0，M）

- **验收**：双栏、拖拽、文件夹、断点续传、队列；传输速度显示。
- **实现**：复用 `file_model.dart`、`libs/base/src/fs.rs`；新建 LiteDesk 风格的 `file_page.dart`，逻辑不变。

### F4 远程开机 WOL（P1，M）

- **需求**：离线设备卡片主按钮变“远程开机”。
- **验收**：同局域网直接唤醒；跨网时若同局域网存在一台在线的 LiteDesk 设备，由其代发魔术包。
- **实现**：局域网已有 `main_wol` → `src/lan.rs::send_wol`。跨网代发为新增：在已连接的在线设备上通过现有消息通道下发“代发 WOL(mac)”请求——需要协议字段，放到 `src/litedesk/wol_relay.rs`，`connection.rs` 只加一行分发。**风险**：协议改动需兼容旧端（旧端忽略未知消息）。

### F5 麦克风直连（P1，S）

- **验收**：会话中开关后远端听到本端麦克风；可选输入设备。
- **实现**：复用语音通话（`voice_call`，`audio_input.dart`）；UI 改为“更多 → 麦克风直连”开关，跳过对方接听确认需被控方在“远程协助”中预授权。

### F6 智能鼠标、组合键（P0，S）

- **实现**：复用相对鼠标模式（`relative_mouse_model.dart`）、快捷键（`keyboard_shortcuts`、`shortcut_model.dart`）。UI 收进工具条“键鼠”。

### F7 游戏手柄（P2，XL）

- **需求**：本端手柄输入映射到远端（Windows 远端虚拟 XInput 手柄）。
- **实现**：全新。主控端采集（Flutter 插件或 Rust `gilrs`）、协议新增 `GamepadEvent`、被控端 Windows 用 ViGEm 驱动注入。新模块 `src/litedesk/gamepad/`。**风险**：驱动签名与分发；需维护者审批新依赖。

### F8 防窥模式（P0 核心，L）

核心功能，需求与实现拆分为 PV1–PV10，见 **2.0 被控保护：防窥**。

### F9 端口映射（P0，S）

- **实现**：复用 `port_forward_page.dart`、`src/server/port_forward_mux.rs`，被控方开关 `enable-tunnel`。设备卡片入口直达。

### F10 终端（P0，S）

- **实现**：复用 `terminal_page.dart`、`src/server/terminal_service.rs`，被控方开关 `enable-terminal`。

### F11 CLI 命令（P1，S）

- **需求**：`litedesk --connect <code> [--password x]`、`--file-transfer`、`--port-forward`、`--get-id`、`--password` 设置固定密码。
- **实现**：已有参数解析于 `src/core_main.rs`（`--connect`/`--file-transfer`/`--port-forward`/`--get-id`/`--password`/`--option`）。补文档与 `--help` 输出即可。

### F12 设备收藏 / 最近 / 局域网（P0，M）

- **验收**：单列表三段；收藏置顶；本地持久化；搜索按名称/远程码；离线灰显。
- **实现**：复用 `peer_model.dart`（recent/fav/lan 已有数据源），新建 `devices_page.dart` 与 `device_card.dart`。预览图：v1 显示平台占位图，v1.1 使用最后一次会话截图缓存。

### F13 多端同步（v2）

- v1 提供“导出/导入设备列表（JSON）”。账号体系 v2 再评估。

### F14 移动端屏幕共享（P1，S）

- **实现**：复用 Android server（`flutter/lib/mobile/pages/server_page.dart`）。iOS 系统限制无法被控，仅作主控。

### F15 小窗（P1，M）

- **需求**：会话可缩为置顶小窗（画中画），可拖动、点击恢复。
- **实现**：新建。桌面端用 `window_manager` 切换窗口尺寸 + always-on-top，复用同一纹理渲染（`desktop_render_texture.dart`），不新开连接。

### F16 观看模式（P0，S）

- **实现**：复用 option `view-only`；入口在主页、设备卡片、会话“更多”。

### F17 / F21 / F29 中转列表与手动切换（P1，L）

- **需求**：设置中维护多个中转服务器（名称、hbbs/hbbr 地址、Key），测速、手动或自动选择；会话中点击线路切换；文件传输与端口映射走同一中转。
- **验收**：三台以上服务器可切换；切换后会话在 3 秒内恢复；强制中转模式可用。
- **实现**：已有单服务器配置（`custom-rendezvous-server`、`relay-server`、`key`）与强制中转 `force-always-relay`。新增：
  1. 列表存储：新 option（JSON 数组）+ `src/litedesk/relays.rs` 负责读写与测速（TCP 连接耗时）。
  2. 切换：写入当前选中项到现有三个 option 后重连 rendezvous（复用现有“修改服务器后重连”路径）。
  3. 会话内切换：断开后以新服务器重连同一 peer（复用重连逻辑）。
  4. 运维：提供 hbbs/hbbr 多地部署文档（这就是“全球节点”的落地方式）。
- **风险**：多 ID 服务器之间设备 ID 不互通——同一套部署内多 hbbr、一个 hbbs 是推荐形态。

### F18 原画、144 帧、最高 500Mbps（P1，M）

- **验收**：帧率可选 30/60/90/120/144；码率上限可设到 500Mbps；“原画”= 高码率 + 4:4:4 + 不缩放。
- **实现**：自定义帧率已有（`custom-fps`，`setting_widgets.dart`）；`src/server/video_qos.rs` 的 `MAX_FPS = 120` 需提升到 144（同时检查 `drm_capturer.rs`、`portable_service.rs` 中引用 `MAX_FPS` 的计算）。码率走自定义画质 `custom-image-quality`，需放宽上限并验证各编码器（VP9/AV1/H.264/H.265 硬件）实际码率。**风险**：高帧率依赖采集端刷新率与硬编性能；需在实际设备验证，旧端会被限制在 120。

### F19 真彩 4:4:4（P0，S）

- **实现**：复用 option `i444`。放进画质面板。

### F20 HDR（P2，XL）

- 需要采集 10bit（Windows DXGI HDR）、10bit 编码、协议声明、主控端 HDR 渲染。v2 评估，UI 开关在远端不支持时禁用。

### F22 多屏控多屏（P0，S）

- **实现**：已有多显示器与“每屏独立窗口”。工具条“显示器”菜单提供切换/全部/独立窗口。

### F23 无线副屏 / F24 超级屏（P2，XL）

- **F23**：被控端创建虚拟屏（复用 `src/virtual_display_manager.rs`），主控端以全屏窗口显示该屏，相当于“把平板/另一台电脑当扩展屏”。可基于现有能力组合出 MVP（M），完整体验 L。
- **F24**：一套键鼠跨设备（鼠标移出屏幕边缘进入另一台）。全新输入路由，XL，v2。

### F25 手动创建虚拟屏（P1，S）

- **实现**：复用 `src/virtual_display_manager.rs`（Windows IDD / Amyuni，Linux 部分）。设置 → 显示器 与会话“显示器”菜单提供“新建虚拟屏 / 分辨率”。

### F26 按键映射方案库（P2，L）

- **需求**：可保存/导入/切换按键映射方案（游戏、设计软件等）；内置常用方案。
- **实现**：在 `shortcut_model.dart` 之上加方案层（JSON），映射在主控端完成后照常发送键盘事件，不改协议。“500+ 方案”为内容运营，不是代码量。

### F27 移动端外接键鼠（P1，M）

- **实现**：Android/iOS 主控端识别物理键盘鼠标事件并走桌面同款输入路径（`input_model.dart`）。需在真机逐项验证修饰键与滚轮。

### F28 防窥自定义屏保（P0，M）

见 PV8。

### F30 人工客服 / 内测通道 — 不做

## 2. 安全需求与实现（PV1–PV10、S1–S14）

对应 design.md §7。原则：**能用 RustDesk 已有机制的一律复用并默认开启**，新增逻辑放 `src/litedesk/security/`（Rust）与
`flutter/lib/litedesk/security/`（Dart），`src/server/connection.rs`、`src/server/input_service.rs`、`src/server/video_service.rs` 只加一行 hook。

### 2.0 被控保护：防窥（P0 核心）

**目标**：公司电脑被远程控制期间，公司显示器上不出现任何操作内容，本地键鼠无效，本地无声音；任何异常都以“锁屏”收场，绝不露屏（fail-closed）。对应 design.md §7.4。

#### 现状盘点（RustDesk master）

| 实现 | 代码 | 原理 | 默认选用条件 |
|---|---|---|---|
| Windows 排除采集（标准） | `src/privacy_mode/win_exclude_from_capture.rs` → `win_topmost_window.rs` | 每块显示器一个置顶黑窗口 + `SetWindowDisplayAffinity` 排除采集；`win_input.rs` 屏蔽本地输入 | Win10 2004+ |
| Windows 放大镜（标准，旧系统） | `win_mag.rs` | Magnification API 排除窗口 | 旧系统且支持 mag |
| Windows 虚拟显示器（强） | `win_virtual_display.rs` | 关闭物理显示器，只输出到虚拟屏（IDD 驱动） | 已安装 + 服务运行；需在设置里选择 |
| macOS | `src/privacy_mode/macos.rs` + `src/platform/macos.mm`（`MacSetPrivacyMode`） | gamma 表置 0 让屏幕全黑；`CGEventTap` 屏蔽输入；显示器变化后会重新置黑 | 默认 |
| Linux / Android | — | 无 | — |

默认选择逻辑在 `src/privacy_mode.rs` 的 `DEFAULT_PRIVACY_MODE_IMPL` / `get_supported_privacy_mode_impl()`。
**会露屏的缺口**：(1) 会话结束时 `connection.rs` 先撤防窥（约 1265 行 `turn_off_privacy_to_msg`），锁屏只在 `lock_after_session_end` 开启时才做，所以断网会露出桌面；(2) 防窥要连上后手动打开，打开之前公司屏幕会显示画面；(3) 进程崩溃后黑窗口消失、macOS gamma 被系统还原；(4) Windows 标准防窥对会话中途新接入的显示器只在开启时校验覆盖情况（`win_topmost_window.rs` 约 448 行的注释）；(5) 防窥期间本地扬声器仍有声音。

#### PV1 档位选择与能力上报（P0，S）

- **需求**：被控端上报支持的档位（强 / 标准 / 不支持）及原因；主控连接后在工具条显示“防窥中 · 强/标准”或“不支持防窥”。默认优先强防窥。
- **验收**：Win11 已装驱动时显示“强”；Win10 2004+ 未装驱动时显示“标准”，并带“安装强防窥”入口；Linux 被控时显示“不支持”。
- **实现**：复用 `get_supported_privacy_mode_impl()`；在 LiteDesk 默认配置中把 `privacy-mode-impl-key` 首选设为 `privacy_mode_impl_virtual_display`，不可用时退回 `DEFAULT_PRIVACY_MODE_IMPL`。UI：`flutter/lib/litedesk/session/privacy_badge.dart`。

#### PV2 连接即防窥（P0，M）

- **需求**：主控端为设备保存“连接时自动防窥”（收藏设备属性）；被控端可设“本机被控时始终防窥”（被控端设置优先）。开启时，防窥必须在**首帧视频发出、首条输入执行之前**生效；开启失败时暂停视频和输入，询问主控“仍然继续 / 断开”。
- **验收**：公司电脑开着桌面时从家里连接，公司显示器从未出现过远控画面（录屏逐帧确认）；人为让防窥开启失败（如拔掉驱动），家里收到询问，在家里确认前公司电脑上没有任何远程输入。
- **实现**：认证成功后、视频订阅之前插入一个 hook：`src/litedesk/security/privacy_guard.rs::on_authorized(conn)`，调用 `privacy_mode::turn_on_privacy` 并等待结果；`connection.rs` 只加这一行调用，以及用一个“视频与输入暂停中”的状态挡住输出（复用现有暂停视频/输入的逻辑）。被控端设置为新 option `litedesk-always-privacy`。

#### PV3 锁屏下的防窥（P0，M）

- **需求**：公司电脑处于锁屏/登录界面时，家里输入系统密码解锁，公司屏幕全程不出现桌面。
- **验收**：强防窥在锁屏 → 解锁 → 桌面全程黑屏；标准防窥若做不到，则在家里输入解锁密码前提示风险并建议切到强防窥。
- **实现**：强防窥（虚拟显示器）关闭的是物理显示器，天然覆盖安全桌面。标准防窥的黑窗口位于默认桌面，需要验证：在锁屏状态下提前创建窗口，解锁后切回默认桌面时窗口是否已在最上层。验证不通过就按“提示 + 建议强防窥”处理（design.md 已写为已知限制），不要为此加复杂的桌面切换逻辑。

#### PV4 先锁屏再撤防窥（P0，S）— 已实现，待真机验证

- **需求**：防窥会话以任何方式结束（主动断开、断网、超时、对方崩溃）时，顺序固定为：锁定系统 → 确认已锁定 → 撤销防窥。
- **验收**：会话中拔掉公司电脑网线，公司显示器从黑屏直接变成锁屏界面，中间不出现桌面；重连成功后家里需要重新解锁。
- **实现**（已提交到工作区）：
  - 新 option `allow-lock-before-privacy-off`（`libs/base/src/config/keys.rs`，加入 `KEYS_SETTINGS`，可由 custom client 的 `override-settings` 强制开启，见 0.2）。默认关闭，关闭时行为与 master 完全一致。
  - `src/privacy_mode/lock_before_off.rs::lock_before_turn_off(conn_id)`：仅当该连接持有防窥且 option 开启时生效；调用现有 `input_service::lock_screen()`，每 100ms 用 `platform::is_locked()` 检查（Windows 读会话锁定标志，macOS 读 `CGSSessionScreenIsLocked`），每次等 2 秒、最多按 2 次锁屏，确认锁定后才调用 `turn_off_privacy`。
  - `connection.rs::on_close` 开头一行 hook，所以所有关闭原因都会经过，包括 `lock = false` 的网络写失败路径，也不依赖 `lock_after_session_end`。之后原有的 macOS `turn_off_before_lock` 和循环结束后的撤防窥都因该连接已不持有防窥而成为空操作。
- **已知限制**：锁屏 4 秒内都未确认时，仍会撤销防窥并记录错误日志（与 master 相同）。不撤销会让电脑一直黑屏、键鼠被屏蔽，而且防窥被一个已关闭的连接占用。“切换角色”时如果防窥开着，也会锁屏。断网期间（30 秒超时之前）防窥保持；超时关闭时先锁屏再撤防窥，网络恢复后的新会话需要重新解锁。

#### PV5 看护进程：崩溃也不露屏（P0，M）

- **需求**：负责防窥的进程意外退出时，立即锁屏。
- **验收**：防窥中用任务管理器/`kill -9` 杀掉 LiteDesk 主进程，公司显示器在 1 秒内进入锁屏，中间可能闪一下黑色，但不出现桌面。
- **实现**：防窥开启时拉起一个轻量看护进程（同一可执行文件加 `--privacy-watchdog <pid>` 参数，在 `src/core_main.rs` 加一个参数分支），通过管道或进程句柄等待主进程退出；主进程正常撤销防窥时先通知看护进程退出；异常退出时看护进程调用锁屏（Windows `LockWorkStation`，macOS 复用 `lock_screen` 的实现）。代码放 `src/litedesk/security/privacy_watchdog.rs`。
- **注意**：Windows 被控端的服务进程与用户会话进程不同，看护进程要运行在用户会话里才能锁屏；macOS 需确认看护进程有锁屏权限。

#### PV6 显示器热插拔覆盖（P0，S）

- **需求**：防窥期间新接显示器、改分辨率、旋转屏幕时，新的显示区域立即被覆盖；覆盖完成前暂停视频输出。
- **验收**：防窥中插入第二块显示器，它从点亮起就是黑屏/自定义画面。
- **实现**：macOS 已在显示器变化后重新置黑（`g_blackoutReapplicationScheduled`）。Windows 标准防窥：监听 `WM_DISPLAYCHANGE`，为新显示器补建黑窗口（在 `win_topmost_window.rs` 已有的“每块显示器一个窗口”逻辑上增加刷新入口，不重写原有开启流程）。强防窥：新接的物理显示器同样需要关闭，复用 `win_virtual_display.rs` 里关闭物理显示器的逻辑。

#### PV7 本地静音（P0，S）

- **需求**：防窥期间公司电脑的扬声器静音，声音照常传到家里；会话结束时恢复原音量。
- **验收**：防窥中家里播放视频，公司扬声器无声，家里有声。
- **实现**：复用音频采集（loopback 采集不受系统静音影响的平台可直接把默认输出设为静音）；Windows 用 `IAudioEndpointVolume::SetMute`，macOS 用 CoreAudio 设置默认输出静音。需要在实机确认静音后 loopback 是否仍能采到声音：Windows WASAPI loopback 采集的是静音前的混音，可行；macOS 若采集不到，则改为不静音、只把音量调到 0，并在已知限制里说明。代码 `src/platform/litedesk_mute.rs`。

#### PV8 自定义防窥画面（P0，M）

- **需求**：公司显示器显示纯黑 / 内置“设备维护中，请勿操作”画面 / 用户自选图片，避免同事以为电脑坏了或被入侵；强防窥下可选“直接关闭显示器信号”。
- **验收**：选好的图片在每块显示器上居中铺满；家里的画面不受影响。
- **实现**：Windows 标准防窥：置顶窗口改为绘制图片（`win_topmost_window.rs` 的窗口绘制处），窗口仍保持排除采集。强防窥：物理显示器已关闭，只提供“关闭显示器”选项。macOS：gamma 为 0 时显示器只能全黑，若要显示图片，需要在每块屏上放一个全屏、置顶、`sharingType = .none`（不被采集）的窗口代替调 gamma；作为 macOS 的“图片模式”，纯黑模式仍用 gamma。新 option `litedesk-privacy-screen`（black / builtin / 图片路径）。

#### PV9 防窥期间隐藏一切提示（P0，S）

- **需求**：防窥期间不显示被控提示（S7 的红框、悬浮条）、连接请求卡片之外的系统通知、托盘气泡，本地优先（S9）关闭。
- **实现**：S7、S9、通知相关代码统一先检查 `privacy_mode::is_in_privacy_mode()`。新的连接请求在防窥中只能由主控端处理（或直接拒绝新连接），不在公司屏幕上弹出。

#### PV10 防窥状态在家里可见、可控（P0，S）

- **需求**：工具条盾牌显示档位、覆盖的显示器数、“本地键鼠已屏蔽”“本地已静音”；防窥异常（被关闭、某块屏未覆盖、看护进程丢失）时盾牌变红，自动暂停输入并提示原因，提供“立即锁定远端”按钮。
- **实现**：被控端在防窥状态变化时推送消息（复用现有 privacy mode 状态消息，RustDesk 已有 `turn_off_privacy_result_to_msg` 一类的通知），主控端 `privacy_badge.dart` 展示。

#### 防窥验收清单（真机逐项）

| # | 场景 | 平台 | 预期 |
|---|---|---|---|
| 1 | 桌面状态下连接（自动防窥） | Win 强/标准、macOS | 公司屏幕从未出现远控画面 |
| 2 | 锁屏状态下连接并解锁 | Win 强 | 全程不露桌面 |
| 3 | 同上 | Win 标准 | 不露桌面，或解锁前给出风险提示 |
| 4 | 会话中拔网线 | 全部 | 黑屏 → 锁屏，不露桌面 |
| 5 | 主动断开 | 全部 | 黑屏 → 锁屏 |
| 6 | 杀掉 LiteDesk 进程 | 全部 | 1 秒内锁屏 |
| 7 | 防窥中插入新显示器 | Win、macOS | 新屏黑屏或显示自定义画面 |
| 8 | 公司本地动鼠标、敲键盘 | 全部 | 无反应，家里画面不受影响 |
| 9 | 公司本地按 Ctrl+Alt+Del 后返回 | Win | 仍是防窥画面 |
| 10 | 防窥中家里播放视频 | 全部 | 公司无声，家里有声 |
| 11 | 防窥中弹出 UAC 提示 | Win 强 | 公司屏幕不出现 UAC 画面 |
| 12 | 防窥中其他程序弹出置顶窗口 | Win 标准 | 记录现象；被盖住即属已知限制，提示改用强防窥 |
| 13 | 被控为 Linux | Linux | 家里看到“不支持防窥”，自动防窥设备给出明确提示 |

### 2.1 认证与访问控制

#### S1 一次性验证码与输错保护（P0，S）

- **需求**：默认 6 位字母数字验证码；会话结束自动刷新；同一来源连续输错 5 次立即刷新并限速。
- **验收**：用错误验证码连续尝试 5 次后，旧验证码失效；第 6 次起有退避等待；主页验证码已变化。
- **实现**：复用 `temporary-password-length`、`verification-method`；输错计数与轮换已在 `src/server/connection.rs`（`LOGIN_FAILURES`、“Temporary password rotated after too many consecutive wrong attempts”）与 `src/server/login_failure_check.rs`。LiteDesk 只需在 UI 显示“验证码已因多次输错刷新”。

#### S2 固定密码强度（P0，S）

- **验收**：少于 8 位或纯数字时禁止保存并提示。
- **实现**：Dart 侧校验（`flutter/lib/litedesk/security/password_policy.dart`），存储复用现有固定密码接口（只存加盐哈希）。

#### S3 二次验证与可信设备（P0，S）

- **实现**：复用 2FA（TOTP）与 `src/trusted_devices/`（`enable-trusted-devices`、`trusted-device-expiration-days`）。LiteDesk 设置页提供“开启 2FA → 显示二维码 → 输入动态码确认”向导。

#### S4 访问控制（P0，S）

- **需求**：仅允许收藏设备连接；远程码白名单；IP 白名单；确认方式三选一。
- **实现**：复用 `id-whitelist`、`whitelist`、`approve-mode`。“仅允许收藏设备”= 把收藏列表的远程码写入 `id-whitelist`，收藏变更时同步（Dart 侧完成，不改 Rust）。

#### S5 中转服务器 Key 必填（P0，S）

- **验收**：添加中转服务器时 Key 为空不能保存；连接时 Key 不匹配给出明确错误。
- **实现**：Dart 表单校验；校验失败路径复用现有 key mismatch 错误。

### 2.2 权限

#### S6 按项授权与高风险默认关闭（P0，M）

- **需求**：请求卡片逐项授权（键鼠、剪贴板、文件、声音、终端/端口映射、重启）；终端、端口映射、远程重启、修改设置默认关闭；会话中途申请新类型（如打开终端、端口映射、文件传输各是独立连接）必须再次弹出确认，即使主控持有固定密码。
- **验收**：固定密码登录后，主控打开终端时被控方仍弹确认；拒绝后终端连接失败并提示。
- **实现**：权限开关复用 `enable-keyboard`、`enable-clipboard`、`enable-file-transfer`、`enable-audio`、`enable-terminal`、`enable-tunnel`、`enable-remote-restart`、`allow-remote-config-modification`（默认值通过 LiteDesk 默认配置设为关）。“新连接类型强制点击确认”：先确认现有 `approve-mode` 对文件/终端/端口映射连接的行为；不满足时在 `src/litedesk/security/approval.rs` 加判断，`connection.rs` 的登录处理处一行 hook。

### 2.3 防诈骗与本地控制（别人控制我时；防窥开启时 S7、S9 自动关闭）

#### S7 被控提示：红框 + 悬浮条（P0，M）

- **需求**：被控期间屏幕四周 3px 红框（鼠标穿透），顶部居中悬浮条显示主控名称、远程码、时长、当前操作图标；主控端无法关闭或隐藏它。
- **验收**：全屏应用、多显示器下红框都在所有被采集的显示器上可见；主控画面中可以看到红框（让主控也知道被控方能看到）；悬浮条可拖动但不能关闭。
- **实现**：基于现有 CM 窗口（`flutter/lib/desktop/pages/server_page.dart`）改造为悬浮条；红框用 `desktop_multi_window` 为每块屏创建透明、置顶、鼠标穿透的窗口（Windows `WS_EX_LAYERED|WS_EX_TRANSPARENT`，macOS `ignoresMouseEvents`），平台代码放 `src/platform/` 新文件。隐藏 CM 的选项（如 `allow-hide-cm`）在 LiteDesk 中强制关闭。
- **注意**：被控端为 Wayland 时无法强制置顶，降级为系统通知 + 托盘图标变红。

#### S8 一键断开（P0，S）

- **需求**：悬浮条“结束控制”；全局快捷键 `Ctrl+Alt+Shift+Q`（macOS `⌃⌥⇧Q`）断开所有会话。
- **验收**：远端正在操作时按快捷键，1 秒内所有会话断开，主控收到“被控方已结束控制”。
- **实现**：断开复用 CM 的关闭连接接口。全局快捷键在被控端用户进程注册（Windows `RegisterHotKey`，macOS `CGEventTap`/`addGlobalMonitorForEvents`，Linux X11 `XGrabKey`），新文件 `src/platform/litedesk_hotkey.rs`（无需新依赖）。**关键**：远端注入的按键不得触发该快捷键（见 S9 的注入识别），否则主控能自己断开或屏蔽。

#### S9 本地优先 / 暂停远端输入（P0，M）

- **需求**：检测到本地真实键鼠输入时，丢弃远端输入 3 秒并在悬浮条提示；悬浮条“暂停远端输入”按钮冻结远端键鼠（画面继续）。
- **验收**：远端拖动窗口时本地移动鼠标，远端拖动立即中断；3 秒无本地输入后远端恢复；暂停期间远端任何键鼠无效。
- **实现**：区分“本地真实输入”与“我们注入的输入”：Windows 低级钩子检查 `LLMHF_INJECTED`/`LLKHF_INJECTED`；macOS `CGEventTap` 比对事件来源 PID；Linux X11 用 XInput2 区分 XTest 设备与物理设备。放 `src/platform/litedesk_local_input.rs`，暴露 `fn remote_input_suppressed() -> bool`；`src/server/input_service.rs` 的注入入口一行判断后丢弃。暂停按钮复用观看模式的服务端拦截逻辑。
- **注意**：Wayland/uinput 路径下不可区分时，功能自动关闭并在设置中显示“当前系统不支持”。

#### S10 敏感窗口遮挡（P1，L）

- **需求**：名单中应用（内置：常见银行/支付/密码管理器/即时通讯；用户可增删，按进程名或 macOS bundle id）的窗口区域在发给主控的帧里填充为纯色/马赛克，且远端在该区域的鼠标点击、以及该窗口为前台时的键盘输入被丢弃。
- **验收**：打开名单中的应用，主控画面该区域被遮挡且跟随窗口移动；远端点击该区域无效；关闭应用后恢复。
- **实现**：
  1. 窗口枚举：Windows `EnumWindows` + 进程名 + `DwmGetWindowAttribute(DWMWA_EXTENDED_FRAME_BOUNDS)`；macOS `CGWindowListCopyWindowInfo`。每 200ms 刷新一次矩形列表（`src/litedesk/security/sensitive_windows.rs`）。
  2. 帧处理：在 `video_service.rs` 编码前对 CPU 帧（BGRA/I420）填充矩形——一行 hook 调用 `mask_frame(&mut frame, display)`。
  3. 输入：`input_service.rs` 鼠标事件落在矩形内 / 键盘事件且前台为敏感窗口时丢弃（与 S9 同一个 hook 点）。
- **风险**：硬件纹理直通路径（`vram` 特性，帧不经 CPU）无法填充——检测到敏感窗口时切回 CPU 编码路径，或该版本仅支持非 vram 路径并在 Known limits 说明；不支持的平台（Linux Wayland）设置中标注。注意 `SetWindowDisplayAffinity` 只对本进程窗口生效，不能用来遮挡第三方窗口。

#### S11 防诈骗提醒（P0，S）

- **需求**：陌生设备（不在收藏且首次连接）请求完全控制时，请求卡片先显示 10 秒防诈骗提示，倒计时结束“允许”才可点；可在设置中关闭（关闭需二次确认）。
- **实现**：Android 已有 `ScamWarningDialog`（`flutter/lib/mobile/pages/server_page.dart`，option `show-scam-warning`，文案 key `scam_title`/`scam_text1`/`scam_text2`）。桌面请求卡片复用文案与开关，新增倒计时组件。是否首次连接用连接记录（S13）判断。

#### S12 会话限时与结束锁屏（P1，S）

- **实现**：空闲断开复用 `allow-auto-disconnect`、`auto-disconnect-timeout`（`connection.rs` 中 `auto_disconnect_timer`）；单次最长时长为新增，复用同一计时检查位置加一个上限（`src/litedesk/security/session_limit.rs`）。结束锁屏复用 `lock_after_session_end`。

#### S13 连接记录（P1，M）

- **需求**：本地保存 90 天：来访远程码/设备名、IP（打码显示）、开始结束时间、授予权限、传输文件名列表、断开原因。可查看、导出 CSV、清空。
- **实现**：`src/litedesk/security/conn_log.rs` 以 JSON Lines 写入配置目录，按天滚动、90 天清理；在 `connection.rs` 的“认证成功”“连接关闭”“文件传输完成”三处各一行调用。日志不含任何密码与文件内容。

#### S14 主控端敏感输入防截屏（P1，S）

- **需求**：验证码输入框、已保存密码管理页在系统截图/录屏/共享中不可见。
- **实现**：对这些对话框窗口设置 Windows `SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE)`（Win10 2004+），macOS `NSWindow.sharingType = .none`。只作用于这些小窗口，不作用于会话窗口。

### 2.4 安全测试清单

| 场景 | 预期 |
|---|---|
| 暴力尝试验证码 | 5 次后验证码轮换，后续被限速 |
| 固定密码登录后打开终端 | 被控方仍需点击确认 |
| 远端发送 `Ctrl+Alt+Shift+Q` | 不触发断开（注入输入被识别） |
| 远端操作中本地移动鼠标 | 远端输入立即暂停 3 秒 |
| 打开名单内银行应用 | 主控画面遮挡，远端点击无效 |
| 陌生设备首次请求 | 10 秒防诈骗提示，倒计时内不能允许 |
| 中转服务器 Key 被替换 | 连接失败并提示 Key 不匹配 |
| 抓包中转流量 | 只有密文 |
| 会话结束（无人值守） | 被控端自动锁屏 |

## 3. 界面删减清单

| 删减项 | 方式 | 关联 |
|---|---|---|
| 登录、账号、地址簿、分组 | LiteDesk 新 UI 不引用；hard option `hide-account-password-login` | `login.dart`、`address_book.dart`、`my_group.dart` 保留不删 |
| 摄像头查看 | `hide-toolbar-view-camera` | `view_camera_page.dart` |
| 远程打印机 | `hide-remote-printer-settings` | `printer_model.dart` |
| 帮助卡片、Powered by | `hide-help-cards`、`hide-powered-by-me` | |
| 服务器原始配置 | `hide-server-settings`，由“网络 → 中转服务器”替代 | |
| 文字聊天、切换角色等工具条项 | 新工具条不放入；旧 UI 可用 `hide-toolbar-*` | `toolbar.dart` |

## 4. 里程碑与排期（1 名 Flutter + 1 名 Rust 参考）

| 里程碑 | 范围 | 预估 |
|---|---|---|
| M0 基础 | `LITEDESK` 入口、主题令牌、品牌替换、hard options、CI 构建产物 | 1 周 |
| M1 v1.0 | F1 F2 F3 F6 F9 F10 F12 F16 F19 F22 + 会话工具条 + 设置（通用/安全/画质）；**防窥 PV1–PV10（F8、F28）**；安全 S1–S9、S11 | 9 周 |
| M2 v1.1 | F4 F5 F11 F14 F15 F17/F21/F29 F18 F25 F27；安全 S10 S12 S13 S14 | 7 周 |
| M3 v1.2 | F26 按键方案库、F23 MVP | 4 周 |
| M4 v2 | F7 手柄、F20 HDR、F24 超级屏、账号与同步 | 另行评估 |

## 5. 测试与验收

- 每个功能按上方“验收”逐项在真机执行；平台矩阵：Windows 10/11、macOS 14/15、Ubuntu 24.04（X11 + Wayland）、Android 13+。
- 网络矩阵：同局域网直连、跨网 NAT 直连、强制中转、切换中转。
- 回归：旧 RustDesk 客户端 ↔ LiteDesk 互连（协议兼容），尤其 F4、F7、F18 涉及协议或上限改动时。
- 自动化：Rust 单测放 `#[cfg(test)]`；Dart 单测放 `flutter/test/*_test.dart`；提交前运行 `tools/harness/verify.sh`。

## 6. 风险与待决

| 项 | 说明 | 建议 |
|---|---|---|
| 公共中转服务器 | RustDesk 公共服务器带宽有限、不提供 SLA | 正式使用必须自建 hbbs/hbbr |
| 上游合并 | 新 UI 独立目录 + hard options，冲突可控 | 每月合并一次上游 master |
| 许可证 | RustDesk 为 AGPL-3.0 | 分发 LiteDesk 必须同样开源并保留版权声明 |
| 商标/外观 | 不使用其他商业产品的名称、Logo、文案与图片 | 品牌、图标、插画全部原创 |
| 驱动类功能 | 手柄（ViGEm）、虚拟屏驱动需签名 | 放 P2，单独评估 |

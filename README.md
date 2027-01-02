# Pixora

Pixora 是面向 macOS 14+ 和 iPhone（iOS 17+）的原生复古掌机。应用内置模拟核心，游戏由玩家导入。在 Finder 或“文件”中用 Pixora 打开单个 ROM 会直接启动游戏。iPhone 游戏库的加号菜单支持选择整个文件夹，递归导入时会显示正在处理的文件名。游戏库的 **Continue Playing** 显示上次存档的实际画面，点一下即可回到该场景。


> **免责声明**：Pixora 不内置、也不分发任何受版权保护的游戏 ROM 文件。安装后请导入您合法拥有的本地游戏文件。

---

## 核心亮点（零配置、开箱即玩）

### 1. 内置 9 大生产级开源核心，支持的机种与格式
构建 `Pixora.app` (macOS) 与 `Pixora.ipa` (iPhone) 时自动编译并打包全部 **9 个成熟开源核心**，常见卡带游戏可直接运行：

| 机种 | 扩展名 | 内置打包核心 | 特性与 BIOS 需求 |
| --- | --- | --- | --- |
| **NES / Famicom** | `.nes` `.unf` `.fds` | **FCEUmm** | 卡带游戏可直接运行，FDS 磁盘需要另备兼容 BIOS |
| **SNES / Super Famicom** | `.sfc` `.smc` `.fig` `.swc` | **Snes9x** | Mode 7 / SuperFX / SA-1、免 BIOS |
| **Nintendo 64** | `.n64` `.z64` `.v64` | **ParaLLEl N64** | Angrylion 软件渲染，Metal 呈现画面、360° 模拟摇杆 + C 键 + Z 扳机、免 JIT / 免 BIOS |
| **Game Boy / GBC** | `.gb` `.gbc` | **Gambatte** | 精确时钟、RTC、5 套经典 DMG 配色、免 BIOS |
| **Game Boy Advance** | `.gba` | **VBA-Next** | **内置 HLE BIOS**、无需外部 BIOS 文件 |
| **Nintendo DS** | `.nds` | **melonDS** | **内置 FreeBIOS 免 BIOS**、双屏 5 种布局、**直接触屏/鼠标点击下屏**、麦克风吹气键 |
| **Sega Genesis / Mega Drive** | `.md` `.gen` `.smd` | **Genesis Plus GX** | YM2612 FM、6 键手柄、免 BIOS |
| **PlayStation 1** | `.chd` `.pbp` `.cue` `.iso` `.m3u` | **PCSX-ReARMed** | **内置 HLE BIOS**（也可放真实 BIOS 自动识别）、DualShock 双摇杆、免 JIT |
| **Master System / Game Gear** | `.sms` `.gg` | **Genesis Plus GX** | 免 BIOS |
| **PC Engine / TurboGrafx-16** | `.pce` | **Beetle PCE Fast** | 免 BIOS |
| **CHIP-8 / Super-CHIP** | `.ch8` `.c8` | **Pixora 内置 C11** | 零依赖内置 |

CUE 音轨与 M3U 多碟清单可连同文件夹或 ZIP 一起导入。ZIP 也可批量导入卡带。导入结果会显示新增、重复和失败的文件及原因。游戏自带的电池存档与即时存档分别保存。退出或切到后台时，自动存档会轮换保留最近两份，锁定的存档会继续保留。游戏详情里的 **Share Game Shortcut** 可生成按 ROM 内容识别的链接，另一台已导入同一 ROM 的设备也能用它续玩。

### 2. 完整掌机体验与差异化增强

- 在游戏详情的 **Launch Readiness** 查看缺失文件；启动遇到缺轨时选择含原始 CUE/M3U 的文件夹即可补回同一版本，沿用原来的存档。FDS 游戏可在这里选择自己的 8 KB BIOS。
- **Controllers & Skins** 可按机种、手柄分别保存按键和快存/快进快捷键。iPhone 暂停菜单的 **Display → Edit Touch Layout** 可拖动或缩放按键，分别记忆竖屏、横屏以及单款游戏的覆盖配置。
- 在系统 Spotlight 搜索游戏名称可以直接续玩。iPhone 连接支持独立画面的外接显示器时，DS 上屏在外接屏显示，下屏和触控留在手机，断开后自动恢复原布局。
- **存档版本历史**。在游戏的 Saves → Version History 查看旧进度。每款游戏最多保留 12 个不同的电池存档和 24 个即时存档版本。电池存档恢复后直接从卡带启动；即时存档恢复到新的手动槽位。共享文件夹同步会在覆盖前合并两端历史，独立导入同一份 ROM 也能找回对方的版本。
- **Relay Works**。13 张原创仪器面板插画，涵盖双踪示波器、磁带机、雷达和光学转台；可按机种选作 iPhone 面板或 Mac 边框。
- **Night Atlas**。13 个机种各有原创像素风景，默认用于离线封面、iPhone 触控面板和 Mac 屏幕边框。在 Controllers & Skins 或游戏暂停菜单的显示面板，可以分别指定每个机种的 iPhone 竖屏、横屏或 Mac 边框皮肤，未设置时沿用全局主题。
- **离线识别与金手指**。导入卡带时按内容匹配地区与修订版。文件名改过也能识别。导入结果提供开始、续玩及匹配代码入口，所有预置代码初始关闭。目录内有 10 个机种的预置代码，未收录的版本仍可手动录入。
- **原厂质感分机种 iPhone 掌机皮肤 + 4 套主题 + 自定义 `.pxskin` 导入**：基于 UIKit 原生多点触控，针对 **NES、SNES（四色 ABXY）、N64（真 360° 模拟摇杆 + 四向黄 C 键 + Z 扳机）、GB（DMG 灰白紫红）、GBC（葡萄紫）、GBA（靛蓝肩键）、Nintendo DS（双屏直触 + MIC 键）、Genesis（6 键）、PlayStation（△○×□ + L1/R1/L2/R2）** 打造专属外壳；内置 **Original Console / Midnight Stealth / Atomic Translucent / Minimalist Glass** 4 套皮肤风格并支持导入自定义 `.pxskin`/`.json` 皮肤包；支持按键缩放/透明度、横屏 DS 穿透触控、触觉反馈与手柄自动淡出。
- **P1–P4 手柄分配与交互式全键位重映射**：支持同时连接 1–4 个 PlayStation / Xbox / Switch / Backbone / MFi 手柄并自由分配玩家位、一键切换 **Nintendo A↔B / X↔Y 布局**、自定义每个手柄键位及 macOS 键盘交互式改键。
- **单游戏独立设置 + 自定义合集 + 批量管理**：可为每款游戏单独覆盖着色器、画面比例、DMG 配色、DS 分屏模式、快进倍率、启动自动读档与首选核心，并支持自定义合集分类、多选批量收藏/删除与右键/长按一键续玩最新存档。
- **全来源封面工作室**：自动匹配 No-Intro / Redump 官方高清封面，并支持 **自定义标题在线搜图预览、剪贴板粘贴、系统相册（PhotosPicker）与本地文件** 4 种换封面方式，按机种真实盒装比例展示书架。
- **跨设备 iCloud Drive / 共享文件夹双向同步与备份**：无需付费 Apple 开发者账号（免费侧载同样可用），Mac 与 iPhone 指向同一 iCloud Drive 文件夹即可自动双向同步电池存档（`.sav` + `.bak` 保护）、即时存档（`.pxstate`）、金手指、封面与皮肤，并支持一键本地全量快照备份。
- **专业级音频与存档体验**：支持 **遵循 iPhone 静音开关** 与 **与 Spotify / Apple Music / 播客混音播放**；暂停菜单内置 **实时即时存档缩略图快捷条**，配合 **24MB 实时回溯（Rewind）**、**最高 8x 快进**、**Hold-Lock 锁定 + 15Hz Turbo 连发**、**金手指**、**4 套解析级 Metal 着色器** 与 **一键截图**。
- **4 种零门槛导 ROM 方式**：本地文件/文件夹、macOS 拖拽、**内置局域网 Wi-Fi 浏览器拖拽传 ROM**、直链 URL 下载、`Inbox/` 启动自动扫描入库。

---

## 快速构建与测试

```bash
# 1. 运行内置 C11 核心测试（Linux / macOS 通用）
make test-c

# 2. 编译并验证全部生产级开源核心（Linux）
make test-prod-cores

# 3. 运行 Swift 核心与模拟测试（macOS）
make test-swift

# 4. 一键编译 9 核心并打包 macOS 独立应用 build/macos/Pixora.app
make app-macos

# 5. 一键编译 9 核心并打包 iPhone 侧载包 build/artifacts/Pixora-iOS-unsigned.ipa
make ipa-ios
```

完整安装与 iPhone 侧载指南（AltStore / SideStore / Sideloadly / Xcode）请参阅 [docs/INSTALL.md](docs/INSTALL.md)；架构设计请参阅 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

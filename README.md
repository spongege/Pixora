# Pixora

一款专为 **macOS** 与 **iPhone** 打造的原生轻量化复古游戏掌机应用，集多平台游戏模拟、本地游戏库管理、游戏内存档（SRAM）、即时存档（Save State）、Metal 硬件着色器与外接手柄支持于一体。

> **免责声明**：Pixora 不内置、也不分发任何受版权保护的游戏 ROM 或 BIOS 文件。安装后请使用您合法拥有的本地游戏文件自行导入。

---

## 核心特性

- **双平台原生统一体验**：基于 SwiftUI + Metal + AVAudioEngine 构建，支持 **macOS 14+** 与 **iPhone (iOS 17+)**，共享同一套核心逻辑与存档格式。
- **开箱即用的内置 C11 模拟核心 + 动态核心扩展**：
  - 内置零依赖 C11 核心：**NES**（Mapper 0/1/2/3/4/7）、**Game Boy / Game Boy Color**（ROM / MBC1 / MBC2 / MBC3 / MBC5）、**CHIP-8**。
  - 动态外部核心宿主（Libretro C ABI）：可按需将 `.dylib` / `.framework` 核心放入 `Cores/` 目录，扩展 **GBA、SNES、Sega Genesis / Mega Drive** 等更多机种。
- **完整存档系统**：
  - **游戏内存档（`.sav`）**：自动检测 SRAM 脏写并原子落盘，保留 `.bak` 防崩溃备份，支持导入与导出。
  - **即时存档（`.pxstate`）**：自带 ROM SHA-256 与核心 ID 校验、zlib 压缩封装与 PNG 截图缩略图；支持自动存档（Auto Save）、快速存档（Quick Save）、多手动槽位、重命名与锁定保护（防误覆盖/误删）。
  - **实时回溯（Rewind）**：内存有界环形缓冲区，随时回退操作。
- **性能与低延迟设计**：
  - 独立实时仿真线程（Mach `THREAD_TIME_CONSTRAINT_POLICY` + `mach_wait_until` 精准 60fps 节拍）。
  - 无锁 C11 SPSC 音频环形缓冲直连 `AVAudioSourceNode`，音频渲染回调零内存分配。
  - 统一内存零拷贝 Metal 纹理上传，内置 4 种硬件着色器：**Sharp Pixel**、**Retro CRT**、**Handheld LCD**、**Smooth**。
- **输入与操控**：
  - iPhone 端专用 UIKit 多点触控虚拟掌机手柄（支持方向键 8 向滑动、肩键与多键同按、触觉反馈），横屏透明悬浮，连接外接手柄时自动淡出。
  - macOS 端零延迟硬件键码映射（方向键 + Z/X/A/S/Q/E + Space 快进 + Tab 回溯 + F5/F8 快速存取档）。
  - 原生支持 PlayStation DualSense、Xbox、Nintendo Switch Pro / Joy-Con、Backbone 与 MFi 手柄。

---

## 目录结构

```text
Pixora/
├── Package.swift                 # SwiftPM 模块与测试配置
├── project.yml                   # XcodeGen 双平台工程配置 (Pixora-macOS / Pixora-iOS)
├── Makefile                      # 快捷构建与测试命令
├── AppResources/                 # macOS / iOS Info.plist 与 entitlements
├── Sources/
│   ├── PixoraCCores/             # 高性能 C11 核心（无锁音频环、CHIP-8、GB/GBC、NES、动态核心宿主）
│   ├── PixoraCore/               # 游戏库存储、ROM 头解析、ZIP 解压、存档管理、路径与设置
│   ├── PixoraEmulation/          # 模拟核心抽象、CoreRegistry、双缓冲帧交换、回溯与实时会话
│   ├── PixoraRenderAudio/        # Metal 着色器与渲染器、低延迟 AVAudioEngine 音频输出
│   ├── PixoraInput/              # 键盘映射、GCController 手柄管理、输入聚合与触觉反馈
│   └── PixoraApp/                # macOS & iPhone SwiftUI 界面（游戏库、运行界面、虚拟手柄、存档管理、设置）
├── Tests/
│   ├── CCoresTests/              # C11 核心单元测试（可在 Linux 与 macOS 直接运行）
│   └── PixoraCoreTests/          # Swift XCTest 单元测试套件
├── scripts/                      # macOS .app、iOS 未签名 .ipa 与 Xcode 工程生成脚本
└── docs/
    ├── ARCHITECTURE.md           # 架构设计与模块职责说明
    └── INSTALL.md                # macOS 与 iPhone 完整构建、侧载安装与 ROM 导入指南
```

---

## 快速构建与测试

```bash
# 1. 运行 C11 核心单元测试（Linux / macOS 通用）
make test-c

# 2. 运行 Swift 核心与模拟集成测试（macOS）
make test-swift

# 3. 打包 macOS 独立应用 build/macos/Pixora.app
make app-macos

# 4. 生成 Xcode 双平台工程 Pixora.xcodeproj（需安装 xcodegen）
make xcodegen

# 5. 构建未签名 iOS 侧载包 build/artifacts/Pixora-iOS-unsigned.ipa
make ipa-ios
```

详细的 **macOS 安装方法**、**iPhone 侧载教程（Xcode / AltStore / SideStore / Sideloadly / TrollStore）** 及 **ROM / 外部核心导入说明**，请参阅 [docs/INSTALL.md](docs/INSTALL.md)。
架构设计说明请参阅 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

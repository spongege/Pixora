# Pixora 安装与使用指南（macOS & iPhone）

Pixora 面向个人自用与测试，不依赖 App Store 上架即可在 **macOS 14+** 和 **iPhone (iOS 17+)** 上安装运行。

---

## 一、macOS 安装方式

### 方式 A：源码一键构建 `.app`（推荐）

#### 前置条件
- macOS 14.0 (Sonoma) 或更高版本（Apple Silicon 或 Intel）
- 已安装 Xcode 15.4+ 或 Xcode Command Line Tools（`xcode-select --install`）

#### 构建与运行步骤
```bash
git clone https://github.com/spongege/Pixora.git
cd Pixora

# 可选：先跑一遍 C11 与 Swift 单元测试
make test-c
make test-swift

# 构建 Release 版独立应用 bundle（自动完成 Ad-hoc 签名）
make app-macos

# 启动应用，或拖入 /Applications 目录长期使用
open build/macos/Pixora.app
cp -R build/macos/Pixora.app /Applications/
```

### 方式 B：通过 GitHub Actions 下载构建产物

如果仓库已启用 `.github/workflows/build.yml`，可在 GitHub 仓库的 **Actions → Build & Test Pixora → Artifacts** 中直接下载 `pixora-builds`，解压得到 `Pixora-macOS.zip`（包含 `Pixora.app`）和 `Pixora-iOS-unsigned.ipa`。

> **提示（macOS 首次打开未公证应用）**：如果从网络下载解压后系统提示“无法验证开发者”，可执行：
> ```bash
> xattr -cr /Applications/Pixora.app
> ```
> 或在 **系统设置 → 隐私与安全性** 中点击“仍要打开”。

### 方式 C：使用 Xcode 打开工程调试

```bash
brew install xcodegen
make xcodegen
open Pixora.xcodeproj
```
选择 Scheme **`Pixora-macOS`**，按 `⌘R` 运行。

---

## 二、iPhone 安装方式（侧载）

由于不走 App Store，iPhone 端支持以下任意一种主流侧载方式：

### 方式 1：Xcode 直连真机安装（最简单，有 Mac 时首选）

1. 在 Mac 上生成并打开 Xcode 工程：
   ```bash
   brew install xcodegen
   make xcodegen
   open Pixora.xcodeproj
   ```
2. 选中 Target **`Pixora-iOS`** → **Signing & Capabilities**：
   - 勾选 **Automatically manage signing**。
   - **Team** 选择你的 Apple ID（普通免费个人 Apple ID 即可，无需付费开发者账号）。
   - 如提示 Bundle Identifier 已被占用，将 `com.pixora.handheld` 改为你唯一的标识（例如 `com.yourname.pixora`）。
3. 用数据线（或同 Wi-Fi 网络配对）连接 iPhone，顶部设备列表选择你的 iPhone，点击 **Run (`⌘R`)**。
4. 首次安装后，在 iPhone 上打开：
   - **设置 → 隐私与安全性 → 开发者模式**（开启并重启一次，若未开启）
   - **设置 → 通用 → VPN 与设备管理** → 信任你的 Apple ID 开发者证书。

> **说明**：免费个人 Apple ID 签名有效期为 7 天，到期前重新在 Xcode 中点一次 `⌘R` 即可续期（游戏库与存档数据完整保留）。

---

### 方式 2：AltStore / SideStore 侧载 `.ipa`（支持自动续签）

1. 获取未签名 IPA：
   - 在 Mac 上本地构建：`make ipa-ios`，产物位于 `build/artifacts/Pixora-iOS-unsigned.ipa`。
   - 或从 GitHub Actions 的 `pixora-builds` 产物中直接下载 `Pixora-iOS-unsigned.ipa`。
2. **使用 SideStore（推荐，仅需首次连电脑，后续手机端无线自动续签）** 或 **AltStore**：
   - 将 `Pixora-iOS-unsigned.ipa` 通过隔空投送（AirDrop）或 iCloud 发送到 iPhone 的“文件”App。
   - 打开 **SideStore** 或 **AltStore** → **My Apps** → 点击左上角 **`+`** → 选择 `Pixora-iOS-unsigned.ipa`。
   - 等待签名安装完成后即可在桌面启动 Pixora。

---

### 方式 3：Sideloadly 侧载 `.ipa`（支持 Windows 与 macOS）

1. 在电脑上安装 [Sideloadly](https://sideloadly.io/) 并用数据线连接 iPhone。
2. 将 `Pixora-iOS-unsigned.ipa` 拖入 Sideloadly 窗口。
3. 输入你的 Apple ID，点击 **Start** 完成签名与安装。
4. 在 iPhone **设置 → 通用 → VPN 与设备管理** 中信任证书后即可运行。

---

### 方式 4：TrollStore 永久安装（仅限支持的 iOS 版本）

若设备已安装 TrollStore，直接将 `Pixora-iOS-unsigned.ipa` 分享至 TrollStore 即可永久签名安装，无 7 天有效期限制。

---

## 三、导入游戏 ROM 与管理存档

Pixora **不内置任何 ROM**。安装后可通过以下方式导入您合法拥有的游戏文件：

### 支持的格式
- **内置核心直接运行（零额外配置）**：
  - NES：`.nes`、`.unf`
  - Game Boy / Game Boy Color：`.gb`、`.gbc`
  - CHIP-8：`.ch8`、`.c8`
  - 压缩包：`.zip`（自动解压识别其中的 ROM）
- **通过外部动态核心扩展**：
  - GBA (`.gba`)、SNES (`.sfc` / `.smc`)、Sega Genesis / Mega Drive (`.md` / `.gen` / `.smd`)

### 导入方式
- **macOS**：
  - 点击顶部 **`+ Import ROMs`** 选择单个文件、ZIP 或整个文件夹；
  - 或直接将 ROM / ZIP / 文件夹 **拖拽到 Pixora 游戏库窗口**；
  - 或右键 ROM 文件选择“打开方式 → Pixora”。
- **iPhone**：
  - 点击游戏库右上角 **`+`**，从系统“文件”App / iCloud Drive / 本地下载中选择 ROM 或 ZIP；
  - 或在系统的“文件”App 中直接拷贝到 **`我的 iPhone → Pixora → ROMs`**，再于应用内导入；
  - 或通过 AirDrop 发送 ROM 并选择用 Pixora 打开。

### 安装可选外部核心（GBA / SNES / Mega Drive）
1. 在 **Settings → Emulation Cores** 中点击 **Install External Core (`.dylib`)** 选择对应平台的 ARM64 动态核心库（如 `mgba_libretro.dylib`、`snes9x_libretro.dylib`、`genesis_plus_gx_libretro.dylib`）；
2. 或直接放入数据目录的 `Cores/` 文件夹：
   - macOS：`~/Library/Application Support/Pixora/Cores/`
   - iPhone：`文件 App → 我的 iPhone → Pixora → Cores/`

### 数据与存档目录
- **macOS**：`~/Library/Application Support/Pixora/`（可在菜单栏 **Emulation → Open Pixora Data Folder** 一键打开）
- **iPhone**：`文件 App → 我的 iPhone → Pixora/`
  - `ROMs/` — 按机种分类托管的 ROM 文件
  - `Saves/Battery/` — 游戏内存档（`.sav` 与 `.sav.bak` 备份）
  - `Saves/States/` — 即时存档（`.pxstate` 与 `.png` 缩略图）
  - `Artwork/` — 自定义游戏封面
  - `BIOS/` — 可选外部核心所需的系统 BIOS
  - `Cores/` — 可选外部动态核心

---

## 四、默认快捷键与手柄说明

### macOS 默认键盘映射
| 掌机按键 | 默认按键 |
| --- | --- |
| 方向键 (D-Pad) | `↑` `↓` `←` `→` |
| A / B | `X` / `Z`（备用 `K` / `J`） |
| X / Y | `S` / `A` |
| L / R | `Q` / `E` |
| Start / Select | `Return` / `Backspace` |
| 快进 / 回溯（按住） | `Space` / `Tab` |
| 快速存档 / 快速读档 | `F5` / `F8`（或 `⌘S` / `⌘L`） |
| 暂停 / 菜单 | `Esc`（或 `⌘P`） |

### 外接手柄
通过蓝牙配对 PlayStation DualSense / DualShock、Xbox Wireless Controller、Nintendo Switch Pro / Joy-Con 或 Backbone / MFi 手柄后，Pixora 会自动接管输入，并在 iPhone 上自动淡化屏幕虚拟按键。

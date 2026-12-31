# Pixora 安装与使用指南（macOS & iPhone）

macOS 需要 14 或更高版本，iPhone 需要 iOS 17 或更高版本。应用包含模拟核心，玩家自行提供 ROM。卡带和单文件光盘镜像可直接导入，部分特殊格式如 FDS 还需要对应的固件。

## 一、macOS 安装方式

### 从 GitHub Releases 安装

1. 打开仓库的 **Releases**，下载与 Mac 芯片匹配的 ZIP。Apple 芯片对应 `Pixora-macOS-arm64.zip`，Intel 芯片对应 `Pixora-macOS-x86_64.zip`。
2. 同时下载 `SHA256SUMS.txt`。在下载目录运行 `shasum -a 256 Pixora-macOS-*.zip`，将输出与清单中同名文件的值逐字核对。
3. 解压，把 `Pixora.app` 拖入“应用程序”。发行包使用临时签名，未经过 Apple 公证。如果系统策略要求开发者签名，可用下方源码构建方式在自己的 Mac 上运行。
4. 在 Finder 中选中自己的 ROM，使用“打开方式 → Pixora”。批量管理时，从游戏库选择 **Import ROMs**。两种方式都会按内容去重。

### 方式 B：Mac 本机源码一键打包（自动编译并内置 9 核心）

前置条件：macOS 14.0+、Xcode 15.4+ 或 完整 Xcode 工具链。

```bash
git clone https://github.com/spongege/Pixora.git
cd Pixora

# 自动拉取并编译 9 个生产级核心，打包并签名 build/macos/Pixora.app
make app-macos

# 启动或安装到 /Applications
open build/macos/Pixora.app
cp -R build/macos/Pixora.app /Applications/
```

### 方式 C：使用 Xcode 调试运行

```bash
brew install xcodegen
make cores-macos
make xcodegen
open Pixora.xcodeproj
```
选择 Scheme **`Pixora-macOS`** 按 `⌘R`，Xcode 构建脚本会自动将 9 个核心嵌入并签名进 `Pixora.app/Contents/Frameworks/`。

---

## 二、iPhone 安装方式（侧载，全核心自动签名）

所有 9 个 iOS 生产核心都会打包为标准 `.framework` 嵌入在 `Pixora.app/Frameworks/` 中，侧载时使用所选工具和开发者身份对应用与嵌入框架一起签名，安装后直接可玩全部 13 大机种。

### 方式 1：AltStore / SideStore 无线侧载（最推荐，支持手机端自动续签）

1. 获取 `Pixora-iOS-unsigned.ipa`：
   - 从 v0.4.0 或之后的 GitHub Release 直接下载同名 IPA，用自己的开发者身份侧载；
   - 或在 Mac 上执行 `make ipa-ios` 本地生成（位于 `build/artifacts/Pixora-iOS-unsigned.ipa`）。
2. 通过 AirDrop 或 iCloud 将 `Pixora-iOS-unsigned.ipa` 发送到 iPhone 的“文件” App。
3. 打开 **SideStore**（推荐，后续手机端无线自动续签）或 **AltStore** → **My Apps** → **`+`** → 选择 `Pixora-iOS-unsigned.ipa`。
4. 等待自动签名与安装完成后即可在桌面打开 Pixora。

### 方式 2：Xcode 直连真机安装（有 Mac 时最快捷）

```bash
brew install xcodegen
make cores-ios
make xcodegen
open Pixora.xcodeproj
```
1. 选中 Target **`Pixora-iOS`** → **Signing & Capabilities**：
   - 勾选 **Automatically manage signing**，**Team** 选择你的普通免费 Apple ID。
   - 若提示 Bundle ID 被占用，将 `com.pixora.handheld` 改为唯一标识（如 `com.yourname.pixora`）。
2. 连接 iPhone，选择你的真机并按 **`⌘R`**（构建脚本会自动嵌入并签名全部 9 个 `.framework` 核心）。
3. 首次安装后在 iPhone **设置 → 隐私与安全性 → 开发者模式** 开启开发者模式，并在 **设置 → 通用 → VPN 与设备管理** 中信任证书。

### 方式 3：Sideloadly（Windows / macOS 通用）

1. 安装 [Sideloadly](https://sideloadly.io/) 并用数据线连接 iPhone。
2. 拖入 `Pixora-iOS-unsigned.ipa`，登录 Apple ID，点击 **Start** 完成安装。
3. 在 iPhone **设置 → 通用 → VPN 与设备管理** 信任证书后启动。

---

## 三、导入游戏 ROM（4 种零门槛方式）

1. **Wi-Fi 浏览器传 ROM（iPhone 最方便，免数据线）**：
   - 点击游戏库右上角 **Wi-Fi 图标** → **Start Wi-Fi Transfer Server**；
   - 在同一 Wi-Fi 下的电脑浏览器打开显示的 `http://192.168.x.x:8088`，直接把 ROM 或 `.zip` 拖进网页，手机端游戏库秒级出现并自动匹配封面。
2. **文件选择器 / 拖拽 / AirDrop**：
   - macOS 直接将 ROM / ZIP / 文件夹拖入游戏库窗口，或点 **`+ Import ROMs`**；
   - iPhone 点右上角 **`+`** 从“文件” App 导入，或通过 AirDrop 发送 ROM 选择用 Pixora 打开。
3. **自动扫描 `Inbox/` 文件夹**：
   - 在 iPhone 系统“文件” App 中把 ROM 放进 **`我的 iPhone → Pixora → Inbox`**，回到 Pixora 自动入库。
4. **直链 URL 下载**：
   - 在 **Wi-Fi / URL** 面板中粘贴直链（如开源自制游戏 `.zip` / `.gba` / `.nes`）即可直接下载并导入。

---

光盘游戏可选择包含 `.cue` 与所有轨道的文件夹。多碟游戏以 `.m3u` 作为入口，并保留子目录结构。游戏提示换碟时，打开暂停菜单，在 **Disc** 中选择所需的光盘，然后继续游戏。相同目录也可以压缩成 ZIP 后导入；单个轨道超过 128 MB 时请导入文件夹。**Details** 会列出缺失的文件名。导入完成后可移走原目录。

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
| 截图 | `⇧⌘3` |
| 暂停 / 掌机菜单 | `Esc`（或 `⌘P`） |

### 蓝牙手柄
支持 PlayStation DualSense / DualShock、Xbox Wireless Controller、Nintendo Switch Pro / Joy-Con、Backbone 与 MFi 手柄；配对后自动映射，且 Home 键直接呼出掌机暂停网格菜单。

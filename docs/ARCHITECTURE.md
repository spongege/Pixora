# Pixora 技术架构设计

Pixora 采用清晰的分层模块化架构，兼顾 **低延迟仿真性能**、**内置核心与固定版本的上游核心** 与 **macOS / iPhone 双平台代码复用**。

## 1. 模块依赖关系

```text
                ┌─────────────────────────┐
                │        PixoraApp        │  SwiftUI 双平台界面 (macOS / iPhone)
                └────┬──────┬──────┬──────┘
                     │      │      │
       ┌─────────────┘      │      └──────────────┐
       ▼                    ▼                     ▼
┌──────────────┐   ┌──────────────────┐   ┌──────────────┐
│ PixoraInput  │   │PixoraRenderAudio │   │PixoraEmulation│
│ 键盘/手柄/触控│   │ Metal + AVAudio  │   │ 实时会话/核心 │
└──────┬───────┘   └────────┬─────────┘   └──────┬───────┘
       │                    │                    │
       │                    └─────────┬──────────┤
       ▼                              ▼          ▼
┌──────────────────────────────┐  ┌──────────────────────┐
│          PixoraCore          │  │     PixoraCCores     │
│ 模型/库/导入/ZIP/存档/设置    │  │ C11 核心/无锁环/宿主  │
└──────────────────────────────┘  └──────────────────────┘
```

## 2. 核心子系统说明

### `PixoraCCores` (C11)
内置核心、音频缓冲与动态核心宿主采用 C11。各上游核心保留自己的 C 或 C++ 实现和编译选项。
- `px_ring_buffer.c`：基于 C11 `<stdatomic.h>` 的无锁单生产者单消费者（SPSC）立体声环形缓冲区，直接提供交错 `int16_t` 写入与分离 `float` 平面读取。
- `px_chip8.c`：CHIP-8 / Super-CHIP 核心（64x32 / 128x64 双分辨率、440Hz 方波音频、状态序列化）。
- `gb/`（拆分为 `gb_internal.h`、`px_gb_mmu.c`、`px_gb_cpu.c`、`px_gb_ppu.c`、`px_gb_apu.c`、`px_gb.c`）：完整 LR35902 CPU、DMG & CGB 双模式 PPU（双 VRAM 组、CGB 15-bit 调色板、OAM/HDMA）、4 声道 APU、MBC1/2/3/5 与电池 SRAM 脏标记。
- `nes/`（拆分为 `nes_internal.h`、`px_nes_mappers.c`、`px_nes_cpu.c`、`px_nes_ppu.c`、`px_nes_apu.c`、`px_nes.c`）：6502 CPU、2C02 PPU（NTSC 64 色调色板、滚动、8x8/8x16 精灵、Sprite-0 碰撞、VBlank NMI）、2A03 APU、Mapper 0/1/2/3/4(MMC3 扫描线 IRQ)/7 与 8KB 电池 PRG-RAM。
- `px_libretro_host.c`：动态加载外部 `.dylib` / `.framework` 核心的轻量化宿主，自动完成 `XRGB8888` / `RGB565` / `0RGB1555` 到 `BGRA8888` 的像素格式转换、音频入环、手柄轮询与存档桥接。

### `PixoraCore` (Swift)
- `ConsoleSystem`：机种定义、分辨率、宽高比、控制器布局配置与文件扩展名/ROM 头特征自动识别。
- `ROMHeaderParser` & `ZipExtractor`：基于 Apple `CryptoKit`（SHA-256 去重）与 `Compression`（零依赖 Store/Deflate 解压，带路径穿越防护与大小上限）。
- `DiscSet` 从 M3U 和 CUE 解析相对路径。导入器把清单和音轨作为一个游戏提交，核心通过宿主的换碟接口切换已导入的光盘。
- `LibraryStore`：Swift `actor` 实现的线程安全本地游戏库，JSON 原子写入。
- `SaveManager`：
  - 游戏内电池存档（`.sav`）：写入前自动轮转 `.sav.bak` 单份备份。
  - 即时存档（`.pxstate`）：二进制信封 `PXST` 魔数 + 版本 + JSON 元数据（机种/核心 ID/ROM SHA-256/未压缩尺寸）+ zlib 压缩状态体，并独立保存 PNG 缩略图与锁定状态。新一代状态和图片写入后再原子替换索引，保留最近两次自动存档。

### `PixoraEmulation` (Swift)
- `EmulatorCore` 协议统一封装内置与外部动态核心。
- `CoreRegistry` 自动扫描内置核心及 `Cores/`、`App.app/Contents/Frameworks/` 中的外部动态核心。
- `FrameExchange` 使用 `os_unfair_lock` 保护最新的像素缓冲和帧序号，Metal 仅在帧序号更新时上传纹理。
- `RealTimeClock` 通过 Mach `THREAD_TIME_CONSTRAINT_POLICY` 与 `mach_wait_until` 实现低抖动 60fps 帧节拍；快进模式下连续步进多帧但仅上传最终帧，节省 GPU 带宽。
- `RewindBuffer` 以默认 24 MiB 总量上限保存定期快照，支持按住回溯。

### `PixoraRenderAudio` (Swift + Metal + AVAudioEngine)
- `MetalShaders` 在运行时从内联 MSL 源码编译，不依赖外部 `.metallib` 构建管线，实现 4 套着色器：
  - `Sharp Pixel`：基于 `fwidth` 的抗锯齿锐利像素采样，非整数缩放下依然边缘清晰。
  - `Retro CRT`：亮度调制三点扫描线光束 + RGB 磷光条纹 + 轻度暗角。
  - `Handheld LCD`：基于解析积分的像素点阵间隙覆盖率，避免莫尔条纹闪烁。
  - `Smooth`：平滑双线性缩放。
- `AudioOutputEngine` 使用 `AVAudioSourceNode` 直接读取 C11 无锁环缓冲，带启动预填充（Priming）防爆音、路由变更与中断自动恢复。

### `PixoraInput` & `PixoraApp` (Swift + SwiftUI / UIKit / AppKit)
- `InputAggregator` 聚合键盘、iPhone 虚拟多点触控、持续按键（Sustain）与 `GCController` 硬件手柄。
- iPhone 端 `VirtualHandheldPad` 直接基于 `UIView` (`isMultipleTouchEnabled = true`) 实现 3x3 方向键斜向滚动与多键并发触发，无 SwiftUI 手势识别延迟。
- macOS 端 `MacKeyCaptureView` 直接接管 `NSView` 第一响应者事件，将按键状态直接交给输入聚合器。

# iPodTune

一款专为 **macOS** 打造的原生 iPod 音乐格式转换应用（SwiftUI + Apple AudioToolbox / FFmpeg），覆盖 **2001 年初代 iPod 1G (Scroll Wheel) 至 2019 年终代 iPod touch 7G** 全系列共 **21 款细分型号**。

## 核心特性

- **全 21 款 iPod 官方音频规格数据库**：涵盖 Classic / 初代（1G–7G，含 3G 四触控键、4G 单色屏、iPod photo、5G Video）、iPod mini（1G–2G）、iPod nano（1G–7G）、iPod shuffle（1G–4G）、iPod touch（1G–7G）。
- **机型专属矢量示意图**：切换左侧机型时，主区域实时切换为对应 iPod 的高辨识度矢量机身图。
- **硬件安全护栏**：自动禁用目标机型不支持的格式（例如 iPod 1G/2G、shuffle 1G/2G 禁用 ALAC；shuffle 1G 禁用 AIFF），并自动锁定安全采样率与位深（传统硬件严格 16-bit/44.1kHz，touch 7G 可选 24-bit/48kHz）。
- **智能专辑封面处理**：
  - 导入歌曲时，若当前所选 iPod 支持彩屏显示，队列图标直接展示高清专辑封面；
  - 彩屏机型自动将封面优化为 ≤ 500×500（iPod photo）或 ≤ 600×600 Baseline JPEG；
  - 无屏/单色屏古老机型默认剥离封面以节省宝贵空间。
- **Apple 原生高品质编码**：优先调用 macOS AudioToolbox AAC 编码器（`aac_at`），支持 ALAC、AAC、MP3（ID3v2.3）、AIFF、WAV，支持原生兼容歌曲零损耗直通复制及一键导入 Apple Music。

## 环境要求

- macOS 14.0+（Apple Silicon / Intel）
- Xcode 16+ / Swift 6.0+
- [FFmpeg](https://ffmpeg.org/)（通过 Homebrew 安装：`brew install ffmpeg`）

## 运行测试与构建应用

```bash
# 运行全部单元测试与端到端真实转码测试
swift test

# 一键编译并打包独立 macOS 应用 build/iPodTune.app
./Scripts/build_app.sh

# 启动应用
open build/iPodTune.app
```

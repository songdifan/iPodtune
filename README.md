# iPodTune

一款专为 **macOS** 打造的原生 iPod 音乐格式转换应用（SwiftUI + Apple AudioToolbox / FFmpeg），覆盖 **2001 年初代 iPod 1G (Scroll Wheel) 至 2019 年终代 iPod touch 7G** 全系列共 **21 款细分型号**。

## 界面预览

### 浅色模式（FFmpeg 已就绪）
![iPodTune 浅色模式界面预览](docs/images/preview-light.png)

### 深色模式（FFmpeg 未安装警示与一键安装）
![iPodTune 深色模式界面预览](docs/images/preview-dark.png)

## 核心特性

- **全 21 款 iPod 官方音频规格数据库**：涵盖 Classic / 初代（1G–7G，含 3G 四触控键、4G 单色屏、iPod photo、5G Video）、iPod mini（1G–2G）、iPod nano（1G–7G）、iPod shuffle（1G–4G）、iPod touch（1G–7G）。
- **可折叠左侧机型边栏与机型专属示意图**：左侧按设备大类折叠展示，支持快速检索；切换机型或插入真机时，展示对应型号及颜色的 Mac 原生高清机型图标。
- **免磁盘模式直连同步与防弹窗**：支持无需手动开启磁盘模式直接识别并同步经典 iPod、阻止插入时自动弹出访达管理页；支持 Mac 端内置试听播放、试听进度同步到 iPod（自动覆盖更新「继续播放」播放列表，支持安全断开时自动同步）、按歌手/专辑分类浏览与排序、M4A 内嵌标签补全与一键修复，以及设备曲库单曲/按歌手/按专辑安全删除（带二次确认与数据库自动备份）。
- **FFmpeg 转码引擎检测与一键安装（v1.4.0）**：右侧转换格式模板栏实时检测本机 FFmpeg / ffprobe 状态（已安装显示绿色对勾、路径与版本号；未安装显示红色叉号与无法转码警示），并提供「一键安装」按钮（自动通过 Homebrew 安装并展示实时进度；未安装 Homebrew 时自动打开终端安装脚本），安装完成后无需重启即可生效。
- **硬件安全护栏**：自动禁用目标机型不支持的格式（例如 iPod 1G/2G、shuffle 1G/2G 禁用 ALAC；shuffle 1G 禁用 AIFF），并自动锁定安全采样率与位深（传统硬件严格 16-bit/44.1kHz，touch 7G 可选 24-bit/48kHz）。
- **智能专辑封面处理**：
  - 导入歌曲时，若当前所选 iPod 支持彩屏显示，队列图标直接展示高清专辑封面；
  - 彩屏机型自动将封面优化为 ≤ 500×500（iPod photo）或 ≤ 600×600 Baseline JPEG；
  - 无屏/单色屏古老机型默认剥离封面以节省宝贵空间。
- **Apple 原生高品质编码与浅/深色双模式**：优先调用 macOS AudioToolbox AAC 编码器（`aac_at`），支持 ALAC、AAC、MP3（ID3v2.3）、AIFF、WAV，支持原生兼容歌曲零损耗直通复制、自定义转换缓存位置及同步保存副本到 Mac；界面自动跟随 macOS 系统浅色/深色外观切换。

## 环境要求

- macOS 14.0+（Apple Silicon / Intel）
- Xcode 16+ / Swift 6.0+（仅源码编译时需要）
- [FFmpeg](https://ffmpeg.org/)（支持在应用右侧「FFmpeg 转码引擎」一键检测与一键安装，或手动通过 Homebrew 运行 `brew install ffmpeg`）

## 运行测试与构建应用

```bash
# 运行全部单元测试与端到端真实转码测试
swift test

# 一键编译并打包独立 macOS 应用 build/iPodTune.app
./Scripts/build_app.sh

# 启动应用
open build/iPodTune.app
```

## 下载使用

可直接前往 [GitHub Releases](https://github.com/songdifan/iPodtune/releases) 下载最新打包的 `iPodTune-v*-macOS-arm64.zip`，解压后拖入「应用程序」即可使用。

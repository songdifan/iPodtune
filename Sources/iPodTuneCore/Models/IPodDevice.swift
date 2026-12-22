import Foundation

/// iPod 产品线分组
public enum IPodFamily: String, CaseIterable, Identifiable, Codable, Sendable {
    case classic = "经典全尺寸 / Classic"
    case mini = "iPod mini"
    case nano = "iPod nano"
    case shuffle = "iPod shuffle"
    case touch = "iPod touch"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .classic: return "ipod"
        case .mini: return "ipod"
        case .nano: return "ipod"
        case .shuffle: return "ipodshuffle.gen4"
        case .touch: return "ipodtouch"
        }
    }
}

/// 屏幕与专辑封面支持能力
public enum IPodScreenCapability: String, Codable, Sendable {
    case none = "无屏"
    case monochrome = "单色屏"
    case color = "彩屏"

    public var supportsArtwork: Bool {
        self == .color
    }
}

/// iPod 官方支持的输出音频格式
public enum OutputAudioFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case aac = "AAC"
    case alac = "ALAC"
    case mp3 = "MP3"
    case aiff = "AIFF"
    case wav = "WAV"

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .aac, .alac: return "m4a"
        case .mp3: return "mp3"
        case .aiff: return "aiff"
        case .wav: return "wav"
        }
    }

    public var displayName: String {
        switch self {
        case .aac: return "AAC (.m4a)"
        case .alac: return "ALAC 无损 (.m4a)"
        case .mp3: return "MP3 (.mp3)"
        case .aiff: return "AIFF 无压缩 (.aiff)"
        case .wav: return "WAV 无压缩 (.wav)"
        }
    }

    public var shortDescription: String {
        switch self {
        case .aac: return "Apple 原生高效编码，音质与续航最佳平衡"
        case .alac: return "Apple 无损压缩，保留 CD 级原始音质"
        case .mp3: return "最古老的通用格式，兼容全部 1G–7G 固件"
        case .aiff: return "无压缩 PCM，完整保留 ID3 标签与封面"
        case .wav: return "标准无压缩 PCM，最基础的硬件兼容无损"
        }
    }

    public var isLossless: Bool {
        switch self {
        case .alac, .aiff, .wav: return true
        case .aac, .mp3: return false
        }
    }

    public var supportsBitrateSelection: Bool {
        self == .aac || self == .mp3
    }

    public var supportsEmbeddedArtwork: Bool {
        self != .wav
    }
}

/// 单款 iPod 机型的完整官方音频规格
public struct IPodDevice: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let family: IPodFamily
    public let name: String
    public let subtitle: String
    public let releaseYears: String
    public let screen: IPodScreenCapability
    public let supportedFormats: [OutputAudioFormat]
    public let maxBitDepth: Int
    public let supportedSampleRates: [Int]
    public let minAACBitrate: Int
    public let maxAACBitrate: Int
    public let minMP3Bitrate: Int
    public let maxMP3Bitrate: Int
    public let maxArtworkDimension: Int?
    public let defaultFormat: OutputAudioFormat
    public let defaultBitrate: Int
    public let defaultSampleRate: Int
    public let aacNote: String
    public let alacNote: String
    public let hardwareNotes: String

    public init(
        id: String,
        family: IPodFamily,
        name: String,
        subtitle: String,
        releaseYears: String,
        screen: IPodScreenCapability,
        supportedFormats: [OutputAudioFormat],
        maxBitDepth: Int,
        supportedSampleRates: [Int],
        minAACBitrate: Int,
        maxAACBitrate: Int,
        minMP3Bitrate: Int,
        maxMP3Bitrate: Int,
        maxArtworkDimension: Int?,
        defaultFormat: OutputAudioFormat,
        defaultBitrate: Int,
        defaultSampleRate: Int,
        aacNote: String,
        alacNote: String,
        hardwareNotes: String
    ) {
        self.id = id
        self.family = family
        self.name = name
        self.subtitle = subtitle
        self.releaseYears = releaseYears
        self.screen = screen
        self.supportedFormats = supportedFormats
        self.maxBitDepth = maxBitDepth
        self.supportedSampleRates = supportedSampleRates
        self.minAACBitrate = minAACBitrate
        self.maxAACBitrate = maxAACBitrate
        self.minMP3Bitrate = minMP3Bitrate
        self.maxMP3Bitrate = maxMP3Bitrate
        self.maxArtworkDimension = maxArtworkDimension
        self.defaultFormat = defaultFormat
        self.defaultBitrate = defaultBitrate
        self.defaultSampleRate = defaultSampleRate
        self.aacNote = aacNote
        self.alacNote = alacNote
        self.hardwareNotes = hardwareNotes
    }

    public var supportsALAC: Bool { supportedFormats.contains(.alac) }
    public var supportsAIFF: Bool { supportedFormats.contains(.aiff) }
    public var supportsArtwork: Bool { screen.supportsArtwork }
    public var maxSampleRate: Int { supportedSampleRates.max() ?? 44100 }

    public var specBadgeSummary: String {
        let rateStr = maxSampleRate >= 48000 ? "48kHz" : "44.1kHz"
        let alacStr = supportsALAC ? "支持 ALAC" : "无 ALAC"
        return "\(releaseYears) · \(maxBitDepth)-bit · \(rateStr) · \(alacStr)"
    }

    public func supports(format: OutputAudioFormat) -> Bool {
        supportedFormats.contains(format)
    }

    /// 针对所选格式返回安全允许的比特率档位（kbps）
    public func allowedBitrates(for format: OutputAudioFormat) -> [Int] {
        switch format {
        case .aac:
            return [128, 160, 192, 256, 320].filter { $0 >= minAACBitrate && $0 <= maxAACBitrate }
        case .mp3:
            return [128, 192, 256, 320].filter { $0 >= minMP3Bitrate && $0 <= maxMP3Bitrate }
        case .alac, .aiff, .wav:
            return []
        }
    }

    /// 安全允许的位深选项
    public var allowedBitDepths: [Int] {
        maxBitDepth >= 24 ? [16, 24] : [16]
    }
}

/// 2001 初代 – 2019 终代，全 20 组官方 iPod 机型数据库
public enum IPodCatalog {
    public static let allDevices: [IPodDevice] = [
        // MARK: - A. 经典全尺寸系列
        IPodDevice(
            id: "ipod-1g-scroll",
            family: .classic,
            name: "iPod 1G (Scroll Wheel)",
            subtitle: "初代机械滚轮 · FireWire 5/10GB",
            releaseYears: "2001",
            screen: .monochrome,
            supportedFormats: [.mp3, .aac, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 16,
            maxMP3Bitrate: 320,
            maxArtworkDimension: nil,
            defaultFormat: .mp3,
            defaultBitrate: 320,
            defaultSampleRate: 44100,
            aacNote: "16–320k (需固件 ≥1.3)",
            alacNote: "不支持",
            hardwareNotes: "史上首款 iPod。原厂 1.0 固件仅支持 MP3/AIFF/WAV，升级固件 1.3–1.5 后才支持 AAC；绝不支持 ALAC。单色屏无封面，建议剥离封面省空间。"
        ),
        IPodDevice(
            id: "ipod-2g-touchwheel",
            family: .classic,
            name: "iPod 2G (Touch Wheel)",
            subtitle: "触摸滚轮 · 10/20GB",
            releaseYears: "2002",
            screen: .monochrome,
            supportedFormats: [.mp3, .aac, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 16,
            maxMP3Bitrate: 320,
            maxArtworkDimension: nil,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k (需固件 ≥1.3)",
            alacNote: "不支持",
            hardwareNotes: "首款官方支持 Windows 的 iPod。与 1G 共享 1.x 固件线，官方不支持 ALAC；推荐 MP3 320k 或 AAC 256k。"
        ),
        IPodDevice(
            id: "ipod-3g-dock",
            family: .classic,
            name: "iPod 3G (Dock Connector)",
            subtitle: "四触控键 · 10–40GB",
            releaseYears: "2003",
            screen: .monochrome,
            supportedFormats: [.aac, .mp3, .alac, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 16,
            maxMP3Bitrate: 320,
            maxArtworkDimension: nil,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k (原生)",
            alacNote: "支持 (需固件 ≥2.2)",
            hardwareNotes: "首款 30-pin Dock 接口与原生 AAC 机型。固件 2.2+ 加入 ALAC，但硬盘缓存较小，日常推荐 AAC 256k 或严格 16-bit/44.1kHz ALAC。"
        ),
        IPodDevice(
            id: "ipod-4g-clickwheel",
            family: .classic,
            name: "iPod 4G (Click Wheel 单色)",
            subtitle: "含 U2 单色版 / HP+iPod · 20/40GB",
            releaseYears: "2004",
            screen: .monochrome,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 16,
            maxMP3Bitrate: 320,
            maxArtworkDimension: nil,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k",
            alacNote: "支持 (原生)",
            hardwareNotes: "首款搭载 Click Wheel 的全尺寸 iPod。出厂原生支持 ALAC，单色屏不支持专辑封面，可剥离封面节省硬盘空间。"
        ),
        IPodDevice(
            id: "ipod-4g-photo",
            family: .classic,
            name: "iPod photo / 4G Color",
            subtitle: "首款彩屏封面 · 含 U2/哈利波特版",
            releaseYears: "2004–2005",
            screen: .color,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 32,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 500,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k",
            alacNote: "支持",
            hardwareNotes: "史上首款支持彩色屏幕与专辑封面显示的 iPod。早期彩屏内存有限，封面建议严格优化为 ≤ 500×500 Baseline JPEG。"
        ),
        IPodDevice(
            id: "ipod-5g-video",
            family: .classic,
            name: "iPod 5G / 5.5G (Video)",
            subtitle: "Wolfson DAC · 30/60/80GB",
            releaseYears: "2005–2006",
            screen: .color,
            supportedFormats: [.alac, .aac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100, 48000],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 16,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 600,
            defaultFormat: .alac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k",
            alacNote: "支持",
            hardwareNotes: "经典 Wolfson WM8758 DAC，发烧友与改卡玩家最爱。16-bit/44.1kHz ALAC 体验最佳，封面规范化为 ≤ 600×600 Baseline JPEG。"
        ),
        IPodDevice(
            id: "ipod-classic-6g-7g",
            family: .classic,
            name: "iPod classic 6G / 6.5G / 7G",
            subtitle: "全金属面板 · 80/120/160GB",
            releaseYears: "2007–2009",
            screen: .color,
            supportedFormats: [.alac, .aac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100, 48000],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 16,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 600,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k",
            alacNote: "支持",
            hardwareNotes: "终代全金属经典款，Cirrus Logic DAC。严格限制 16-bit，直接同步 24-bit ALAC 会被拒或播放跳轨；AAC 256k 兼顾音质与超长续航。"
        ),

        // MARK: - B. iPod mini 系列
        IPodDevice(
            id: "ipod-mini-1g",
            family: .mini,
            name: "iPod mini 1G",
            subtitle: "初代微硬盘 · 4GB",
            releaseYears: "2004",
            screen: .monochrome,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 32,
            maxMP3Bitrate: 320,
            maxArtworkDimension: nil,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k",
            alacNote: "支持 (需固件 ≥1.1)",
            hardwareNotes: "4GB 微硬盘，可轻松改装 CF/SD 卡。出厂早于 ALAC，需更新固件至 1.1+ 方可播放 ALAC；单色屏无封面。"
        ),
        IPodDevice(
            id: "ipod-mini-2g",
            family: .mini,
            name: "iPod mini 2G",
            subtitle: "长续航微硬盘 · 4/6GB",
            releaseYears: "2005",
            screen: .monochrome,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 32,
            maxMP3Bitrate: 320,
            maxArtworkDimension: nil,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k",
            alacNote: "支持 (原生)",
            hardwareNotes: "续航提升至 18 小时，出厂原生支持 ALAC。未改卡建议 AAC 256k，改大容量 SD 卡可放心使用 16-bit/44.1kHz ALAC。"
        ),

        // MARK: - C. iPod nano 系列
        IPodDevice(
            id: "ipod-nano-1g",
            family: .nano,
            name: "iPod nano 1G",
            subtitle: "黑白亚克力 · Wolfson DAC · 1–4GB",
            releaseYears: "2005",
            screen: .color,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 16,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 600,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k",
            alacNote: "支持",
            hardwareNotes: "首款闪存彩屏 nano，搭载 Wolfson DAC。机身容量小（1/2/4GB），推荐 AAC 192–256k。"
        ),
        IPodDevice(
            id: "ipod-nano-2g",
            family: .nano,
            name: "iPod nano 2G",
            subtitle: "全铝多彩机身 · 2/4/8GB",
            releaseYears: "2006",
            screen: .color,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 16,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 600,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k",
            alacNote: "支持",
            hardwareNotes: "全铝一体机身，24 小时续航。严格 16-bit/44.1kHz。"
        ),
        IPodDevice(
            id: "ipod-nano-3g",
            family: .nano,
            name: "iPod nano 3G (胖子版)",
            subtitle: "宽屏 Cover Flow · 4/8GB",
            releaseYears: "2007",
            screen: .color,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 16,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 600,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k",
            alacNote: "支持",
            hardwareNotes: "经典矮胖视频版，支持 Cover Flow 封面浏览，开启封面规范化可显著提升滑动流畅度。"
        ),
        IPodDevice(
            id: "ipod-nano-4g",
            family: .nano,
            name: "iPod nano 4G",
            subtitle: "修长弧面屏 · 8/16GB",
            releaseYears: "2008",
            screen: .color,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 16,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 600,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k",
            alacNote: "支持",
            hardwareNotes: "弧面铝制修长机身，8/16GB 闪存，支持摇动换歌；日常推荐 AAC 256k，无损严格限制 16-bit/44.1kHz。"
        ),
        IPodDevice(
            id: "ipod-nano-5g",
            family: .nano,
            name: "iPod nano 5G (摄像版)",
            subtitle: "修长弧面屏 · 摄像头与 FM · 8/16GB",
            releaseYears: "2009",
            screen: .color,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100, 48000],
            minAACBitrate: 16,
            maxAACBitrate: 320,
            minMP3Bitrate: 16,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 600,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "16–320k",
            alacNote: "支持",
            hardwareNotes: "抛光阳极氧化铝机身，配备摄像镜头、FM 收音机与扬声器；原生支持 16-bit/44.1–48kHz AAC/ALAC/MP3/AIFF/WAV，日常推荐 AAC 256k 或 16-bit ALAC。"
        ),
        IPodDevice(
            id: "ipod-nano-6g",
            family: .nano,
            name: "iPod nano 6G (触屏夹子)",
            subtitle: "方形多点触控 · 8/16GB",
            releaseYears: "2010",
            screen: .color,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 8,
            maxAACBitrate: 320,
            minMP3Bitrate: 8,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 600,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "8–320k",
            alacNote: "支持",
            hardwareNotes: "超小巧方形触屏夹子（可配表带）。低功耗移动芯片，严格 16-bit/44.1kHz。"
        ),
        IPodDevice(
            id: "ipod-nano-7g",
            family: .nano,
            name: "iPod nano 7G (蓝牙大屏)",
            subtitle: "Lightning · 唯一内置蓝牙 · 16GB",
            releaseYears: "2012",
            screen: .color,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 8,
            maxAACBitrate: 320,
            minMP3Bitrate: 8,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 600,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "8–320k",
            alacNote: "支持",
            hardwareNotes: "终代 nano，唯一内置蓝牙与 Lightning 接口。若使用蓝牙耳机听歌，推荐直接转为 AAC 256k。"
        ),

        // MARK: - D. iPod shuffle 系列
        IPodDevice(
            id: "ipod-shuffle-1g",
            family: .shuffle,
            name: "iPod shuffle 1G (口香糖)",
            subtitle: "直插 USB · 512MB / 1GB",
            releaseYears: "2005",
            screen: .none,
            supportedFormats: [.aac, .mp3, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 8,
            maxAACBitrate: 320,
            minMP3Bitrate: 8,
            maxMP3Bitrate: 320,
            maxArtworkDimension: nil,
            defaultFormat: .aac,
            defaultBitrate: 192,
            defaultSampleRate: 44100,
            aacNote: "8–320k",
            alacNote: "不支持",
            hardwareNotes: "经典口香糖造型 SigmaTel 芯片。官方不支持 ALAC 且不支持 AIFF；容量仅 512MB–1GB，强烈推荐 AAC 128–192k 并剥离封面。"
        ),
        IPodDevice(
            id: "ipod-shuffle-2g",
            family: .shuffle,
            name: "iPod shuffle 2G (铝制夹子)",
            subtitle: "极简小夹子 · 1GB / 2GB",
            releaseYears: "2006",
            screen: .none,
            supportedFormats: [.aac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 8,
            maxAACBitrate: 320,
            minMP3Bitrate: 8,
            maxMP3Bitrate: 320,
            maxArtworkDimension: nil,
            defaultFormat: .aac,
            defaultBitrate: 192,
            defaultSampleRate: 44100,
            aacNote: "8–320k",
            alacNote: "不支持",
            hardwareNotes: "Apple 官方明确说明 2G shuffle 不支持 ALAC。推荐 AAC 128–256k 并剥离封面以容纳更多歌曲。"
        ),
        IPodDevice(
            id: "ipod-shuffle-3g-4g",
            family: .shuffle,
            name: "iPod shuffle 3G / 4G",
            subtitle: "VoiceOver 语音播报 · 2GB / 4GB",
            releaseYears: "2009–2010",
            screen: .none,
            supportedFormats: [.aac, .mp3, .alac, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100],
            minAACBitrate: 8,
            maxAACBitrate: 320,
            minMP3Bitrate: 8,
            maxMP3Bitrate: 320,
            maxArtworkDimension: nil,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "8–320k",
            alacNote: "支持",
            hardwareNotes: "虽固件支持 ALAC，但机身电池极小且仅 2–4GB，播放无损会显著缩短续航，日常强烈推荐 AAC 192–256k 并剥离封面。"
        ),

        // MARK: - E. iPod touch 系列
        IPodDevice(
            id: "ipod-touch-1g-4g",
            family: .touch,
            name: "iPod touch 1G – 4G",
            subtitle: "30-pin 经典 iOS 1–6",
            releaseYears: "2007–2010",
            screen: .color,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100, 48000],
            minAACBitrate: 8,
            maxAACBitrate: 320,
            minMP3Bitrate: 8,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 600,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "8–320k",
            alacNote: "支持",
            hardwareNotes: "早期 30-pin 触控世代，建议严格 16-bit / 44.1kHz 或 48kHz。"
        ),
        IPodDevice(
            id: "ipod-touch-5g-6g",
            family: .touch,
            name: "iPod touch 5G – 6G",
            subtitle: "Lightning 超薄多彩机身",
            releaseYears: "2012–2015",
            screen: .color,
            supportedFormats: [.aac, .alac, .mp3, .aiff, .wav],
            maxBitDepth: 16,
            supportedSampleRates: [44100, 48000],
            minAACBitrate: 8,
            maxAACBitrate: 320,
            minMP3Bitrate: 8,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 600,
            defaultFormat: .aac,
            defaultBitrate: 256,
            defaultSampleRate: 44100,
            aacNote: "8–320k",
            alacNote: "支持",
            hardwareNotes: "轻薄阳极氧化铝机身，全面兼容标准 AAC / MP3 / 16-bit ALAC。"
        ),
        IPodDevice(
            id: "ipod-touch-7g",
            family: .touch,
            name: "iPod touch 7G (终代)",
            subtitle: "A10 Fusion · 支持 24-bit/48kHz 无损",
            releaseYears: "2019",
            screen: .color,
            supportedFormats: [.alac, .aac, .mp3, .aiff, .wav],
            maxBitDepth: 24,
            supportedSampleRates: [44100, 48000],
            minAACBitrate: 8,
            maxAACBitrate: 320,
            minMP3Bitrate: 8,
            maxMP3Bitrate: 320,
            maxArtworkDimension: 1000,
            defaultFormat: .alac,
            defaultBitrate: 256,
            defaultSampleRate: 48000,
            aacNote: "8–320k",
            alacNote: "支持 (含 24-bit 无损)",
            hardwareNotes: "最后一代 iPod，原生支持 Apple Music 24-bit/48kHz 无损（外接 DAC 可达 24-bit/192kHz，蓝牙仍会压缩为 AAC）。"
        )
    ]

    public static var defaultDevice: IPodDevice {
        allDevices.first { $0.id == "ipod-5g-video" } ?? allDevices[0]
    }

    public static func devices(in family: IPodFamily) -> [IPodDevice] {
        allDevices.filter { $0.family == family }
    }
}

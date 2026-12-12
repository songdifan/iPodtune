import Foundation

/// 快捷预设方案
public enum ConversionPreset: String, CaseIterable, Identifiable, Sendable {
    case losslessALAC = "原汁原味无损 (ALAC)"
    case balancedAAC = "黄金平衡 (AAC 256k)"
    case highCapacityAAC = "超大容量 (AAC 128k)"
    case universalMP3 = "经典兼容 (MP3 320k)"
    case uncompressedAIFF = "原生无压缩 (AIFF)"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .losslessALAC: return "16-bit/44.1kHz Apple 无损"
        case .balancedAAC: return "Apple 原生 AAC · 音质续航兼顾"
        case .highCapacityAAC: return "适合小容量 shuffle / nano"
        case .universalMP3: return "兼容 1G Scroll Wheel 起全部机型"
        case .uncompressedAIFF: return "无损无压缩 · 保留完整元数据"
        }
    }

    public var targetFormat: OutputAudioFormat {
        switch self {
        case .losslessALAC: return .alac
        case .balancedAAC, .highCapacityAAC: return .aac
        case .universalMP3: return .mp3
        case .uncompressedAIFF: return .aiff
        }
    }
}

/// 专辑封面处理策略
public enum ArtworkHandlingMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case optimizeForDevice = "针对当前 iPod 优化封面"
    case stripArtwork = "剥离封面（省空间 / 无屏机型推荐）"
    case keepOriginal = "保留原始封面不做缩放"

    public var id: String { rawValue }
}

/// 完整转码配置
public struct ConversionConfig: Equatable, Codable, Sendable {
    public var format: OutputAudioFormat
    public var bitrateKbps: Int
    public var sampleRate: Int
    public var bitDepth: Int
    public var artworkMode: ArtworkHandlingMode
    public var copyCompatibleDirectly: Bool
    public var preserveFolderStructure: Bool
    public var importToAppleMusic: Bool
    public var outputDirectory: URL
    public var maxConcurrentJobs: Int

    public init(
        format: OutputAudioFormat = .alac,
        bitrateKbps: Int = 256,
        sampleRate: Int = 44100,
        bitDepth: Int = 16,
        artworkMode: ArtworkHandlingMode = .optimizeForDevice,
        copyCompatibleDirectly: Bool = true,
        preserveFolderStructure: Bool = true,
        importToAppleMusic: Bool = false,
        outputDirectory: URL = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first?
            .appendingPathComponent("iPodTune Exports", isDirectory: true)
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Music/iPodTune Exports", isDirectory: true),
        maxConcurrentJobs: Int = max(2, min(4, ProcessInfo.processInfo.activeProcessorCount))
    ) {
        self.format = format
        self.bitrateKbps = bitrateKbps
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.artworkMode = artworkMode
        self.copyCompatibleDirectly = copyCompatibleDirectly
        self.preserveFolderStructure = preserveFolderStructure
        self.importToAppleMusic = importToAppleMusic
        self.outputDirectory = outputDirectory
        self.maxConcurrentJobs = maxConcurrentJobs
    }

    /// 当用户切换 iPod 机型时，自动将所有参数校正到该机型官方安全范围内，并返回人类可读的调整提示
    @discardableResult
    public mutating func sanitize(for device: IPodDevice, adaptArtworkMode: Bool = true) -> [String] {
        var notices: [String] = []

        if !device.supports(format: format) {
            let old = format.rawValue
            format = device.defaultFormat
            notices.append("\(device.name) 不支持 \(old)，已自动切换为 \(format.rawValue)")
        }

        if format.supportsBitrateSelection {
            let allowed = device.allowedBitrates(for: format)
            if !allowed.contains(bitrateKbps) {
                bitrateKbps = allowed.contains(device.defaultBitrate) ? device.defaultBitrate : (allowed.last ?? 256)
            }
        }

        if !device.supportedSampleRates.contains(sampleRate) {
            let oldRate = sampleRate
            sampleRate = device.defaultSampleRate
            notices.append("采样率 \(oldRate / 1000)kHz 超出 \(device.name) 限制，已调整为 \(Double(sampleRate) / 1000.0)kHz")
        }

        if bitDepth > device.maxBitDepth {
            bitDepth = device.maxBitDepth
            notices.append("位深已锁定为 \(device.maxBitDepth)-bit 以保证硬件兼容")
        }

        if adaptArtworkMode {
            artworkMode = device.supportsArtwork ? .optimizeForDevice : .stripArtwork
        }

        return notices
    }

    /// 应用快捷预设并按当前设备做安全校正
    public mutating func apply(preset: ConversionPreset, for device: IPodDevice) {
        switch preset {
        case .losslessALAC:
            format = .alac
            bitDepth = min(device.maxBitDepth, 16)
            sampleRate = 44100
        case .balancedAAC:
            format = .aac
            bitrateKbps = 256
            sampleRate = 44100
        case .highCapacityAAC:
            format = .aac
            bitrateKbps = 128
            sampleRate = 44100
        case .universalMP3:
            format = .mp3
            bitrateKbps = 320
            sampleRate = 44100
        case .uncompressedAIFF:
            format = .aiff
            bitDepth = 16
            sampleRate = 44100
        }
        sanitize(for: device, adaptArtworkMode: false)
    }

    public var targetSummary: String {
        switch format {
        case .aac, .mp3:
            let khz = sampleRate == 44100 ? "44.1kHz" : "\(sampleRate / 1000)kHz"
            return "\(format.rawValue) · \(bitrateKbps)k · \(khz)"
        case .alac, .aiff, .wav:
            let khz = sampleRate == 44100 ? "44.1kHz" : "\(sampleRate / 1000)kHz"
            return "\(format.rawValue) · \(bitDepth)-bit · \(khz)"
        }
    }
}

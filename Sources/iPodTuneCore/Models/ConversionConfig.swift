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

/// 完整转码与存储配置
public struct ConversionConfig: Equatable, Codable, Sendable {
    public var format: OutputAudioFormat
    public var bitrateKbps: Int
    public var sampleRate: Int
    public var bitDepth: Int
    public var artworkMode: ArtworkHandlingMode
    public var copyCompatibleDirectly: Bool
    public var preserveFolderStructure: Bool
    public var importToAppleMusic: Bool
    public var alsoSaveCopyToMac: Bool
    public var suppressFinderAutoPopup: Bool
    public var autoSyncPlaybackProgressOnEject: Bool
    public var outputDirectory: URL
    public var cacheDirectory: URL
    public var maxConcurrentJobs: Int

    public static var defaultOutputDirectory: URL {
        FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first?
            .appendingPathComponent("iPodTune Exports", isDirectory: true)
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Music/iPodTune Exports", isDirectory: true)
    }

    public static var defaultCacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("iPodTune", isDirectory: true)
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches/iPodTune", isDirectory: true)
    }

    public init(
        format: OutputAudioFormat = .alac,
        bitrateKbps: Int = 256,
        sampleRate: Int = 44100,
        bitDepth: Int = 16,
        artworkMode: ArtworkHandlingMode = .optimizeForDevice,
        copyCompatibleDirectly: Bool = true,
        preserveFolderStructure: Bool = true,
        importToAppleMusic: Bool = false,
        alsoSaveCopyToMac: Bool = false,
        suppressFinderAutoPopup: Bool = true,
        autoSyncPlaybackProgressOnEject: Bool = true,
        outputDirectory: URL = ConversionConfig.defaultOutputDirectory,
        cacheDirectory: URL = ConversionConfig.defaultCacheDirectory,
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
        self.alsoSaveCopyToMac = alsoSaveCopyToMac
        self.suppressFinderAutoPopup = suppressFinderAutoPopup
        self.autoSyncPlaybackProgressOnEject = autoSyncPlaybackProgressOnEject
        self.outputDirectory = outputDirectory
        self.cacheDirectory = cacheDirectory
        self.maxConcurrentJobs = maxConcurrentJobs
    }

    // MARK: - UserDefaults 持久化

    private enum PrefKeys {
        static let outputDir = "iPodTune.outputDirectory"
        static let cacheDir = "iPodTune.cacheDirectory"
        static let alsoSaveCopyToMac = "iPodTune.alsoSaveCopyToMac"
        static let preserveFolder = "iPodTune.preserveFolderStructure"
        static let copyCompatible = "iPodTune.copyCompatibleDirectly"
        static let suppressFinderPopup = "iPodTune.suppressFinderAutoPopup"
        static let autoSyncProgressOnEject = "iPodTune.autoSyncPlaybackProgressOnEject"
    }

    public static func loadSaved(defaults: UserDefaults = .standard) -> ConversionConfig {
        var cfg = ConversionConfig()
        if let outPath = defaults.string(forKey: PrefKeys.outputDir), !outPath.isEmpty {
            cfg.outputDirectory = URL(fileURLWithPath: outPath, isDirectory: true)
        }
        if let cachePath = defaults.string(forKey: PrefKeys.cacheDir), !cachePath.isEmpty {
            cfg.cacheDirectory = URL(fileURLWithPath: cachePath, isDirectory: true)
        }
        if defaults.object(forKey: PrefKeys.alsoSaveCopyToMac) != nil {
            cfg.alsoSaveCopyToMac = defaults.bool(forKey: PrefKeys.alsoSaveCopyToMac)
        }
        if defaults.object(forKey: PrefKeys.preserveFolder) != nil {
            cfg.preserveFolderStructure = defaults.bool(forKey: PrefKeys.preserveFolder)
        }
        if defaults.object(forKey: PrefKeys.copyCompatible) != nil {
            cfg.copyCompatibleDirectly = defaults.bool(forKey: PrefKeys.copyCompatible)
        }
        if defaults.object(forKey: PrefKeys.suppressFinderPopup) != nil {
            cfg.suppressFinderAutoPopup = defaults.bool(forKey: PrefKeys.suppressFinderPopup)
        }
        if defaults.object(forKey: PrefKeys.autoSyncProgressOnEject) != nil {
            cfg.autoSyncPlaybackProgressOnEject = defaults.bool(forKey: PrefKeys.autoSyncProgressOnEject)
        }
        return cfg
    }

    public func savePreferences(defaults: UserDefaults = .standard) {
        defaults.set(outputDirectory.path, forKey: PrefKeys.outputDir)
        defaults.set(cacheDirectory.path, forKey: PrefKeys.cacheDir)
        defaults.set(alsoSaveCopyToMac, forKey: PrefKeys.alsoSaveCopyToMac)
        defaults.set(preserveFolderStructure, forKey: PrefKeys.preserveFolder)
        defaults.set(copyCompatibleDirectly, forKey: PrefKeys.copyCompatible)
        defaults.set(suppressFinderAutoPopup, forKey: PrefKeys.suppressFinderPopup)
        defaults.set(autoSyncPlaybackProgressOnEject, forKey: PrefKeys.autoSyncProgressOnEject)
    }

    // MARK: - 缓存目录统计与清理

    public static func directorySizeBytes(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return 0 }
        var total: Int64 = 0
        if let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator {
                if let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                   vals.isRegularFile == true,
                   let sz = vals.fileSize {
                    total += Int64(sz)
                }
            }
        }
        return total
    }

    public static func availableVolumeSpaceBytes(for url: URL) -> Int64? {
        var checkURL = url
        let fm = FileManager.default
        while !fm.fileExists(atPath: checkURL.path) {
            let parent = checkURL.deletingLastPathComponent()
            if parent.path == checkURL.path { break }
            checkURL = parent
        }
        let values = try? checkURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            return important
        }
        if let cap = values?.volumeAvailableCapacity {
            return Int64(cap)
        }
        return nil
    }

    public static func clearCacheDirectory(at url: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        let items = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        for item in items {
            // 保留 DBBackups 目录下的数据库安全备份，其余临时缓存全部清理
            if item.lastPathComponent == "DBBackups" { continue }
            try? fm.removeItem(at: item)
        }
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

import Foundation

/// 探测到的源音频文件技术信息
public struct AudioMetadata: Codable, Hashable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var albumArtist: String
    public var genre: String
    public var trackNumber: Int?
    public var discNumber: Int?
    public var year: Int?
    public var codecName: String
    public var sampleRate: Int
    public var bitDepth: Int?
    public var bitrateKbps: Int?
    public var channels: Int
    public var durationSeconds: Double
    public var fileSizeBytes: Int64
    public var hasArtwork: Bool

    public init(
        title: String,
        artist: String = "",
        album: String = "",
        albumArtist: String = "",
        genre: String = "",
        trackNumber: Int? = nil,
        discNumber: Int? = nil,
        year: Int? = nil,
        codecName: String,
        sampleRate: Int,
        bitDepth: Int? = nil,
        bitrateKbps: Int? = nil,
        channels: Int = 2,
        durationSeconds: Double = 0,
        fileSizeBytes: Int64 = 0,
        hasArtwork: Bool = false
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.genre = genre
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.year = year
        self.codecName = codecName
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.bitrateKbps = bitrateKbps
        self.channels = channels
        self.durationSeconds = durationSeconds
        self.fileSizeBytes = fileSizeBytes
        self.hasArtwork = hasArtwork
    }

    public var formattedSummary: String {
        var parts: [String] = [codecName.uppercased()]
        if let bitDepth, bitDepth > 0 {
            parts.append("\(bitDepth)-bit")
        }
        if sampleRate > 0 {
            let khz = Double(sampleRate) / 1000.0
            let formatted = khz.truncatingRemainder(dividingBy: 1) == 0
                ? String(format: "%.0fkHz", khz)
                : String(format: "%.1fkHz", khz)
            parts.append(formatted)
        }
        if let bitrateKbps, bitrateKbps > 0 {
            parts.append("\(bitrateKbps)k")
        }
        return parts.joined(separator: " · ")
    }

    public var formattedDuration: String {
        guard durationSeconds > 0 else { return "--:--" }
        let total = Int(durationSeconds.rounded())
        let m = total / 60
        let s = total % 60
        return String(format: "%d:%02d", m, s)
    }
}

/// 音轨相对当前目标 iPod 的兼容性评估
public enum TrackCompatibility: Hashable, Sendable {
    case unknown
    case compatible(reason: String)
    case needsConversion(reason: String)
    case unsupported(reason: String)

    public var badgeText: String {
        switch self {
        case .unknown: return "检测中"
        case .compatible: return "已兼容"
        case .needsConversion: return "需调整规格"
        case .unsupported: return "需转码"
        }
    }

    public var detailReason: String {
        switch self {
        case .unknown: return "正在分析音频参数…"
        case .compatible(let r), .needsConversion(let r), .unsupported(let r): return r
        }
    }

    public var isDirectlyCompatible: Bool {
        if case .compatible = self { return true }
        return false
    }
}

/// 单曲转换执行状态
public enum TrackConversionState: Hashable, Sendable {
    case idle
    case probing
    case queued
    case converting(progress: Double)
    case completed(outputURL: URL, copiedDirectly: Bool)
    case failed(message: String)

    public var isFinished: Bool {
        switch self {
        case .completed, .failed: return true
        default: return false
        }
    }
}

/// 待转换队列中的单个音轨
public struct AudioTrack: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let sourceURL: URL
    public let relativeSubpath: String?
    public var metadata: AudioMetadata?
    public var artworkData: Data?
    public var state: TrackConversionState

    public init(
        id: UUID = UUID(),
        sourceURL: URL,
        relativeSubpath: String? = nil,
        metadata: AudioMetadata? = nil,
        artworkData: Data? = nil,
        state: TrackConversionState = .probing
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.relativeSubpath = relativeSubpath
        self.metadata = metadata
        self.artworkData = artworkData
        self.state = state
    }

    public var displayTitle: String {
        if let title = metadata?.title, !title.isEmpty {
            return title
        }
        return sourceURL.deletingPathExtension().lastPathComponent
    }

    public var displayArtistAlbum: String {
        guard let meta = metadata else { return sourceURL.pathExtension.uppercased() }
        let parts = [meta.artist, meta.album].filter { !$0.isEmpty }
        return parts.isEmpty ? sourceURL.lastPathComponent : parts.joined(separator: " — ")
    }

    /// 评估当前音轨对指定 iPod 的原生兼容性
    public func compatibility(for device: IPodDevice) -> TrackCompatibility {
        guard let meta = metadata else { return .unknown }
        let codec = meta.codecName.lowercased()
        let ext = sourceURL.pathExtension.lowercased()

        // 1. 识别源编码对应的 iPod 格式
        let mappedFormat: OutputAudioFormat?
        switch codec {
        case "aac":
            mappedFormat = .aac
        case "alac":
            mappedFormat = .alac
        case "mp3":
            mappedFormat = .mp3
        case let c where c.hasPrefix("pcm_"):
            if ext == "aif" || ext == "aiff" {
                mappedFormat = .aiff
            } else if ext == "wav" {
                mappedFormat = .wav
            } else {
                mappedFormat = nil
            }
        default:
            mappedFormat = nil
        }

        guard let format = mappedFormat else {
            return .unsupported(reason: "\(codec.uppercased()) 为 iPod 官方不支持格式，需转码")
        }

        guard device.supports(format: format) else {
            return .unsupported(reason: "\(device.name) 官方不支持 \(format.rawValue)")
        }

        // 2. 检查位深与采样率是否超过硬件限制
        if let bitDepth = meta.bitDepth, bitDepth > device.maxBitDepth {
            return .needsConversion(reason: "源位深 \(bitDepth)-bit 超过设备上限 (\(device.maxBitDepth)-bit)")
        }

        if meta.sampleRate > device.maxSampleRate {
            return .needsConversion(reason: "源采样率 \(meta.sampleRate / 1000)kHz 超过设备上限 (\(device.maxSampleRate / 1000)kHz)")
        }

        if format == .aac, let br = meta.bitrateKbps, br > device.maxAACBitrate {
            return .needsConversion(reason: "AAC 码率 \(br)k 超过上限 \(device.maxAACBitrate)k")
        }

        if format == .mp3, let br = meta.bitrateKbps, br > device.maxMP3Bitrate {
            return .needsConversion(reason: "MP3 码率 \(br)k 超过上限 \(device.maxMP3Bitrate)k")
        }

        return .compatible(reason: "完全符合 \(device.name) 官方规格，可直通复制")
    }
}

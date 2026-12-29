import Foundation

/// USB 层探测到的物理 iPod 设备（即便尚未挂载磁盘卷也可精准识别型号与固件信息）
public struct USBIPodPresence: Codable, Hashable, Sendable {
    public let usbProductId: Int
    public let usbSerial: String
    public let serialNumber: String
    public let firewireGuid: String
    public let firmwareVersion: String
    public let volumeFormat: String
    public let familyId: Int
    public let updaterFamilyId: Int
    public let sysInfoXmlPath: String

    public init(
        usbProductId: Int,
        usbSerial: String = "",
        serialNumber: String = "",
        firewireGuid: String = "",
        firmwareVersion: String = "",
        volumeFormat: String = "",
        familyId: Int = -1,
        updaterFamilyId: Int = -1,
        sysInfoXmlPath: String = ""
    ) {
        self.usbProductId = usbProductId
        self.usbSerial = usbSerial
        self.serialNumber = serialNumber
        self.firewireGuid = firewireGuid
        self.firmwareVersion = firmwareVersion
        self.volumeFormat = volumeFormat
        self.familyId = familyId
        self.updaterFamilyId = updaterFamilyId
        self.sysInfoXmlPath = sysInfoXmlPath
    }

    /// 是否属于传统 USB 大容量存储架构 iPod（支持 libgpod + 免磁盘模式静默挂载，不含 iOS iPod touch）
    public static func isClassicMassStoragePID(_ pid: Int) -> Bool {
        (0x1201...0x1267).contains(pid) || (0x1300...0x1303).contains(pid)
    }

    public var supportsMassStorageSync: Bool {
        Self.isClassicMassStoragePID(usbProductId)
    }

    /// 跨挂载态稳定识别同一台物理 iPod 的唯一标识键
    public var uniqueDeviceKey: String {
        if !firewireGuid.isEmpty { return firewireGuid.uppercased() }
        if !usbSerial.isEmpty { return usbSerial.uppercased() }
        if !serialNumber.isEmpty { return serialNumber.uppercased() }
        return "pid-\(usbProductId)"
    }

    /// 根据 USB Product ID 与固件信息精确映射到 IPodCatalog 机型 ID
    public var matchedDeviceID: String {
        Self.deviceID(forUSBProductId: usbProductId)
    }

    public var matchedDevice: IPodDevice {
        IPodCatalog.allDevices.first { $0.id == matchedDeviceID } ?? IPodCatalog.defaultDevice
    }

    public static func deviceID(forUSBProductId pid: Int) -> String {
        switch pid {
        case 0x1201, 0x1202: return "ipod-3g-dock"
        case 0x1203: return "ipod-4g-clickwheel"
        case 0x1204: return "ipod-4g-photo"
        case 0x1205: return "ipod-mini-2g"
        case 0x1209: return "ipod-5g-video"
        case 0x120A: return "ipod-nano-1g"
        case 0x1260: return "ipod-nano-2g"
        case 0x1261: return "ipod-classic-6g-7g"
        case 0x1262: return "ipod-nano-3g"
        case 0x1263: return "ipod-nano-4g"
        case 0x1265: return "ipod-nano-5g"
        case 0x1266: return "ipod-nano-6g"
        case 0x1267: return "ipod-nano-7g"
        case 0x1300: return "ipod-shuffle-1g"
        case 0x1301: return "ipod-shuffle-2g"
        case 0x1302, 0x1303: return "ipod-shuffle-3g-4g"
        case 0x1291, 0x1293, 0x1299, 0x129E: return "ipod-touch-1g-4g"
        case 0x12AA: return "ipod-touch-5g-6g"
        case 0x12AB: return "ipod-touch-7g"
        default: return "ipod-5g-video"
        }
    }

    /// 将 libgpod Itdb_IpodGeneration 枚举值映射回 IPodCatalog 机型 ID
    public static func deviceID(forLibgpodGeneration gen: Int) -> String? {
        switch gen {
        case 1: return "ipod-1g-scroll"
        case 2: return "ipod-2g-touchwheel"
        case 3: return "ipod-3g-dock"
        case 4: return "ipod-4g-clickwheel"
        case 5: return "ipod-4g-photo"
        case 7: return "ipod-mini-1g"
        case 8: return "ipod-mini-2g"
        case 9: return "ipod-shuffle-1g"
        case 10: return "ipod-shuffle-2g"
        case 11, 22: return "ipod-shuffle-3g-4g"
        case 12: return "ipod-nano-1g"
        case 13: return "ipod-nano-2g"
        case 14: return "ipod-nano-3g"
        case 15: return "ipod-nano-4g"
        case 16, 17: return "ipod-5g-video"
        case 18, 19, 26: return "ipod-classic-6g-7g"
        case 27: return "ipod-nano-5g"
        case 32: return "ipod-nano-6g"
        case 20, 23, 28, 31: return "ipod-touch-1g-4g"
        default: return nil
        }
    }
}

/// iPod 播放列表摘要
public struct IPodPlaylistSummary: Codable, Hashable, Sendable {
    public let name: String
    public let trackCount: Int

    public init(name: String, trackCount: Int) {
        self.name = name
        self.trackCount = trackCount
    }
}

/// iPod 设备内部曲库中的单首歌曲
public struct IPodLibraryTrack: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let trackID: Int
    public let dbid: String
    public let title: String
    public let artist: String
    public let album: String
    public let genre: String
    public let filetype: String
    public let durationSeconds: Double
    public let bitrateKbps: Int
    public let sampleRate: Int
    public let sizeBytes: Int64
    public let trackNumber: Int
    public let year: Int
    public let audioURL: URL?
    public let artworkURL: URL?
    public let bookmarkTimeMs: Int
    public let rememberPlaybackPosition: Bool
    public var isMetadataHydratedFromFile: Bool

    public init(
        id: UUID = UUID(),
        trackID: Int,
        dbid: String,
        title: String,
        artist: String,
        album: String,
        genre: String = "",
        filetype: String = "",
        durationSeconds: Double,
        bitrateKbps: Int,
        sampleRate: Int,
        sizeBytes: Int64,
        trackNumber: Int = 0,
        year: Int = 0,
        audioURL: URL?,
        artworkURL: URL?,
        bookmarkTimeMs: Int = 0,
        rememberPlaybackPosition: Bool = false,
        isMetadataHydratedFromFile: Bool = false
    ) {
        self.id = id
        self.trackID = trackID
        self.dbid = dbid
        self.title = title
        self.artist = artist
        self.album = album
        self.genre = genre
        self.filetype = filetype
        self.durationSeconds = durationSeconds
        self.bitrateKbps = bitrateKbps
        self.sampleRate = sampleRate
        self.sizeBytes = sizeBytes
        self.trackNumber = trackNumber
        self.year = year
        self.audioURL = audioURL
        self.artworkURL = artworkURL
        self.bookmarkTimeMs = bookmarkTimeMs
        self.rememberPlaybackPosition = rememberPlaybackPosition
        self.isMetadataHydratedFromFile = isMetadataHydratedFromFile
    }

    public var displayTitle: String {
        title.isEmpty ? (audioURL?.deletingPathExtension().lastPathComponent ?? "未知歌曲") : title
    }

    public var displayArtistAlbum: String {
        let parts = [artist, album].filter { !$0.isEmpty }
        return parts.isEmpty ? "未知艺术家" : parts.joined(separator: " — ")
    }

    public var formattedDuration: String {
        guard durationSeconds > 0 else { return "--:--" }
        let total = Int(durationSeconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    public var formattedTechSummary: String {
        var parts: [String] = []
        let ext = audioURL?.pathExtension.uppercased() ?? ""
        if !filetype.isEmpty {
            if filetype.localizedCaseInsensitiveContains("Lossless") {
                parts.append("ALAC")
            } else if filetype.localizedCaseInsensitiveContains("AAC") {
                parts.append("AAC")
            } else if filetype.localizedCaseInsensitiveContains("MPEG") || ext == "MP3" {
                parts.append("MP3")
            } else if filetype.localizedCaseInsensitiveContains("AIFF") {
                parts.append("AIFF")
            } else if filetype.localizedCaseInsensitiveContains("WAV") {
                parts.append("WAV")
            } else {
                parts.append(ext.isEmpty ? filetype : ext)
            }
        } else if !ext.isEmpty {
            parts.append(ext)
        }
        if bitrateKbps > 0 { parts.append("\(bitrateKbps)k") }
        if sampleRate > 0 {
            let khz = Double(sampleRate) / 1000.0
            parts.append(khz.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0fkHz", khz) : String(format: "%.1fkHz", khz))
        }
        return parts.joined(separator: " · ")
    }
}

/// 已接入的实体 iPod 状态（支持「USB 已识别但未挂载磁盘」与「已挂载可读写」两种状态）
public struct ConnectedIPodState: Identifiable, Hashable, Sendable {
    public let id: String
    public let mountURL: URL?
    public let volumeName: String
    public let recognizedDevice: IPodDevice
    public let modelDisplayName: String
    public let rawModelColorName: String
    public let modelNumber: String
    public let familyId: Int
    public let serialNumber: String
    public let firewireGuid: String
    public let firmwareVersion: String
    public let volumeFormat: String
    public let usbProductId: Int?
    public let totalCapacityBytes: Int64
    public let availableCapacityBytes: Int64
    public let canWriteDatabase: Bool
    public let isSilentMount: Bool
    public let isManuallyDisconnected: Bool
    public let tracks: [IPodLibraryTrack]
    public let playlistSummaries: [IPodPlaylistSummary]

    public init(
        id: String,
        mountURL: URL?,
        volumeName: String,
        recognizedDevice: IPodDevice,
        modelDisplayName: String,
        rawModelColorName: String = "",
        modelNumber: String = "",
        familyId: Int = -1,
        serialNumber: String = "",
        firewireGuid: String = "",
        firmwareVersion: String = "",
        volumeFormat: String = "",
        usbProductId: Int? = nil,
        totalCapacityBytes: Int64 = 0,
        availableCapacityBytes: Int64 = 0,
        canWriteDatabase: Bool = true,
        isSilentMount: Bool = false,
        isManuallyDisconnected: Bool = false,
        tracks: [IPodLibraryTrack] = [],
        playlistSummaries: [IPodPlaylistSummary] = []
    ) {
        self.id = id
        self.mountURL = mountURL
        self.volumeName = volumeName
        self.recognizedDevice = recognizedDevice
        self.modelDisplayName = modelDisplayName
        self.rawModelColorName = rawModelColorName
        self.modelNumber = modelNumber
        self.familyId = familyId
        self.serialNumber = serialNumber
        self.firewireGuid = firewireGuid
        self.firmwareVersion = firmwareVersion
        self.volumeFormat = volumeFormat
        self.usbProductId = usbProductId
        self.totalCapacityBytes = totalCapacityBytes
        self.availableCapacityBytes = availableCapacityBytes
        self.canWriteDatabase = canWriteDatabase
        self.isSilentMount = isSilentMount
        self.isManuallyDisconnected = isManuallyDisconnected
        self.tracks = tracks
        self.playlistSummaries = playlistSummaries
    }

    public var isMounted: Bool { mountURL != nil }

    public var uniqueDeviceKey: String {
        if !firewireGuid.isEmpty { return firewireGuid.uppercased() }
        if !serialNumber.isEmpty { return serialNumber.uppercased() }
        if let pid = usbProductId { return "pid-\(pid)" }
        return id
    }

    /// 供 DeviceArtwork 与 DBBackups 使用的设备专属目录名（防止多台/同型号设备封面与备份混用）
    public var cacheFolderName: String {
        Self.makeCacheFolderName(
            volumeName: volumeName,
            firewireGuid: firewireGuid,
            serialNumber: serialNumber,
            mountURL: mountURL
        )
    }

    public static func makeCacheFolderName(
        volumeName: String,
        firewireGuid: String,
        serialNumber: String,
        mountURL: URL?
    ) -> String {
        var hardwareID = normalizeHardwareID(firewireGuid)
        if hardwareID.isEmpty {
            hardwareID = normalizeHardwareID(serialNumber)
        }
        if hardwareID.isEmpty, let mountURL {
            hardwareID = readSysInfoHardwareID(at: mountURL)
        }
        if hardwareID.isEmpty, let last = mountURL?.lastPathComponent, !last.isEmpty {
            hardwareID = sanitizeFolderComponent(last)
        }
        if hardwareID.isEmpty {
            hardwareID = "unknown"
        }

        let cleanVol = sanitizeFolderComponent(volumeName)
        if cleanVol.isEmpty || cleanVol.caseInsensitiveCompare(hardwareID) == .orderedSame {
            return hardwareID
        }
        return "\(cleanVol)_\(hardwareID)"
    }

    private static func normalizeHardwareID(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("0x") {
            trimmed = String(trimmed.dropFirst(2))
        }
        return sanitizeFolderComponent(trimmed).uppercased()
    }

    private static func readSysInfoHardwareID(at mountURL: URL) -> String {
        let sysInfoURL = mountURL
            .appendingPathComponent("iPod_Control", isDirectory: true)
            .appendingPathComponent("Device", isDirectory: true)
            .appendingPathComponent("SysInfo")
        guard let text = try? String(contentsOf: sysInfoURL, encoding: .utf8) else { return "" }
        var serial = ""
        for line in text.components(separatedBy: .newlines) {
            let parts = line.split(separator: ":", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard parts.count == 2 else { continue }
            if parts[0].caseInsensitiveCompare("FirewireGuid") == .orderedSame {
                let norm = normalizeHardwareID(parts[1])
                if !norm.isEmpty { return norm }
            } else if parts[0].caseInsensitiveCompare("SerialNumber") == .orderedSame {
                serial = normalizeHardwareID(parts[1])
            }
        }
        return serial
    }

    private static func sanitizeFolderComponent(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let replaced = trimmed.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_" {
                return Character(scalar)
            }
            return "_"
        }
        let result = String(replaced)
            .replacingOccurrences(of: "__", with: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return String(result.prefix(48))
    }

    public var usedCapacityBytes: Int64 {
        max(0, totalCapacityBytes - availableCapacityBytes)
    }

    public var usedCapacityRatio: Double {
        guard totalCapacityBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedCapacityBytes) / Double(totalCapacityBytes)))
    }

    public var hydratedTrackCount: Int {
        tracks.filter(\.isMetadataHydratedFromFile).count
    }
}

/// 批量导入到 iPod 后的结果摘要
public struct IPodImportSummary: Identifiable, Sendable {
    public let id = UUID()
    public let directImportedCount: Int
    public let transcodedImportedCount: Int
    public let savedToMacCount: Int
    public let failedCount: Int
    public let errorMessages: [String]

    public init(
        directImportedCount: Int,
        transcodedImportedCount: Int,
        savedToMacCount: Int,
        failedCount: Int,
        errorMessages: [String] = []
    ) {
        self.directImportedCount = directImportedCount
        self.transcodedImportedCount = transcodedImportedCount
        self.savedToMacCount = savedToMacCount
        self.failedCount = failedCount
        self.errorMessages = errorMessages
    }

    public var totalImportedCount: Int {
        directImportedCount + transcodedImportedCount
    }
}

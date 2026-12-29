import Foundation
import Darwin
import AVFoundation

public enum IPodSyncError: LocalizedError, Sendable {
    case gpodHelperNotFound
    case deviceNotMounted
    case helperFailed(String)
    case noValidTracksToImport

    public var errorDescription: String? {
        switch self {
        case .gpodHelperNotFound:
            return "未找到内置 iPod 同步引擎 (ipodtune-gpod)，请重新运行打包脚本。"
        case .deviceNotMounted:
            return "该 iPod 磁盘尚未挂载到系统，请先在访达中勾选「启用磁盘用途」或尝试重新挂载。"
        case .helperFailed(let msg):
            return msg
        case .noValidTracksToImport:
            return "没有可导入的音频文件。"
        }
    }
}

/// iPod 真机识别、曲库与封面解析、以及直接导入（含不兼容格式自动转码与可选保存到 Mac）服务
public final class IPodSyncService: Sendable {
    private let locator: ToolLocator
    public let diskArbitration: IPodDiskArbitrationManager

    public init(
        locator: ToolLocator = ToolLocator(),
        diskArbitration: IPodDiskArbitrationManager = .shared
    ) {
        self.locator = locator
        self.diskArbitration = diskArbitration
    }

    // MARK: - 1. 探测 USB 在线的 iPod

    public func probeUSBIPods() async -> [USBIPodPresence] {
        guard let helper = locator.gpodHelperURL else { return [] }
        guard let data = try? await runProcess(executableURL: helper, arguments: ["usb-probe"]) else {
            return []
        }
        return (try? JSONDecoder().decode([USBIPodPresence].self, from: data)) ?? []
    }

    // MARK: - 2. 尝试通过 USB Reset / DiskArbitration 唤醒并无感静默挂载

    public func remountUSBDevice(productId: Int?) async -> Bool {
        guard let helper = locator.gpodHelperURL else { return false }
        var args = ["usb-remount"]
        if let pid = productId {
            args += ["--pid", "\(pid)"]
        }
        return (try? await runProcess(executableURL: helper, arguments: args)) != nil
    }

    /// 清除手动断开标记并立即以「免磁盘模式」无感唤醒并静默挂载指定 iPod
    public func reconnectIPod(_ connected: ConnectedIPodState) async {
        let usbDevices = await probeUSBIPods()
        await diskArbitration.ensureMounted(
            usbDevices: usbDevices,
            helperURL: locator.gpodHelperURL,
            forceReconnectKey: connected.uniqueDeviceKey
        )
    }

    /// 安全断开已连接的 iPod（卸载并弹出，使 iPod 屏幕退出同步状态，暂停自动重连直至拔插或点击重连）
    public func disconnectIPod(_ connected: ConnectedIPodState) async throws {
        try await diskArbitration.disconnectIPod(
            mountURL: connected.mountURL,
            deviceKey: connected.uniqueDeviceKey
        )
    }

    // MARK: - 3. 扫描所有已接入的 iPod（合并隐藏/可见挂载卷与 USB 探测结果，自动无感唤醒未挂载设备）

    public func scanConnectedIPods(
        cacheDirectory: URL,
        autoWakeUnmounted: Bool = true
    ) async -> [ConnectedIPodState] {
        let usbDevices = await probeUSBIPods()
        diskArbitration.pruneRemovedUSBDevices(activeKeys: Set(usbDevices.map(\.uniqueDeviceKey)))

        var mountedRoots = Self.findMountedIPodVolumes()

        // 若检测到在线传统 USB iPod 尚未挂载且未被用户手动断开，自动无感唤醒并以 nobrowse 静默挂载
        if autoWakeUnmounted {
            let unmountedClassic = usbDevices.filter { usb in
                usb.supportsMassStorageSync && !diskArbitration.isManuallyDisconnected(key: usb.uniqueDeviceKey)
            }
            if unmountedClassic.count > mountedRoots.count {
                await diskArbitration.ensureMounted(
                    usbDevices: usbDevices,
                    helperURL: locator.gpodHelperURL
                )
                mountedRoots = Self.findMountedIPodVolumes()
            }
        }

        var results: [ConnectedIPodState] = []
        var matchedUSBIndices = Set<Int>()

        for volURL in mountedRoots {
            // 优先匹配 USB 列表中的首台未绑定传统 iPod（通常同时只插一台 iPod）
            var matchedUSB: USBIPodPresence? = nil
            if let idx = usbDevices.indices.first(where: { !matchedUSBIndices.contains($0) && usbDevices[$0].supportsMassStorageSync })
                ?? usbDevices.indices.first(where: { !matchedUSBIndices.contains($0) }) {
                matchedUSB = usbDevices[idx]
                matchedUSBIndices.insert(idx)
            }
            if let state = await loadMountedIPod(
                mountURL: volURL,
                usbPresence: matchedUSB,
                cacheDirectory: cacheDirectory
            ) {
                results.append(state)
            }
        }

        // 对于 USB 已接入但磁盘卷未挂载的 iPod（例如用户手动断开或正在等待唤醒）
        for (idx, usb) in usbDevices.enumerated() where !matchedUSBIndices.contains(idx) {
            let device = usb.matchedDevice
            let idStr = usb.firewireGuid.isEmpty ? "usb-\(usb.usbProductId)" : "usb-\(usb.firewireGuid)"
            let manuallyDisconnected = diskArbitration.isManuallyDisconnected(key: usb.uniqueDeviceKey)
            results.append(
                ConnectedIPodState(
                    id: idStr,
                    mountURL: nil,
                    volumeName: device.name,
                    recognizedDevice: device,
                    modelDisplayName: device.name,
                    rawModelColorName: "",
                    modelNumber: "",
                    familyId: usb.familyId,
                    serialNumber: usb.serialNumber,
                    firewireGuid: usb.firewireGuid,
                    firmwareVersion: usb.firmwareVersion,
                    volumeFormat: usb.volumeFormat,
                    usbProductId: usb.usbProductId,
                    totalCapacityBytes: 0,
                    availableCapacityBytes: 0,
                    canWriteDatabase: false,
                    isSilentMount: false,
                    isManuallyDisconnected: manuallyDisconnected,
                    tracks: []
                )
            )
        }

        return results
    }

    // MARK: - 4. 加载指定挂载路径的 iPod 设备信息、歌曲列表与封面

    public func loadMountedIPod(
        mountURL: URL,
        usbPresence: USBIPodPresence? = nil,
        cacheDirectory: URL
    ) async -> ConnectedIPodState? {
        guard let helper = locator.gpodHelperURL else { return nil }
        let volValues = try? mountURL.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeNameKey])
        let totalBytes = Int64(volValues?.volumeTotalCapacity ?? 0)
        let availBytes = Int64(volValues?.volumeAvailableCapacity ?? 0)
        let volName = volValues?.volumeName ?? mountURL.lastPathComponent

        let deviceFolder = ConnectedIPodState.makeCacheFolderName(
            volumeName: volName,
            firewireGuid: usbPresence?.firewireGuid ?? "",
            serialNumber: usbPresence?.serialNumber ?? "",
            mountURL: mountURL
        )
        let artCacheDir = cacheDirectory
            .appendingPathComponent("DeviceArtwork", isDirectory: true)
            .appendingPathComponent(deviceFolder, isDirectory: true)
        try? FileManager.default.createDirectory(at: artCacheDir, withIntermediateDirectories: true)

        guard let data = try? await runProcess(
            executableURL: helper,
            arguments: ["list", "--mount", mountURL.path, "--art-cache", artCacheDir.path]
        ) else {
            return nil
        }

        let cleanedData = Self.extractDeviceJSONData(from: data)
        guard let payload = try? JSONDecoder().decode(GpodListPayload.self, from: cleanedData) else {
            return nil
        }

        let matchedID: String = USBIPodPresence.deviceID(forLibgpodGeneration: payload.device.generationEnum)
            ?? usbPresence?.matchedDeviceID
            ?? "ipod-5g-video"
        let recognized = IPodCatalog.allDevices.first { $0.id == matchedID } ?? IPodCatalog.defaultDevice

        let serial = !payload.device.serialNumber.isEmpty ? payload.device.serialNumber : (usbPresence?.serialNumber ?? "")
        let guid = !payload.device.firewireGuid.isEmpty ? payload.device.firewireGuid : (usbPresence?.firewireGuid ?? "")
        let fw = !payload.device.firmwareVersion.isEmpty ? payload.device.firmwareVersion : (usbPresence?.firmwareVersion ?? "")
        let modelDisplay: String = {
            if !payload.device.generationName.isEmpty && payload.device.generationName != "Unknown" {
                return payload.device.generationName
            }
            return recognized.name
        }()

        let rawTracks: [IPodLibraryTrack] = payload.tracks.map { raw in
            let audioURL = raw.audioPath.isEmpty ? nil : URL(fileURLWithPath: raw.audioPath)
            let artworkURL = raw.artworkPath.isEmpty ? nil : URL(fileURLWithPath: raw.artworkPath)
            return IPodLibraryTrack(
                trackID: raw.id,
                dbid: raw.dbid,
                title: raw.title,
                artist: raw.artist,
                album: raw.album,
                genre: raw.genre,
                filetype: raw.filetype,
                durationSeconds: Double(raw.durationMs) / 1000.0,
                bitrateKbps: raw.bitrate,
                sampleRate: raw.samplerate,
                sizeBytes: Int64(raw.sizeBytes),
                trackNumber: raw.trackNr,
                year: raw.year,
                audioURL: audioURL,
                artworkURL: artworkURL,
                bookmarkTimeMs: raw.bookmarkTimeMs ?? 0,
                rememberPlaybackPosition: raw.rememberPlaybackPosition ?? false
            )
        }

        // 自动从 M4A / 音频文件自身内嵌标签补全 iTunesCDB 中缺失的歌手与专辑信息
        let tracks = await hydrateMissingMetadata(tracks: rawTracks, cacheDirectory: cacheDirectory)
        let playlists = (payload.playlists ?? []).map {
            IPodPlaylistSummary(name: $0.name, trackCount: $0.trackCount)
        }

        return ConnectedIPodState(
            id: "mount-\(mountURL.path)",
            mountURL: mountURL,
            volumeName: volName,
            recognizedDevice: recognized,
            modelDisplayName: modelDisplay,
            rawModelColorName: payload.device.modelName,
            modelNumber: payload.device.modelNumber,
            familyId: usbPresence?.familyId ?? -1,
            serialNumber: serial,
            firewireGuid: guid,
            firmwareVersion: fw,
            volumeFormat: usbPresence?.volumeFormat ?? "",
            usbProductId: usbPresence?.usbProductId,
            totalCapacityBytes: totalBytes,
            availableCapacityBytes: availBytes,
            canWriteDatabase: payload.device.canWriteDatabase,
            isSilentMount: Self.isVolumeSilentNoBrowse(mountURL),
            isManuallyDisconnected: false,
            tracks: tracks,
            playlistSummaries: playlists
        )
    }

    /// 剥离 stdout 前置非 JSON 警告日志，并对异常字节做 UTF-8 容错清洗
    private static func extractDeviceJSONData(from data: Data) -> Data {
        let marker = Data("{\"device\":".utf8)
        let slice: Data
        if let range = data.range(of: marker) {
            slice = data.subdata(in: range.lowerBound..<data.endIndex)
        } else {
            slice = data
        }
        let utf8Safe = String(decoding: slice, as: UTF8.self)
        return Data(utf8Safe.utf8)
    }

    // MARK: - 4.5 补全 M4A/音频文件内嵌标签与一键写回修复 iPod 数据库

    private func hydrateMissingMetadata(
        tracks: [IPodLibraryTrack],
        cacheDirectory: URL
    ) async -> [IPodLibraryTrack] {
        let needsIndices = tracks.indices.filter { idx in
            let tr = tracks[idx]
            guard tr.audioURL != nil else { return false }
            let missingArtist = tr.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || tr.artist == "Unknown Artist"
            let missingAlbum = tr.album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || tr.album == "Unknown Album"
            return missingArtist || missingAlbum
        }
        guard !needsIndices.isEmpty else { return tracks }

        let cacheFile = cacheDirectory.appendingPathComponent("DeviceMetadataHydration.json")
        var cache: [String: HydratedTagEntry] = {
            guard let data = try? Data(contentsOf: cacheFile),
                  let decoded = try? JSONDecoder().decode([String: HydratedTagEntry].self, from: data) else {
                return [:]
            }
            return decoded
        }()

        var updated = tracks
        var toExtract: [(Int, String, URL)] = []

        for idx in needsIndices {
            let tr = tracks[idx]
            guard let audioURL = tr.audioURL else { continue }
            let cacheKey = "\(tr.dbid)_\(tr.sizeBytes)"
            if let hit = cache[cacheKey] {
                updated[idx] = Self.applyHydratedEntry(hit, to: tr)
            } else {
                toExtract.append((idx, cacheKey, audioURL))
            }
        }

        if !toExtract.isEmpty {
            let probeService = MediaProbeService(locator: ToolLocator())
            var cacheDirty = false

            await withTaskGroup(of: (Int, String, HydratedTagEntry?).self) { group in
                for (idx, cacheKey, audioURL) in toExtract {
                    group.addTask {
                        let entry = await Self.extractEmbeddedTags(url: audioURL, fallbackProbe: probeService)
                        return (idx, cacheKey, entry)
                    }
                }
                for await (idx, cacheKey, entry) in group {
                    if let entry {
                        cache[cacheKey] = entry
                        cacheDirty = true
                        updated[idx] = Self.applyHydratedEntry(entry, to: updated[idx])
                    }
                }
            }

            if cacheDirty {
                try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
                if let encoded = try? JSONEncoder().encode(cache) {
                    try? encoded.write(to: cacheFile, options: .atomic)
                }
            }
        }

        return updated
    }

    private static func applyHydratedEntry(_ entry: HydratedTagEntry, to track: IPodLibraryTrack) -> IPodLibraryTrack {
        let origArtistEmpty = track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || track.artist == "Unknown Artist"
        let origAlbumEmpty = track.album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || track.album == "Unknown Album"

        let newArtist = (origArtistEmpty && !entry.artist.isEmpty) ? entry.artist : track.artist
        let newAlbum = (origAlbumEmpty && !entry.album.isEmpty) ? entry.album : track.album
        let newGenre = (track.genre.isEmpty && !entry.genre.isEmpty) ? entry.genre : track.genre
        let didHydrate = (newArtist != track.artist) || (newAlbum != track.album)

        return IPodLibraryTrack(
            id: track.id,
            trackID: track.trackID,
            dbid: track.dbid,
            title: track.title.isEmpty && !entry.title.isEmpty ? entry.title : track.title,
            artist: newArtist,
            album: newAlbum,
            genre: newGenre,
            filetype: track.filetype,
            durationSeconds: track.durationSeconds,
            bitrateKbps: track.bitrateKbps,
            sampleRate: track.sampleRate,
            sizeBytes: track.sizeBytes,
            trackNumber: track.trackNumber,
            year: track.year,
            audioURL: track.audioURL,
            artworkURL: track.artworkURL,
            isMetadataHydratedFromFile: didHydrate
        )
    }

    private static func extractEmbeddedTags(url: URL, fallbackProbe: MediaProbeService) async -> HydratedTagEntry? {
        var title = ""
        var artist = ""
        var album = ""
        var genre = ""

        // 1. 优先使用 macOS 原生 AVURLAsset 进程内解析（对 M4A/MP4/ALAC/AAC/MP3 速度极快，97 首仅需 ~100ms）
        let asset = AVURLAsset(url: url)
        if let metadataItems = try? await asset.load(.metadata) {
            for item in metadataItems {
                guard let str = try? await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !str.isEmpty else { continue }
                if let commonKey = item.commonKey {
                    switch commonKey {
                    case .commonKeyArtist:
                        if artist.isEmpty { artist = str }
                    case .commonKeyAlbumName:
                        if album.isEmpty { album = str }
                    case .commonKeyTitle:
                        if title.isEmpty { title = str }
                    case .commonKeyType:
                        if genre.isEmpty { genre = str }
                    default:
                        break
                    }
                }
                if let ident = item.identifier {
                    switch ident {
                    case .iTunesMetadataArtist, .quickTimeMetadataArtist, .id3MetadataLeadPerformer:
                        if artist.isEmpty { artist = str }
                    case .iTunesMetadataAlbumArtist:
                        if artist.isEmpty { artist = str }
                    case .iTunesMetadataAlbum, .quickTimeMetadataAlbum, .id3MetadataAlbumTitle:
                        if album.isEmpty { album = str }
                    case .iTunesMetadataUserGenre, .quickTimeMetadataGenre:
                        if genre.isEmpty { genre = str }
                    default:
                        break
                    }
                }
            }
        }

        // 2. 若 AVFoundation 未提取出歌手或专辑，回退到 ffprobe
        if artist.isEmpty || album.isEmpty {
            if let probed = try? await fallbackProbe.probe(url: url) {
                if artist.isEmpty { artist = probed.artist.isEmpty ? probed.albumArtist : probed.artist }
                if album.isEmpty { album = probed.album }
                if title.isEmpty { title = probed.title }
                if genre.isEmpty { genre = probed.genre }
            }
        }

        if artist.isEmpty && album.isEmpty && genre.isEmpty {
            return nil
        }
        return HydratedTagEntry(title: title, artist: artist, album: album, genre: genre)
    }

    /// 将从音频文件内嵌标签补全出的歌手与专辑写回 iPod 机身数据库（写入前自动备份）
    public func repairMissingMetadataOnIPod(
        connected: ConnectedIPodState,
        cacheDirectory: URL
    ) async throws -> Int {
        guard let mountURL = connected.mountURL else {
            throw IPodSyncError.deviceNotMounted
        }
        guard let helper = locator.gpodHelperURL else {
            throw IPodSyncError.gpodHelperNotFound
        }

        let targets = connected.tracks.filter { $0.isMetadataHydratedFromFile && (!$0.artist.isEmpty || !$0.album.isEmpty) }
        guard !targets.isEmpty else { return 0 }

        let backupDir = cacheDirectory
            .appendingPathComponent("DBBackups", isDirectory: true)
            .appendingPathComponent(connected.cacheFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)

        var lines: [String] = []
        for (idx, tr) in targets.enumerated() {
            lines.append("[repair_\(idx)]")
            lines.append("dbid=\(tr.dbid)")
            lines.append("artist=\(Self.escapeGKeyValue(tr.artist))")
            lines.append("album=\(Self.escapeGKeyValue(tr.album))")
            lines.append("genre=\(Self.escapeGKeyValue(tr.genre))")
            lines.append("")
        }

        let specURL = cacheDirectory.appendingPathComponent("repair_tags_\(UUID().uuidString).ini")
        try lines.joined(separator: "\n").write(to: specURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: specURL) }

        let data = try await runProcess(
            executableURL: helper,
            arguments: [
                "repair-tags",
                "--mount", mountURL.path,
                "--spec", specURL.path,
                "--backup-dir", backupDir.path
            ]
        )
        let out = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let numStr = out.split(separator: " ").last, let count = Int(numStr) {
            return count
        }
        return targets.count
    }

    /// 从 iPod 机身数据库与磁盘空间中永久删除指定曲目（删除前自动备份数据库）
    public func deleteTracksFromIPod(
        tracks: [IPodLibraryTrack],
        connected: ConnectedIPodState,
        cacheDirectory: URL
    ) async throws -> Int {
        guard let mountURL = connected.mountURL else {
            throw IPodSyncError.deviceNotMounted
        }
        guard let helper = locator.gpodHelperURL else {
            throw IPodSyncError.gpodHelperNotFound
        }
        guard !tracks.isEmpty else { return 0 }

        let backupDir = cacheDirectory
            .appendingPathComponent("DBBackups", isDirectory: true)
            .appendingPathComponent(connected.cacheFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)

        var lines: [String] = []
        for (idx, tr) in tracks.enumerated() {
            lines.append("[delete_\(idx)]")
            lines.append("dbid=\(tr.dbid)")
            lines.append("track_id=\(tr.trackID)")
            lines.append("")
        }

        let specURL = cacheDirectory.appendingPathComponent("delete_tracks_\(UUID().uuidString).ini")
        try lines.joined(separator: "\n").write(to: specURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: specURL) }

        let data = try await runProcess(
            executableURL: helper,
            arguments: [
                "delete",
                "--mount", mountURL.path,
                "--spec", specURL.path,
                "--backup-dir", backupDir.path
            ]
        )
        let out = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let numStr = out.split(separator: " ").last, let count = Int(numStr) {
            return count
        }
        return tracks.count
    }

    /// 同步单首歌曲的试听播放进度到 iPod（设置断点续播书签，并覆盖更新同名「继续播放」播放列表）
    public func syncPlaybackProgressToIPod(
        track: IPodLibraryTrack,
        positionSeconds: Double,
        connected: ConnectedIPodState,
        cacheDirectory: URL,
        playlistName: String = "继续播放",
        clearPrevious: Bool = true
    ) async throws -> Int {
        guard let mountURL = connected.mountURL else {
            throw IPodSyncError.deviceNotMounted
        }
        guard let helper = locator.gpodHelperURL else {
            throw IPodSyncError.gpodHelperNotFound
        }

        let backupDir = cacheDirectory
            .appendingPathComponent("DBBackups", isDirectory: true)
            .appendingPathComponent(connected.cacheFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)

        let bookmarkMs = max(0, Int((positionSeconds * 1000.0).rounded()))
        let lines = [
            "[progress]",
            "dbid=\(track.dbid)",
            "track_id=\(track.trackID)",
            "bookmark_ms=\(bookmarkMs)",
            "playlist_name=\(Self.escapeGKeyValue(playlistName))",
            "clear_previous=\(clearPrevious ? "true" : "false")",
            ""
        ]

        let specURL = cacheDirectory.appendingPathComponent("sync_progress_\(UUID().uuidString).ini")
        try lines.joined(separator: "\n").write(to: specURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: specURL) }

        let data = try await runProcess(
            executableURL: helper,
            arguments: [
                "sync-progress",
                "--mount", mountURL.path,
                "--spec", specURL.path,
                "--backup-dir", backupDir.path
            ]
        )
        let out = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let numStr = out.split(separator: " ").last, let ms = Int(numStr) {
            return ms
        }
        return bookmarkMs
    }

    // MARK: - 5. 批量直接导入到 iPod（不兼容歌曲自动转换到缓存目录后导入，可选同时保存一份到 Mac）

    public func importTracksToIPod(
        sources: [AudioTrack],
        connected: ConnectedIPodState,
        config: ConversionConfig,
        converter: AudioConverterService,
        probe: MediaProbeService,
        onStatus: @escaping @Sendable (String, Double) -> Void
    ) async throws -> IPodImportSummary {
        guard let mountURL = connected.mountURL else {
            throw IPodSyncError.deviceNotMounted
        }
        guard let helper = locator.gpodHelperURL else {
            throw IPodSyncError.gpodHelperNotFound
        }
        guard !sources.isEmpty else {
            throw IPodSyncError.noValidTracksToImport
        }

        let fm = FileManager.default
        let batchCacheDir = config.cacheDirectory
            .appendingPathComponent("ImportBatch-\(UUID().uuidString)", isDirectory: true)
        let backupDir = config.cacheDirectory
            .appendingPathComponent("DBBackups", isDirectory: true)
            .appendingPathComponent(connected.cacheFolderName, isDirectory: true)
        try fm.createDirectory(at: batchCacheDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)

        defer {
            // 同步结束后清理临时批次缓存，释放磁盘空间
            try? fm.removeItem(at: batchCacheDir)
        }

        let device = connected.recognizedDevice
        var sanitizedConfig = config
        sanitizedConfig.sanitize(for: device, adaptArtworkMode: false)

        var preparedEntries: [PreparedImportEntry] = []
        var directCount = 0
        var transcodedCount = 0
        var savedToMacCount = 0
        var failedCount = 0
        var errorMessages: [String] = []

        let total = sources.count

        // 阶段 1：准备每首歌（兼容直传 / 不兼容自动转码到缓存目录 + 提取封面 + 可选保存副本到 Mac）
        for (idx, sourceTrack) in sources.enumerated() {
            try Task.checkCancellation()
            let baseProgress = Double(idx) / Double(total) * 0.65

            // 确保有完整元数据
            let meta: AudioMetadata
            if let existing = sourceTrack.metadata {
                meta = existing
            } else if let probed = try? await probe.probe(url: sourceTrack.sourceURL) {
                meta = probed
            } else {
                failedCount += 1
                errorMessages.append("无法读取音轨参数：\(sourceTrack.displayTitle)")
                continue
            }

            let hydratedTrack = AudioTrack(
                id: sourceTrack.id,
                sourceURL: sourceTrack.sourceURL,
                relativeSubpath: sourceTrack.relativeSubpath,
                metadata: meta,
                artworkData: sourceTrack.artworkData,
                state: sourceTrack.state
            )

            let isCompatible = hydratedTrack.compatibility(for: device).isDirectlyCompatible
            let shouldDirectCopy = isCompatible && sanitizedConfig.copyCompatibleDirectly

            let finalAudioURL: URL
            let finalMeta: AudioMetadata

            if shouldDirectCopy {
                onStatus("准备直传：\(hydratedTrack.displayTitle) (\(idx + 1)/\(total))", baseProgress)
                finalAudioURL = hydratedTrack.sourceURL
                finalMeta = meta
                directCount += 1

                if sanitizedConfig.alsoSaveCopyToMac {
                    if Self.saveCopyToMac(audioURL: finalAudioURL, relativeSubpath: hydratedTrack.relativeSubpath, config: sanitizedConfig) {
                        savedToMacCount += 1
                    }
                }
            } else {
                onStatus("正在转换为 \(sanitizedConfig.targetSummary)：\(hydratedTrack.displayTitle) (\(idx + 1)/\(total))", baseProgress)
                var transcodeConfig = sanitizedConfig
                transcodeConfig.outputDirectory = batchCacheDir
                transcodeConfig.copyCompatibleDirectly = false
                transcodeConfig.preserveFolderStructure = false

                do {
                    let result = try await converter.convert(
                        track: hydratedTrack,
                        device: device,
                        config: transcodeConfig
                    ) { trackProg in
                        let overall = (Double(idx) + trackProg) / Double(total) * 0.65
                        onStatus("正在转换 (\(idx + 1)/\(total))：\(hydratedTrack.displayTitle)", overall)
                    }
                    finalAudioURL = result.outputURL
                    finalMeta = (try? await probe.probe(url: result.outputURL)) ?? meta
                    transcodedCount += 1

                    if sanitizedConfig.alsoSaveCopyToMac {
                        if Self.saveCopyToMac(audioURL: finalAudioURL, relativeSubpath: hydratedTrack.relativeSubpath, config: sanitizedConfig) {
                            savedToMacCount += 1
                        }
                    }
                } catch {
                    failedCount += 1
                    errorMessages.append("转码失败 \(hydratedTrack.displayTitle)：\(error.localizedDescription)")
                    continue
                }
            }

            // 为支持彩屏封面的 iPod 提取规范化封面 JPEG，供 libgpod 写入 ArtworkDB/.ithmb
            var coverPath: String = ""
            if device.supportsArtwork && sanitizedConfig.artworkMode != .stripArtwork && meta.hasArtwork {
                let maxDim = min(device.maxArtworkDimension ?? 300, 500)
                if let jpegData = await probe.extractArtworkThumbnail(url: hydratedTrack.sourceURL, maxDimension: maxDim) {
                    let coverURL = batchCacheDir.appendingPathComponent("cover_\(idx).jpg")
                    if (try? jpegData.write(to: coverURL)) != nil {
                        coverPath = coverURL.path
                    }
                }
            }

            preparedEntries.append(
                PreparedImportEntry(
                    audioPath: finalAudioURL.path,
                    artworkPath: coverPath,
                    title: meta.title.isEmpty ? hydratedTrack.displayTitle : meta.title,
                    artist: meta.artist,
                    album: meta.album,
                    albumArtist: meta.albumArtist,
                    genre: meta.genre,
                    filetype: Self.ipodFileTypeDescription(for: finalAudioURL, codec: finalMeta.codecName),
                    durationMs: Int((finalMeta.durationSeconds * 1000.0).rounded()),
                    bitrateKbps: finalMeta.bitrateKbps ?? sanitizedConfig.bitrateKbps,
                    sampleRate: finalMeta.sampleRate > 0 ? finalMeta.sampleRate : sanitizedConfig.sampleRate,
                    sizeBytes: finalMeta.fileSizeBytes > 0 ? finalMeta.fileSizeBytes : Self.fileSize(at: finalAudioURL),
                    trackNumber: meta.trackNumber ?? 0,
                    discNumber: meta.discNumber ?? 0,
                    year: meta.year ?? 0
                )
            )
        }

        guard !preparedEntries.isEmpty else {
            return IPodImportSummary(
                directImportedCount: 0,
                transcodedImportedCount: 0,
                savedToMacCount: savedToMacCount,
                failedCount: failedCount,
                errorMessages: errorMessages
            )
        }

        // 阶段 2：生成 GKeyFile (.ini) 清单并调用 ipodtune-gpod import 写入 iPod 曲库、ArtworkDB 与 SQLite/hash72
        onStatus("正在写入 iPod 曲库与封面数据库…", 0.70)
        let specURL = batchCacheDir.appendingPathComponent("import_spec.ini")
        let iniContent = Self.buildGKeyFileContent(entries: preparedEntries)
        try iniContent.write(to: specURL, atomically: true, encoding: .utf8)

        try await runImportHelper(
            helperURL: helper,
            mountURL: mountURL,
            specURL: specURL,
            backupDir: backupDir,
            onProgress: { current, totalCount in
                let ratio = 0.70 + (Double(current) / Double(max(1, totalCount))) * 0.28
                onStatus("正在写入 iPod 设备 (\(current)/\(totalCount))…", ratio)
            }
        )

        onStatus("导入完成，正在刷新设备曲库…", 1.0)
        return IPodImportSummary(
            directImportedCount: directCount,
            transcodedImportedCount: transcodedCount,
            savedToMacCount: savedToMacCount,
            failedCount: failedCount,
            errorMessages: errorMessages
        )
    }

    // MARK: - Helpers

    /// 通过内核 statfs 判断挂载卷是否带有 MNT_DONTBROWSE (`nobrowse` 免磁盘模式静默挂载) 标志
    public static func isVolumeSilentNoBrowse(_ url: URL) -> Bool {
        var st = statfs()
        guard statfs(url.path, &st) == 0 else { return false }
        return (st.f_flags & UInt32(MNT_DONTBROWSE)) != 0
    }

    public static func findMountedIPodVolumes() -> [URL] {
        let fm = FileManager.default
        var candidatesByPath: [String: URL] = [:]

        // 1. 系统挂载卷列表（空 options 包含所有 nobrowse 隐藏卷）
        if let mounted = fm.mountedVolumeURLs(includingResourceValuesForKeys: [.isDirectoryKey], options: []) {
            for vol in mounted {
                let std = vol.standardizedFileURL
                if std.path.hasPrefix("/Volumes/") {
                    candidatesByPath[std.path] = std
                }
            }
        }

        // 2. 直接遍历 /Volumes（不跳过隐藏属性目录，仅排除 "." 开头）
        let volumesRoot = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        if let entries = try? fm.contentsOfDirectory(
            at: volumesRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        ) {
            for vol in entries where !vol.lastPathComponent.hasPrefix(".") {
                let std = vol.standardizedFileURL
                candidatesByPath[std.path] = std
            }
        }

        // 3. 合并 DiskArbitration 已追踪的静默挂载卷
        for vol in IPodDiskArbitrationManager.shared.currentMountedIPodURLs() {
            let std = vol.standardizedFileURL
            candidatesByPath[std.path] = std
        }

        return candidatesByPath.values
            .sorted { $0.path < $1.path }
            .filter { vol in
                var isDir: ObjCBool = false
                let controlPath = vol.appendingPathComponent("iPod_Control").path
                return fm.fileExists(atPath: controlPath, isDirectory: &isDir) && isDir.boolValue
            }
    }

    private static func saveCopyToMac(audioURL: URL, relativeSubpath: String?, config: ConversionConfig) -> Bool {
        let fm = FileManager.default
        var targetDir = config.outputDirectory
        if config.preserveFolderStructure, let sub = relativeSubpath, !sub.isEmpty {
            targetDir = targetDir.appendingPathComponent(sub, isDirectory: true)
        }
        do {
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            let dst = targetDir.appendingPathComponent(audioURL.lastPathComponent)
            if fm.fileExists(atPath: dst.path) {
                try fm.removeItem(at: dst)
            }
            try fm.copyItem(at: audioURL, to: dst)
            return true
        } catch {
            return false
        }
    }

    private static func ipodFileTypeDescription(for url: URL, codec: String) -> String {
        let c = codec.lowercased()
        let ext = url.pathExtension.lowercased()
        if c == "alac" { return "Apple Lossless audio file" }
        if c == "aac" || ext == "m4a" { return "AAC audio file" }
        if c == "mp3" || ext == "mp3" { return "MPEG audio file" }
        if ext == "aiff" || ext == "aif" { return "AIFF audio file" }
        if ext == "wav" { return "WAV audio file" }
        return "AAC audio file"
    }

    private static func fileSize(at url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private static func escapeGKeyValue(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    private static func buildGKeyFileContent(entries: [PreparedImportEntry]) -> String {
        var lines: [String] = []
        for (i, e) in entries.enumerated() {
            lines.append("[track_\(i)]")
            lines.append("audio_path=\(escapeGKeyValue(e.audioPath))")
            lines.append("artwork_path=\(escapeGKeyValue(e.artworkPath))")
            lines.append("title=\(escapeGKeyValue(e.title))")
            lines.append("artist=\(escapeGKeyValue(e.artist))")
            lines.append("album=\(escapeGKeyValue(e.album))")
            lines.append("album_artist=\(escapeGKeyValue(e.albumArtist))")
            lines.append("genre=\(escapeGKeyValue(e.genre))")
            lines.append("filetype=\(escapeGKeyValue(e.filetype))")
            lines.append("duration_ms=\(e.durationMs)")
            lines.append("bitrate=\(e.bitrateKbps)")
            lines.append("samplerate=\(e.sampleRate)")
            lines.append("size_bytes=\(e.sizeBytes)")
            lines.append("track_nr=\(e.trackNumber)")
            lines.append("cd_nr=\(e.discNumber)")
            lines.append("year=\(e.year)")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private func runProcess(executableURL: URL, arguments: [String]) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executableURL
                process.arguments = arguments

                let stdout = Pipe()
                let stderr = Pipe()
                process.standardOutput = stdout
                process.standardError = stderr

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: IPodSyncError.helperFailed(error.localizedDescription))
                    return
                }

                // 必须并发排空 stdout/stderr，避免输出超过 macOS 64KB Pipe 缓冲区导致子进程死锁
                let outBox = LockedDataBox()
                let errBox = LockedDataBox()
                let ioGroup = DispatchGroup()

                ioGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    outBox.set(stdout.fileHandleForReading.readDataToEndOfFile())
                    ioGroup.leave()
                }

                ioGroup.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    errBox.set(stderr.fileHandleForReading.readDataToEndOfFile())
                    ioGroup.leave()
                }

                ioGroup.wait()
                process.waitUntilExit()

                if process.terminationStatus == 0 {
                    continuation.resume(returning: outBox.get())
                } else {
                    let errStr = Self.formatHelperError(
                        errBox.get(),
                        exitCode: process.terminationStatus,
                        fallbackPrefix: "操作失败"
                    )
                    continuation.resume(throwing: IPodSyncError.helperFailed(errStr))
                }
            }
        }
    }

    private func runImportHelper(
        helperURL: URL,
        mountURL: URL,
        specURL: URL,
        backupDir: URL,
        onProgress: @escaping @Sendable (Int, Int) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = helperURL
            process.arguments = [
                "import",
                "--mount", mountURL.path,
                "--spec", specURL.path,
                "--backup-dir", backupDir.path
            ]

            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr

            let acc = ImportProgressAccumulator(onProgress: onProgress)
            stdout.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                guard !chunk.isEmpty else { return }
                acc.append(chunk)
            }

            process.terminationHandler = { proc in
                stdout.fileHandleForReading.readabilityHandler = nil
                if proc.terminationStatus == 0 {
                    continuation.resume(returning: ())
                } else {
                    let errData = stderr.fileHandleForReading.readDataToEndOfFile()
                    let errStr = Self.formatHelperError(
                        errData,
                        exitCode: proc.terminationStatus,
                        fallbackPrefix: "写入 iPod 失败"
                    )
                    continuation.resume(throwing: IPodSyncError.helperFailed(errStr))
                }
            }

            do {
                try process.run()
            } catch {
                stdout.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: IPodSyncError.helperFailed(error.localizedDescription))
            }
        }
    }

    /// 过滤 libgpod 冗余诊断日志，优先提取核心错误信息
    private static func formatHelperError(_ data: Data, exitCode: Int32, fallbackPrefix: String) -> String {
        let raw = String(decoding: data, as: UTF8.self)
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let meaningful = lines.filter { line in
            !line.hasPrefix("Could not find corresponding track (")
                && !line.hasPrefix("[mk_")
                && !line.contains("CRITICAL **:")
                && !line.contains("WARNING **:")
        }

        if !meaningful.isEmpty {
            return meaningful.suffix(3).joined(separator: "\n")
        }
        if !lines.isEmpty {
            return lines.suffix(3).joined(separator: "\n")
        }
        return "\(fallbackPrefix) (退出码 \(exitCode))"
    }
}

private struct HydratedTagEntry: Codable, Sendable {
    let title: String
    let artist: String
    let album: String
    let genre: String
}

private struct PreparedImportEntry {
    let audioPath: String
    let artworkPath: String
    let title: String
    let artist: String
    let album: String
    let albumArtist: String
    let genre: String
    let filetype: String
    let durationMs: Int
    let bitrateKbps: Int
    let sampleRate: Int
    let sizeBytes: Int64
    let trackNumber: Int
    let discNumber: Int
    let year: Int
}

private struct GpodListPayload: Decodable {
    let device: GpodDeviceInfoDTO
    let tracks: [GpodTrackDTO]
    let playlists: [GpodPlaylistDTO]?
}

private struct GpodPlaylistDTO: Decodable {
    let name: String
    let trackCount: Int
}

private struct GpodDeviceInfoDTO: Decodable {
    let generationEnum: Int
    let generationName: String
    let modelName: String
    let modelNumber: String
    let capacityGB: Double
    let supportsArtwork: Bool
    let checksumType: Int
    let canWriteDatabase: Bool
    let serialNumber: String
    let firewireGuid: String
    let firmwareVersion: String
}

private struct GpodTrackDTO: Decodable {
    let id: Int
    let dbid: String
    let title: String
    let artist: String
    let album: String
    let genre: String
    let filetype: String
    let durationMs: Int
    let bitrate: Int
    let samplerate: Int
    let sizeBytes: Int
    let trackNr: Int
    let year: Int
    let audioPath: String
    let artworkPath: String
    let bookmarkTimeMs: Int?
    let rememberPlaybackPosition: Bool?
}

private final class LockedDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    func set(_ newData: Data) { lock.lock(); data = newData; lock.unlock() }
    func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
}

private final class ImportProgressAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private let onProgress: @Sendable (Int, Int) -> Void

    init(onProgress: @escaping @Sendable (Int, Int) -> Void) {
        self.onProgress = onProgress
    }

    func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(data)
        guard let text = String(data: buffer, encoding: .utf8) else { return }
        let lines = text.components(separatedBy: .newlines)
        if lines.count <= 1 { return }
        buffer = Data((lines.last ?? "").utf8)

        for line in lines.dropLast() {
            if line.hasPrefix("PROGRESS ") {
                let parts = line.split(separator: " ")
                if parts.count == 3, let cur = Int(parts[1]), let tot = Int(parts[2]) {
                    onProgress(cur, tot)
                }
            }
        }
    }
}

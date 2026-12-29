import XCTest
@testable import iPodTuneCore

/// 测试 USB 型号识别、模拟挂载 iPod 的完整直传 + 不兼容格式自动转码导入 + 封面写入/读取 + 缓存位置 + 同时保存到 Mac
final class IPodDirectSyncTests: XCTestCase {
    private var tempDir: URL!
    private var locator: ToolLocator!
    private var probeService: MediaProbeService!
    private var converterService: AudioConverterService!
    private var syncService: IPodSyncService!

    override func setUpWithError() throws {
        locator = ToolLocator()
        try XCTSkipUnless(locator.isReady && locator.isGpodReady, "需要 ffmpeg / ffprobe / ipodtune-gpod")
        probeService = MediaProbeService(locator: locator)
        converterService = AudioConverterService(locator: locator)
        syncService = IPodSyncService(locator: locator)
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("iPodDirectSyncTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir, FileManager.default.fileExists(atPath: tempDir.path) {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testUSBProductIDMapsNano5GAccurately() {
        let usb = USBIPodPresence(
            usbProductId: 0x1265,
            usbSerial: "000A27002060BC9E",
            serialNumber: "YM010WPE72L",
            firewireGuid: "000A27002060BC9E",
            firmwareVersion: "1.0.2",
            volumeFormat: "HFSPLUS"
        )
        XCTAssertEqual(usb.matchedDeviceID, "ipod-nano-5g")
        XCTAssertEqual(usb.matchedDevice.name, "iPod nano 5G (摄像版)")
        XCTAssertEqual(usb.matchedDevice.maxSampleRate, 48000)
        XCTAssertTrue(usb.matchedDevice.supportsArtwork)
    }

    func testClassicMassStoragePIDClassification() {
        // 传统 USB 大容量存储架构 iPod 应支持免磁盘模式静默直连
        XCTAssertTrue(USBIPodPresence.isClassicMassStoragePID(0x1265)) // iPod nano 5G
        XCTAssertTrue(USBIPodPresence.isClassicMassStoragePID(0x1261)) // iPod classic 6G/7G
        XCTAssertTrue(USBIPodPresence.isClassicMassStoragePID(0x1209)) // iPod 5G Video
        XCTAssertTrue(USBIPodPresence.isClassicMassStoragePID(0x1303)) // iPod shuffle 4G

        // iOS 架构 iPod touch 不应走 USB 大容量存储静默挂载路径
        XCTAssertFalse(USBIPodPresence.isClassicMassStoragePID(0x1291)) // iPod touch 1G
        XCTAssertFalse(USBIPodPresence.isClassicMassStoragePID(0x12AA)) // iPod touch 5G/6G
        XCTAssertFalse(USBIPodPresence.isClassicMassStoragePID(0x12AB)) // iPod touch 7G
    }

    func testManualDisconnectStateLifecycle() {
        let mgr = IPodDiskArbitrationManager()
        let key = "000A27002060BC9E"
        XCTAssertFalse(mgr.isManuallyDisconnected(key: key))

        mgr.markManuallyDisconnected(deviceKey: key)
        XCTAssertTrue(mgr.isManuallyDisconnected(key: key))

        // 设备仍插在 USB 上时保持手动断开状态
        mgr.pruneRemovedUSBDevices(activeKeys: [key])
        XCTAssertTrue(mgr.isManuallyDisconnected(key: key))

        // 拔掉 USB 线后自动清除断开标记，下次插入恢复自动无感连接
        mgr.pruneRemovedUSBDevices(activeKeys: [])
        XCTAssertFalse(mgr.isManuallyDisconnected(key: key))
    }

    func testOfficialMacIconAndColorResolution() {
        // 1. 粉色 iPod nano 5G (YM010WPE72L) -> .pink & iPod16-Pink.icns
        let nano5Pink = IPodAppearanceResolver.resolve(
            deviceID: "ipod-nano-5g",
            familyId: 16,
            usbProductId: 0x1265,
            serialNumber: "YM010WPE72L"
        )
        XCTAssertEqual(nano5Pink.shellColor, .pink)
        XCTAssertEqual(nano5Pink.shellColor?.displayName, "粉色")
        XCTAssertEqual(nano5Pink.iconName, "iPod16-Pink")
        XCTAssertNotNil(nano5Pink.iconURL, "macOS 应能定位系统自带的 iPod16-Pink.icns")

        // 2. 黑色 iPod classic (YMV) -> .black & iPod11-Black.icns
        let classicBlack = IPodAppearanceResolver.resolve(
            deviceID: "ipod-classic-6g-7g",
            familyId: 11,
            usbProductId: 0x1261,
            serialNumber: "8K940ABCYMV"
        )
        XCTAssertEqual(classicBlack.shellColor, .black)
        XCTAssertEqual(classicBlack.iconName, "iPod11-Black")
        XCTAssertNotNil(classicBlack.iconURL)

        // 3. 2015 款蓝色 iPod nano 7G (GK62) -> .blue & iPod18A-Blue.icns
        let nano7Blue = IPodAppearanceResolver.resolve(
            deviceID: "ipod-nano-7g",
            familyId: 18,
            usbProductId: 0x1267,
            serialNumber: "DCYABC12GK62"
        )
        XCTAssertEqual(nano7Blue.shellColor, .blue)
        XCTAssertEqual(nano7Blue.iconName, "iPod18A-Blue")
        XCTAssertNotNil(nano7Blue.iconURL)

        // 4. U2 黑红特别版 iPod photo (TM2) -> .blackRed & iPod5-BlackRed.icns
        let u2Photo = IPodAppearanceResolver.resolve(
            deviceID: "ipod-4g-photo",
            familyId: 5,
            usbProductId: 0x1204,
            serialNumber: "JQ512ABCTM2"
        )
        XCTAssertEqual(u2Photo.shellColor, .blackRed)
        XCTAssertEqual(u2Photo.iconName, "iPod5-BlackRed")
        XCTAssertNotNil(u2Photo.iconURL)
    }

    func testEndToEndImportAutoTranscodeArtworkAndSaveMacCopy() async throws {
        let ffmpeg = try XCTUnwrap(locator.ffmpegURL)
        let helper = try XCTUnwrap(locator.gpodHelperURL)

        let mockMount = tempDir.appendingPathComponent("MockIPod", isDirectory: true)
        let customCache = tempDir.appendingPathComponent("CustomCache", isDirectory: true)
        let macSaveDir = tempDir.appendingPathComponent("MacSavedCopies", isDirectory: true)

        // 1. 初始化模拟彩屏 iPod（iPod 5G Video MA147，支持 ArtworkDB 封面）
        try runSync(helper, args: ["init-mock", "--mount", mockMount.path, "--model", "MA147", "--name", "TestIPod"])

        // 2. 生成两首测试歌曲：
        // (a) 设备不支持的 24-bit/96kHz FLAC（含 600x600 彩色封面与中文元数据）
        let coverURL = tempDir.appendingPathComponent("cover.jpg")
        try runSync(ffmpeg, args: [
            "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "color=c=0x7b2cbf:s=600x600",
            "-frames:v", "1", coverURL.path
        ])

        let flacURL = tempDir.appendingPathComponent("UnsupportedHiRes.flac")
        try runSync(ffmpeg, args: [
            "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "sine=frequency=520:sample_rate=96000:duration=2",
            "-i", coverURL.path,
            "-map", "0:a:0", "-map", "1:v:0",
            "-c:a", "flac", "-sample_fmt", "s32", "-bits_per_raw_sample", "24", "-ac", "2",
            "-c:v", "mjpeg", "-disposition:v:0", "attached_pic",
            "-metadata", "title=晴天高解析测试",
            "-metadata", "artist=测试艺人",
            "-metadata", "album=无损测试专辑",
            "-metadata", "track=1/10",
            "-metadata", "date=2009",
            flacURL.path
        ])

        // (b) 原生兼容的 16-bit/44.1kHz AAC .m4a（含封面）
        let aacURL = tempDir.appendingPathComponent("NativeCompatible.m4a")
        try runSync(ffmpeg, args: [
            "-y", "-hide_banner", "-loglevel", "error",
            "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=44100:duration=2",
            "-i", coverURL.path,
            "-map", "0:a:0", "-map", "1:v:0",
            "-c:a", "aac_at", "-b:a", "256k", "-ar", "44100", "-ac", "2",
            "-c:v", "mjpeg", "-disposition:v:0", "attached_pic",
            "-metadata", "title=直传测试单曲",
            "-metadata", "artist=原生兼容歌手",
            "-metadata", "album=直传专辑",
            aacURL.path
        ])

        // 3. 加载初始空设备状态
        let initialStateOpt = await syncService.loadMountedIPod(mountURL: mockMount, cacheDirectory: customCache)
        let initialState = try XCTUnwrap(initialStateOpt)
        XCTAssertEqual(initialState.tracks.count, 0)

        let flacMeta = try await probeService.probe(url: flacURL)
        let aacMeta = try await probeService.probe(url: aacURL)
        let sources = [
            AudioTrack(sourceURL: flacURL, metadata: flacMeta, state: .idle),
            AudioTrack(sourceURL: aacURL, metadata: aacMeta, state: .idle)
        ]

        // 4. 执行导入：不兼容 FLAC 自动转为 AAC 256k，原生 AAC 直传，并同时保存一份到 Mac
        let config = ConversionConfig(
            format: .aac,
            bitrateKbps: 256,
            sampleRate: 44100,
            bitDepth: 16,
            artworkMode: .optimizeForDevice,
            copyCompatibleDirectly: true,
            preserveFolderStructure: false,
            alsoSaveCopyToMac: true,
            outputDirectory: macSaveDir,
            cacheDirectory: customCache
        )

        let summary = try await syncService.importTracksToIPod(
            sources: sources,
            connected: initialState,
            config: config,
            converter: converterService,
            probe: probeService
        ) { _, _ in }

        XCTAssertEqual(summary.directImportedCount, 1)
        XCTAssertEqual(summary.transcodedImportedCount, 1)
        XCTAssertEqual(summary.savedToMacCount, 2)
        XCTAssertEqual(summary.failedCount, 0)

        // 5. 重新从模拟 iPod 读取设备内曲库与封面
        let reloadedOpt = await syncService.loadMountedIPod(mountURL: mockMount, cacheDirectory: customCache)
        let reloaded = try XCTUnwrap(reloadedOpt)
        XCTAssertEqual(reloaded.tracks.count, 2)

        let titles = Set(reloaded.tracks.map(\.title))
        XCTAssertTrue(titles.contains("晴天高解析测试"))
        XCTAssertTrue(titles.contains("直传测试单曲"))

        for tr in reloaded.tracks {
            let audioURL = try XCTUnwrap(tr.audioURL, "每首曲目必须解析出设备内真实音频路径")
            XCTAssertTrue(FileManager.default.fileExists(atPath: audioURL.path), "设备内音频文件应存在")
            let probed = try await probeService.probe(url: audioURL)
            XCTAssertEqual(probed.codecName, "aac")
            XCTAssertEqual(probed.sampleRate, 44100)

            let artURL = try XCTUnwrap(tr.artworkURL, "彩屏 iPod 应能从 ArtworkDB 提取出专辑封面")
            XCTAssertTrue(FileManager.default.fileExists(atPath: artURL.path))
            XCTAssertTrue(
                artURL.path.contains("/DeviceArtwork/\(reloaded.cacheFolderName)/"),
                "封面缓存应按设备专属目录隔离，实际路径：\(artURL.path)"
            )
        }

        let expectedBackupDir = customCache
            .appendingPathComponent("DBBackups", isDirectory: true)
            .appendingPathComponent(reloaded.cacheFolderName, isDirectory: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedBackupDir.path), "DB 备份应按设备专属目录隔离")

        // 6. 校验同时保存到 Mac 目录的副本存在
        XCTAssertTrue(FileManager.default.fileExists(atPath: macSaveDir.appendingPathComponent("UnsupportedHiRes.m4a").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: macSaveDir.appendingPathComponent("NativeCompatible.m4a").path))

        // 7. 校验自定义缓存目录中的临时 ImportBatch 已被清理
        let cacheContents = (try? FileManager.default.contentsOfDirectory(atPath: customCache.path)) ?? []
        XCTAssertFalse(cacheContents.contains { $0.hasPrefix("ImportBatch-") }, "导入完成后应自动清理临时批次缓存")

        // 8. 验证播放进度同步与「继续播放」播放列表覆盖更新
        let track1 = try XCTUnwrap(reloaded.tracks.first(where: { $0.title == "晴天高解析测试" }))
        let track2 = try XCTUnwrap(reloaded.tracks.first(where: { $0.title == "直传测试单曲" }))

        let syncedMs1 = try await syncService.syncPlaybackProgressToIPod(
            track: track1,
            positionSeconds: 45.5,
            connected: reloaded,
            cacheDirectory: customCache
        )
        XCTAssertEqual(syncedMs1, 45500)

        let afterSync1Opt = await syncService.loadMountedIPod(mountURL: mockMount, cacheDirectory: customCache)
        let afterSync1 = try XCTUnwrap(afterSync1Opt)
        let continuePlaylists1 = afterSync1.playlistSummaries.filter { $0.name == "继续播放" }
        XCTAssertEqual(continuePlaylists1.count, 1, "应只创建一个「继续播放」播放列表")
        XCTAssertEqual(continuePlaylists1.first?.trackCount, 1)
        let reloadedTrack1 = try XCTUnwrap(afterSync1.tracks.first(where: { $0.dbid == track1.dbid }))
        XCTAssertEqual(reloadedTrack1.bookmarkTimeMs, 45500)
        XCTAssertTrue(reloadedTrack1.rememberPlaybackPosition)

        // 第二次同步另一首歌：应覆盖同一「继续播放」列表，并清理上一首歌的书签标记
        let syncedMs2 = try await syncService.syncPlaybackProgressToIPod(
            track: track2,
            positionSeconds: 78.2,
            connected: afterSync1,
            cacheDirectory: customCache
        )
        XCTAssertEqual(syncedMs2, 78200)

        let afterSync2Opt = await syncService.loadMountedIPod(mountURL: mockMount, cacheDirectory: customCache)
        let afterSync2 = try XCTUnwrap(afterSync2Opt)
        let continuePlaylists2 = afterSync2.playlistSummaries.filter { $0.name == "继续播放" }
        XCTAssertEqual(continuePlaylists2.count, 1, "第二次同步应直接覆盖同一个「继续播放」列表，不能重复生成")
        XCTAssertEqual(continuePlaylists2.first?.trackCount, 1)
        let reloadedTrack1After2 = try XCTUnwrap(afterSync2.tracks.first(where: { $0.dbid == track1.dbid }))
        let reloadedTrack2After2 = try XCTUnwrap(afterSync2.tracks.first(where: { $0.dbid == track2.dbid }))
        XCTAssertEqual(reloadedTrack1After2.bookmarkTimeMs, 0)
        XCTAssertFalse(reloadedTrack1After2.rememberPlaybackPosition)
        XCTAssertEqual(reloadedTrack2After2.bookmarkTimeMs, 78200)
        XCTAssertTrue(reloadedTrack2After2.rememberPlaybackPosition)

        // 9. 验证删除曲目：删除其中 1 首并校验数据库与磁盘文件均已移除
        let targetToDelete = reloadedTrack1After2
        let deletedAudioURL = try XCTUnwrap(targetToDelete.audioURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: deletedAudioURL.path))

        let deletedCount = try await syncService.deleteTracksFromIPod(
            tracks: [targetToDelete],
            connected: reloaded,
            cacheDirectory: customCache
        )
        XCTAssertEqual(deletedCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: deletedAudioURL.path), "删除后应同步清理设备磁盘上的音频文件")

        let afterDeleteOpt = await syncService.loadMountedIPod(mountURL: mockMount, cacheDirectory: customCache)
        let afterDelete = try XCTUnwrap(afterDeleteOpt)
        XCTAssertEqual(afterDelete.tracks.count, 1)
        XCTAssertEqual(afterDelete.tracks.first?.title, "直传测试单曲")
    }

    func testLargeProcessOutputNeverDeadlocksAndLiveScanWorks() async throws {
        // 如果本机挂载了真实 iPod，验证读取大曲库 (>64KB Pipe 缓冲) 不会死锁、准确识别型号，且 M4A 歌手名已从内嵌标签补全
        let mounted = IPodSyncService.findMountedIPodVolumes()
        if !mounted.isEmpty {
            let devices = await syncService.scanConnectedIPods(cacheDirectory: tempDir)
            XCTAssertFalse(devices.isEmpty, "应能扫描并识别已挂载的真实 iPod")
            let first = try XCTUnwrap(devices.first)
            XCTAssertTrue(first.isMounted)
            XCTAssertFalse(first.recognizedDevice.name.isEmpty)

            let m4aTracks = first.tracks.filter { $0.audioURL?.pathExtension.lowercased() == "m4a" }
            if !m4aTracks.isEmpty {
                let withArtist = m4aTracks.filter { !$0.artist.isEmpty }
                XCTAssertGreaterThan(withArtist.count, 0, "M4A 歌曲应能从文件内嵌标签自动补全歌手名称")
            }
        }
    }

    func testPerDeviceCacheFolderIsolationForSameModelIPods() {
        let folderA = ConnectedIPodState.makeCacheFolderName(
            volumeName: "iPod",
            firewireGuid: "000A27002060BC9E",
            serialNumber: "YM012345ABC",
            mountURL: URL(fileURLWithPath: "/Volumes/iPod")
        )
        let folderB = ConnectedIPodState.makeCacheFolderName(
            volumeName: "iPod",
            firewireGuid: "0x000A270013FC3736",
            serialNumber: "8K005CVT9ZS",
            mountURL: URL(fileURLWithPath: "/Volumes/iPod 1")
        )
        XCTAssertNotEqual(folderA, folderB, "同型号同名卷的物理设备必须分配不同的缓存目录")
        XCTAssertEqual(folderA, "iPod_000A27002060BC9E")
        XCTAssertEqual(folderB, "iPod_000A270013FC3736")
        XCTAssertFalse(folderA.contains("/"))
        XCTAssertFalse(folderB.contains("/"))
    }

    private func runSync(_ executable: URL, args: [String]) throws {
        let proc = Process()
        proc.executableURL = executable
        proc.arguments = args
        let stderr = Pipe()
        proc.standardError = stderr
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            XCTFail("命令失败 (\(proc.terminationStatus)): \(err)")
        }
    }
}

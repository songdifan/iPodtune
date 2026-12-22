import SwiftUI
import AppKit
import UniformTypeIdentifiers
import iPodTuneCore

/// 已连接的真实 iPod 管理视图：展示实机型号、设备内歌曲与封面、点击直接播放、拖拽/选择导入
struct ConnectedDeviceView: View {
    @Bindable var viewModel: AppViewModel
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            if let errorMsg = viewModel.deviceErrorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.orange)
                    Text(errorMsg)
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button {
                        viewModel.deviceErrorMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.12))
            }

            if let summary = viewModel.lastDeviceImportSummary {
                HStack(spacing: 10) {
                    Image(systemName: summary.failedCount == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(summary.failedCount == 0 ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已导入 iPod：直传 \(summary.directImportedCount) 首 · 自动转码导入 \(summary.transcodedImportedCount) 首" + (summary.failedCount > 0 ? " · 失败 \(summary.failedCount) 首" : ""))
                            .font(.system(size: 12, weight: .medium))
                        if summary.savedToMacCount > 0 {
                            Text("已同时保存 \(summary.savedToMacCount) 首副本到 Mac 目录：\(viewModel.config.outputDirectory.lastPathComponent)")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.secondary)
                        }
                    }
                    Spacer()
                    if summary.savedToMacCount > 0 {
                        Button("查看 Mac 副本") {
                            viewModel.openOutputDirectoryInFinder()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Button {
                        viewModel.lastDeviceImportSummary = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color.green.opacity(0.10))
            }

            if let connected = viewModel.activeConnectedIPod {
                deviceHeaderCard(connected)
                Divider()

                if !connected.isMounted {
                    unmountedGuideView(connected)
                } else {
                    mountedLibraryView(connected)
                }
            } else {
                noDeviceView
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard viewModel.activeConnectedIPod?.isMounted == true else { return false }
            return handleDrop(providers: providers)
        }
        .overlay {
            if isDropTargeted && viewModel.activeConnectedIPod?.isMounted == true {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [8, 5]))
                    .background(Color.accentColor.opacity(0.06))
                    .padding(10)
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 32))
                                .foregroundStyle(Color.accentColor)
                            Text("松开鼠标，立即检测并导入到 \(viewModel.activeConnectedIPod?.recognizedDevice.name ?? "iPod")")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .padding(18)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - 顶部实机信息卡

    private func deviceHeaderCard(_ connected: ConnectedIPodState) -> some View {
        HStack(spacing: 14) {
            IPodIllustrationView(device: connected.recognizedDevice, height: 74)
                .frame(width: 68, height: 80)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(connected.recognizedDevice.name)
                        .font(.system(size: 16, weight: .semibold))
                    if connected.isMounted {
                        Label("直连就绪 · 免磁盘模式", systemImage: "bolt.horizontal.circle.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.12), in: Capsule())
                    } else if connected.isManuallyDisconnected {
                        Label("已安全断开", systemImage: "checkmark.shield.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    } else {
                        Label("USB 已识别 · 待唤醒", systemImage: "cable.connector")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                }

                HStack(spacing: 10) {
                    if !connected.serialNumber.isEmpty {
                        Text("序列号：\(connected.serialNumber)")
                    }
                    if !connected.firmwareVersion.isEmpty {
                        Text("固件：\(connected.firmwareVersion)")
                    }
                    if !connected.volumeFormat.isEmpty {
                        Text("格式：\(connected.volumeFormat)")
                    }
                    if connected.isMounted {
                        Text("曲目：\(connected.tracks.count) 首")
                    }
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color.secondary)

                if connected.isMounted && connected.totalCapacityBytes > 0 {
                    HStack(spacing: 8) {
                        ProgressView(value: connected.usedCapacityRatio)
                            .frame(width: 150)
                        Text("已用 \(formatBytes(connected.usedCapacityBytes)) / 共 \(formatBytes(connected.totalCapacityBytes))（剩余 \(formatBytes(connected.availableCapacityBytes))）")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 8) {
                    if connected.isMounted {
                        Button {
                            viewModel.pickFilesToImportToDevice()
                        } label: {
                            Label("导入歌曲", systemImage: "plus.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)

                        Button {
                            viewModel.pickFolderToImportToDevice()
                        } label: {
                            Label("导入文件夹", systemImage: "folder.badge.plus")
                        }
                        .buttonStyle(.bordered)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        Task { await viewModel.refreshConnectedDevices(autoSelectIfFound: false) }
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.isScanningDevices)

                    if connected.isMounted {
                        Button {
                            viewModel.ejectActiveDevice()
                        } label: {
                            Label("安全断开", systemImage: "eject.fill")
                                .font(.system(size: 11.5))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }

    // MARK: - 状态分支 A：USB 已识别但尚未连接（自动唤醒中 / 已安全断开 / 手动一键无感连接）

    private func unmountedGuideView(_ connected: ConnectedIPodState) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                IPodIllustrationView(device: connected.recognizedDevice, height: 152)
                    .padding(.top, 18)

                VStack(spacing: 6) {
                    Text("已通过 USB 精准识别到您的 \(connected.recognizedDevice.name)")
                        .font(.system(size: 16, weight: .semibold))
                    Text("序列号 \(connected.serialNumber.isEmpty ? "—" : connected.serialNumber) · GUID \(connected.firewireGuid.isEmpty ? "—" : connected.firewireGuid) · 固件 \(connected.firmwareVersion.isEmpty ? "—" : connected.firmwareVersion)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color.secondary)
                }

                if viewModel.isScanningDevices || viewModel.isRemountingDevice {
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.regular)
                        Text("正在免磁盘模式无感连接您的 \(connected.recognizedDevice.name)…")
                            .font(.system(size: 13, weight: .medium))
                        Text("无需在访达启用磁盘用途，系统将在后台静默建立安全连接并读取曲库。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.secondary)
                    }
                    .padding(18)
                    .frame(maxWidth: 460)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                } else if connected.isManuallyDisconnected {
                    VStack(spacing: 10) {
                        Label("已安全断开连接，现在可直接拔下 USB 数据线", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Color.green)
                        Text("若需继续传歌或管理曲库，无需重新插拔，直接点击下方按钮即可重新无感连接。")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(16)
                    .frame(maxWidth: 480)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))

                    Button {
                        viewModel.remountActiveDevice()
                    } label: {
                        Label("重新无感连接", systemImage: "bolt.horizontal.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("免磁盘模式无感直连", systemImage: "bolt.horizontal.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.accentColor)

                        Text("无需在访达开启「启用磁盘用途」，也不会在桌面弹出磁盘图标。点击下方按钮即可立即在后台唤醒并读取设备内全部歌曲与封面。")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: 480, alignment: .leading)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))

                    Button {
                        viewModel.remountActiveDevice()
                    } label: {
                        Label("一键无感连接（免开启磁盘模式）", systemImage: "bolt.horizontal.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    // MARK: - 状态分支 B：磁盘已挂载，展示设备内歌曲与封面，点击直接播放

    private func mountedLibraryView(_ connected: ConnectedIPodState) -> some View {
        VStack(spacing: 0) {
            if connected.hydratedTrackCount > 0 {
                HStack(spacing: 10) {
                    Image(systemName: "tag.fill")
                        .foregroundStyle(Color.accentColor)
                    Text("已从 M4A / 音频文件内嵌标签自动补全 \(connected.hydratedTrackCount) 首歌曲的歌手与专辑信息（原 iPod 数据库中为空）。")
                        .font(.system(size: 11.5))
                        .lineLimit(2)
                    Spacer()
                    if connected.canWriteDatabase {
                        Button {
                            viewModel.repairConnectedDeviceTags()
                        } label: {
                            if viewModel.isRepairingDeviceTags {
                                ProgressView().controlSize(.mini)
                            } else {
                                Text("同步写回 iPod 机身")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(viewModel.isRepairingDeviceTags || viewModel.isImportingToDevice)
                        .help("将补全后的歌手与专辑名写入 iPod 机身数据库，拔线后在 iPod 屏幕上也能正常按歌手浏览")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.09))
                Divider()
            }

            // 搜索栏与提示
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color.secondary)
                        .font(.system(size: 12))
                    TextField("搜索设备内歌曲、歌手或专辑…", text: $viewModel.deviceTrackSearchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                    if !viewModel.deviceTrackSearchText.isEmpty {
                        Button {
                            viewModel.deviceTrackSearchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Color.secondary)
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
                .frame(maxWidth: 280)

                Spacer()

                Text("支持直接拖入音乐文件或文件夹到此列表导入 iPod")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            if viewModel.filteredDeviceTracks.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: connected.tracks.isEmpty ? "music.note.list" : "magnifyingglass")
                        .font(.system(size: 34))
                        .foregroundStyle(Color.secondary)
                    Text(connected.tracks.isEmpty ? "当前 iPod 曲库暂无歌曲" : "未找到匹配的歌曲")
                        .font(.system(size: 15, weight: .semibold))
                    if connected.tracks.isEmpty {
                        Text("您可以直接拖拽 FLAC / AAC / MP3 / ALAC 等音乐文件到此窗口，不兼容格式将自动转换后导入。")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 380)
                        Button {
                            viewModel.pickFilesToImportToDevice()
                        } label: {
                            Label("选择歌曲导入 iPod", systemImage: "plus.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(viewModel.filteredDeviceTracks) { track in
                            DeviceTrackRowView(
                                track: track,
                                showArtwork: connected.recognizedDevice.supportsArtwork,
                                isCurrentTrack: viewModel.audioPlayer.currentTrackID == track.id,
                                isPlaying: viewModel.audioPlayer.currentTrackID == track.id && viewModel.audioPlayer.isPlaying,
                                isLoading: viewModel.audioPlayer.currentTrackID == track.id && viewModel.audioPlayer.isLoading,
                                onTogglePlay: { viewModel.togglePlayback(for: track) },
                                onReveal: { viewModel.revealDeviceTrackInFinder(track) },
                                loadFallbackArtwork: { await viewModel.loadEmbeddedArtworkIfNeeded(for: track) }
                            )
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    private var noDeviceView: some View {
        VStack(spacing: 14) {
            Image(systemName: "ipod")
                .font(.system(size: 42))
                .foregroundStyle(Color.secondary)
            Text("未检测到已接入的 iPod")
                .font(.system(size: 16, weight: .semibold))
            Text("请使用 USB 数据线将 iPod 连接到 Mac，点击下方刷新即可自动识别型号与曲库。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.secondary)
            Button {
                Task { await viewModel.refreshConnectedDevices(autoSelectIfFound: true) }
            } label: {
                Label("扫描已连接的 iPod", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let group = DispatchGroup()
        let collector = DroppedURLCollector()

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    if let data = item as? Data,
                       let url = URL(dataRepresentation: data, relativeTo: nil) {
                        collector.append(url)
                    } else if let url = item as? URL {
                        collector.append(url)
                    }
                }
            }
        }

        group.notify(queue: .main) {
            let urls = collector.urls
            if !urls.isEmpty {
                viewModel.stageURLsForDeviceImport(urls)
            }
        }
        return true
    }
}

private final class DroppedURLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [URL] = []
    func append(_ u: URL) { lock.lock(); items.append(u); lock.unlock() }
    var urls: [URL] { lock.lock(); defer { lock.unlock() }; return items }
}

private struct DeviceTrackRowView: View {
    let track: IPodLibraryTrack
    let showArtwork: Bool
    let isCurrentTrack: Bool
    let isPlaying: Bool
    let isLoading: Bool
    let onTogglePlay: () -> Void
    let onReveal: () -> Void
    let loadFallbackArtwork: () async -> URL?

    @State private var isHovering = false
    @State private var fallbackArtworkURL: URL?

    var body: some View {
        let displayedArtworkURL = track.artworkURL ?? fallbackArtworkURL

        HStack(spacing: 12) {
            Button(action: onTogglePlay) {
                ZStack {
                    DeviceTrackCoverThumb(artworkURL: displayedArtworkURL, showArtwork: showArtwork)
                    if isLoading {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color.black.opacity(0.45))
                            .frame(width: 44, height: 44)
                        ProgressView().controlSize(.small)
                    } else if isPlaying || isHovering || isCurrentTrack {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color.black.opacity(isPlaying ? 0.36 : 0.44))
                            .frame(width: 44, height: 44)
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.white)
                    }
                }
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .help(isPlaying ? "暂停播放" : "在 Mac 上直接播放此歌曲")

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(track.displayTitle)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(track.formattedDuration)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color.secondary)
                }

                Text(track.displayArtistAlbum)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)

                if !track.formattedTechSummary.isEmpty {
                    Text(track.formattedTechSummary)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color.secondary)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button(action: onTogglePlay) {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle")
                        .font(.system(size: 16))
                        .foregroundStyle(isCurrentTrack ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.borderless)
                .help(isPlaying ? "暂停" : "播放")

                if track.audioURL != nil {
                    Button(action: onReveal) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .help("在访达中定位设备内的音频文件")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            isCurrentTrack
                ? Color.accentColor.opacity(0.08)
                : Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isCurrentTrack ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.06),
                    lineWidth: isCurrentTrack ? 1.2 : 1
                )
        )
        .task(id: track.id) {
            guard showArtwork, track.artworkURL == nil, fallbackArtworkURL == nil else { return }
            fallbackArtworkURL = await loadFallbackArtwork()
        }
    }
}

private struct DeviceTrackCoverThumb: View {
    let artworkURL: URL?
    let showArtwork: Bool

    var body: some View {
        ZStack {
            if showArtwork, let url = artworkURL, let nsImage = NSImage(contentsOf: url) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8)
                    )
            } else {
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color.secondary.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: "music.note")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.secondary)
            }
        }
    }
}

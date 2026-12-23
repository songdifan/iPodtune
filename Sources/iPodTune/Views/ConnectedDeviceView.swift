import SwiftUI
import AppKit
import UniformTypeIdentifiers
import iPodTuneCore

/// 已连接的真实 iPod 管理视图：展示实机型号、设备内歌曲与封面、点击直接播放、拖拽/选择导入
struct ConnectedDeviceView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var isDropTargeted = false

    private var theme: AppTheme { AppTheme(colorScheme: colorScheme) }

    var body: some View {
        VStack(spacing: 0) {
            if viewModel.isDeletingDeviceTracks {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在从 iPod 删除歌曲并更新数据库…")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.red.opacity(0.10))
            }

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
        .background(theme.windowBackground)
        .alert(deleteConfirmationTitle, isPresented: $viewModel.isShowingDeleteConfirmation) {
            Button("确认删除", role: .destructive) {
                viewModel.confirmDeletePendingDeviceTracks()
            }
            Button("取消", role: .cancel) {
                viewModel.cancelPendingDeviceDelete()
            }
        } message: {
            Text(deleteConfirmationMessage)
        }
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

    // MARK: - 顶部实机信息卡（Mac 原生访达风格 + 分色官方实机图）

    private func deviceHeaderCard(_ connected: ConnectedIPodState) -> some View {
        let appearance = IPodAppearanceResolver.resolve(for: connected)

        return HStack(spacing: 14) {
            ConnectedIPodIconView(connected: connected, size: 76)
                .frame(width: 76, height: 78)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(connected.volumeName.isEmpty ? connected.recognizedDevice.name : connected.volumeName)
                        .font(.system(size: 17, weight: .semibold))
                    if let color = appearance.shellColor {
                        IPodColorBadgeView(color: color)
                    }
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
                    Text(connected.recognizedDevice.name)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.primary.opacity(0.75))
                    if !connected.serialNumber.isEmpty {
                        Text("序列号：\(connected.serialNumber)")
                    }
                    if !connected.firmwareVersion.isEmpty {
                        Text("固件：\(connected.firmwareVersion)")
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
        .background(theme.barBackground)
    }

    // MARK: - 状态分支 A：USB 已识别但尚未连接（自动唤醒中 / 已安全断开 / 手动一键无感连接）

    private func unmountedGuideView(_ connected: ConnectedIPodState) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                ConnectedIPodIconView(connected: connected, size: 138)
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

            // 分类浏览切换 + 搜索栏 + 排序控制栏
            HStack(spacing: 10) {
                Picker("", selection: $viewModel.deviceBrowseMode) {
                    ForEach(DeviceLibraryBrowseMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color.secondary)
                        .font(.system(size: 12))
                    TextField("搜索歌曲、歌手或专辑…", text: $viewModel.deviceTrackSearchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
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
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
                .frame(minWidth: 140, maxWidth: 230)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Picker("排序", selection: $viewModel.deviceSortField) {
                        ForEach(DeviceTrackSortField.allCases) { field in
                            Text(field.rawValue).tag(field)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 96)
                    .controlSize(.small)

                    Button {
                        viewModel.deviceSortAscending.toggle()
                    } label: {
                        Image(systemName: viewModel.deviceSortAscending ? "arrow.up" : "arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.secondary)
                            .frame(width: 22, height: 22)
                            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help(viewModel.deviceSortAscending ? "当前升序，点击切换降序" : "当前降序，点击切换升序")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(theme.barBackground)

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
                switch viewModel.deviceBrowseMode {
                case .allTracks:
                    trackListScrollView(
                        tracks: viewModel.displayedDeviceTracks,
                        showArtwork: connected.recognizedDevice.supportsArtwork
                    )
                case .byArtist:
                    groupedMasterDetailView(
                        groups: viewModel.artistGroups,
                        selectedGroup: viewModel.activeArtistGroup,
                        isAlbumMode: false,
                        showArtwork: connected.recognizedDevice.supportsArtwork
                    ) { picked in
                        viewModel.selectedArtistGroupID = picked.id
                    }
                case .byAlbum:
                    groupedMasterDetailView(
                        groups: viewModel.albumGroups,
                        selectedGroup: viewModel.activeAlbumGroup,
                        isAlbumMode: true,
                        showArtwork: connected.recognizedDevice.supportsArtwork
                    ) { picked in
                        viewModel.selectedAlbumGroupID = picked.id
                    }
                }
            }
        }
    }

    private func trackListScrollView(tracks: [IPodLibraryTrack], showArtwork: Bool) -> some View {
        let actionDisabled = viewModel.isDeletingDeviceTracks || viewModel.isImportingToDevice
        return ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(tracks) { track in
                    DeviceTrackRowView(
                        track: track,
                        showArtwork: showArtwork,
                        isCurrentTrack: viewModel.audioPlayer.currentTrackID == track.id,
                        isPlaying: viewModel.audioPlayer.currentTrackID == track.id && viewModel.audioPlayer.isPlaying,
                        isLoading: viewModel.audioPlayer.currentTrackID == track.id && viewModel.audioPlayer.isLoading,
                        isActionDisabled: actionDisabled,
                        onTogglePlay: { viewModel.togglePlayback(for: track) },
                        onReveal: { viewModel.revealDeviceTrackInFinder(track) },
                        onDelete: { viewModel.requestDeleteDeviceTrack(track) },
                        loadFallbackArtwork: { await viewModel.loadEmbeddedArtworkIfNeeded(for: track) }
                    )
                }
            }
            .padding(12)
        }
    }

    private func groupedMasterDetailView(
        groups: [DeviceTrackGroup],
        selectedGroup: DeviceTrackGroup?,
        isAlbumMode: Bool,
        showArtwork: Bool,
        onSelect: @escaping (DeviceTrackGroup) -> Void
    ) -> some View {
        HStack(spacing: 0) {
            // 左侧：歌手或专辑分类目录
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(groups) { group in
                        let isSelected = selectedGroup?.id == group.id
                        DeviceGroupListRowView(
                            group: group,
                            isAlbumMode: isAlbumMode,
                            showArtwork: showArtwork,
                            isSelected: isSelected,
                            onSelect: { onSelect(group) },
                            loadFallbackArtwork: {
                                guard let tr = group.artworkTrack else { return nil }
                                return await viewModel.loadEmbeddedArtworkIfNeeded(for: tr)
                            }
                        )
                    }
                }
                .padding(8)
            }
            .frame(width: isAlbumMode ? 215 : 195)
            .background(Color(nsColor: .underPageBackgroundColor).opacity(0.65))

            Divider()

            // 右侧：选中歌手 / 专辑详情头卡 + 曲目列表
            if let active = selectedGroup {
                VStack(spacing: 0) {
                    DeviceGroupHeaderCardView(
                        group: active,
                        isAlbumMode: isAlbumMode,
                        showArtwork: showArtwork,
                        isActionDisabled: viewModel.isDeletingDeviceTracks || viewModel.isImportingToDevice,
                        onPlayAll: { viewModel.playDeviceGroup(active) },
                        onDeleteAll: { viewModel.requestDeleteDeviceGroup(active) },
                        loadFallbackArtwork: {
                            guard let tr = active.artworkTrack else { return nil }
                            return await viewModel.loadEmbeddedArtworkIfNeeded(for: tr)
                        }
                    )
                    Divider()
                    trackListScrollView(tracks: active.tracks, showArtwork: showArtwork)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("请选择左侧分类查看歌曲")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var deleteConfirmationTitle: String {
        let count = viewModel.pendingDeleteTracks.count
        if count == 1, let first = viewModel.pendingDeleteTracks.first {
            return "确认从 iPod 删除「\(first.displayTitle)」？"
        }
        return "确认从 iPod 删除选中的 \(count) 首歌曲？"
    }

    private var deleteConfirmationMessage: String {
        let deviceName = viewModel.activeConnectedIPod?.volumeName.isEmpty == false
            ? (viewModel.activeConnectedIPod?.volumeName ?? "iPod")
            : (viewModel.activeConnectedIPod?.recognizedDevice.name ?? "iPod")
        return "此操作将从「\(deviceName)」曲库和设备存储中永久移除所选歌曲文件（写入前会自动备份 iTunesDB），删除后无法撤销。"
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
    let isActionDisabled: Bool
    let onTogglePlay: () -> Void
    let onReveal: () -> Void
    let onDelete: () -> Void
    let loadFallbackArtwork: () async -> URL?

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false
    @State private var fallbackArtworkURL: URL?

    var body: some View {
        let theme = AppTheme(colorScheme: colorScheme)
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

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.red.opacity(isActionDisabled ? 0.35 : 0.85))
                }
                .buttonStyle(.borderless)
                .disabled(isActionDisabled)
                .help("从 iPod 删除此歌曲")
            }
        }
        .contextMenu {
            Button(role: .destructive, action: onDelete) {
                Label("从 iPod 删除…", systemImage: "trash")
            }
            .disabled(isActionDisabled)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            isCurrentTrack
                ? theme.selectedCardBackground
                : theme.cardBackground,
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isCurrentTrack ? theme.selectedBorderStyle : AnyShapeStyle(theme.cardBorderColor),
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

private struct DeviceGroupListRowView: View {
    let group: DeviceTrackGroup
    let isAlbumMode: Bool
    let showArtwork: Bool
    let isSelected: Bool
    let onSelect: () -> Void
    let loadFallbackArtwork: () async -> URL?

    @Environment(\.colorScheme) private var colorScheme
    @State private var fallbackArtworkURL: URL?

    var body: some View {
        let theme = AppTheme(colorScheme: colorScheme)
        let artURL = group.artworkTrack?.artworkURL ?? fallbackArtworkURL

        Button(action: onSelect) {
            HStack(spacing: 9) {
                if isAlbumMode {
                    ZStack {
                        if showArtwork, let url = artURL, let nsImage = NSImage(contentsOf: url) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 36, height: 36)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        } else {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.secondary.opacity(0.14))
                                .frame(width: 36, height: 36)
                            Image(systemName: "opticaldisc")
                                .font(.system(size: 14))
                                .foregroundStyle(Color.secondary)
                        }
                    }
                } else {
                    ZStack {
                        Circle()
                            .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.14))
                            .frame(width: 30, height: 30)
                        Image(systemName: "music.mic")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(group.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Text(group.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                isSelected ? theme.selectedCardBackground : Color.clear,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isSelected ? theme.selectedBorderStyle : AnyShapeStyle(Color.clear), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: group.id) {
            guard isAlbumMode, showArtwork, group.artworkTrack?.artworkURL == nil, fallbackArtworkURL == nil else { return }
            fallbackArtworkURL = await loadFallbackArtwork()
        }
    }
}

private struct DeviceGroupHeaderCardView: View {
    let group: DeviceTrackGroup
    let isAlbumMode: Bool
    let showArtwork: Bool
    let isActionDisabled: Bool
    let onPlayAll: () -> Void
    let onDeleteAll: () -> Void
    let loadFallbackArtwork: () async -> URL?

    @State private var fallbackArtworkURL: URL?

    var body: some View {
        let artURL = group.artworkTrack?.artworkURL ?? fallbackArtworkURL

        HStack(spacing: 12) {
            if isAlbumMode {
                ZStack {
                    if showArtwork, let url = artURL, let nsImage = NSImage(contentsOf: url) {
                        Image(nsImage: nsImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8))
                    } else {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.secondary.opacity(0.12))
                            .frame(width: 56, height: 56)
                        Image(systemName: "opticaldisc")
                            .font(.system(size: 22))
                            .foregroundStyle(Color.secondary)
                    }
                }
            } else {
                ZStack {
                    Circle()
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 44, height: 44)
                    Image(systemName: "music.mic")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(group.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(group.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                Button(action: onDeleteAll) {
                    Label(isAlbumMode ? "删除专辑" : "删除全部", systemImage: "trash")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.small)
                .disabled(group.tracks.isEmpty || isActionDisabled)

                Button(action: onPlayAll) {
                    Label(isAlbumMode ? "播放专辑" : "播放全部", systemImage: "play.fill")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(group.tracks.isEmpty)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
        .task(id: group.id) {
            guard isAlbumMode, showArtwork, group.artworkTrack?.artworkURL == nil, fallbackArtworkURL == nil else { return }
            fallbackArtworkURL = await loadFallbackArtwork()
        }
    }
}

import SwiftUI
import AppKit
import UniformTypeIdentifiers
import iPodTuneCore

struct TrackQueueView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var isDropTargeted = false

    private var theme: AppTheme { AppTheme(colorScheme: colorScheme) }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部状态与环境提示条
            if !viewModel.toolLocator.isReady {
                BannerView(
                    icon: "exclamationmark.triangle.fill",
                    text: "未检测到 FFmpeg / ffprobe，无法进行音频转码。请在右侧「FFmpeg 转码引擎」点击「一键安装」。",
                    tint: .red
                )
            } else if let notice = viewModel.statusNotice {
                BannerView(
                    icon: "info.circle.fill",
                    text: notice,
                    tint: .blue
                ) {
                    viewModel.statusNotice = nil
                }
            }

            if let summary = viewModel.lastSummary {
                SummaryBannerView(summary: summary) {
                    viewModel.openOutputDirectoryInFinder()
                } onDismiss: {
                    viewModel.lastSummary = nil
                }
            }

            // 主区域：空态拖放引导 vs 队列列表
            if viewModel.tracks.isEmpty {
                EmptyDropZoneView(
                    device: viewModel.selectedDevice,
                    isTargeted: isDropTargeted,
                    onPickFiles: { viewModel.pickFiles() },
                    onPickFolder: { viewModel.pickFolder() }
                )
            } else {
                queueHeaderBar
                Divider()
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(viewModel.tracks) { track in
                            TrackRowView(
                                track: track,
                                device: viewModel.selectedDevice,
                                config: viewModel.config,
                                isConverting: viewModel.isConverting,
                                isCurrentPlaybackTrack: viewModel.audioPlayer.currentTrackID == track.id,
                                isPlaying: viewModel.audioPlayer.currentTrackID == track.id && viewModel.audioPlayer.isPlaying,
                                isPlaybackLoading: viewModel.audioPlayer.currentTrackID == track.id && viewModel.audioPlayer.isLoading,
                                onTogglePlay: { viewModel.togglePlayback(for: track) },
                                onReveal: { viewModel.revealTrackInFinder(track) },
                                onRemove: { viewModel.removeTrack(track) }
                            )
                        }
                    }
                    .padding(12)
                }
            }

            Divider()
            bottomActionBar
        }
        .background(theme.windowBackground)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .overlay {
            if isDropTargeted && !viewModel.tracks.isEmpty {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [8, 5]))
                    .background(Color.accentColor.opacity(0.06))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
    }

    private var queueHeaderBar: some View {
        HStack(spacing: 12) {
            Text("待转换队列 (\(viewModel.tracks.count))")
                .font(.system(size: 13, weight: .semibold))

            if viewModel.compatibleCount > 0 {
                Label("\(viewModel.compatibleCount) 首已原生兼容", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.green)
            }

            Spacer()

            Button("添加文件") {
                viewModel.pickFiles()
            }
            .buttonStyle(.borderless)
            .font(.system(size: 12))
            .disabled(viewModel.isConverting)

            Button("添加文件夹") {
                viewModel.pickFolder()
            }
            .buttonStyle(.borderless)
            .font(.system(size: 12))
            .disabled(viewModel.isConverting)

            Button("清空列表") {
                viewModel.clearQueue()
            }
            .buttonStyle(.borderless)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .disabled(viewModel.isConverting)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(theme.barBackground)
    }

    private var bottomActionBar: some View {
        VStack(spacing: 8) {
            if viewModel.isConverting {
                HStack(spacing: 10) {
                    ProgressView(value: viewModel.overallProgress)
                        .progressViewStyle(.linear)
                    Text("\(Int((viewModel.overallProgress * 100).rounded()))%")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .trailing)
                }
            }

            HStack(spacing: 10) {
                Button {
                    viewModel.pickOutputDirectory()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "folder")
                            .foregroundStyle(.secondary)
                        Text(viewModel.config.outputDirectory.lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .help("输出目录：\(viewModel.config.outputDirectory.path)")
                .disabled(viewModel.isConverting)

                Text("目标：\(viewModel.config.targetSummary)")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                if viewModel.isConverting {
                    Button(role: .destructive) {
                        viewModel.cancelConversion()
                    } label: {
                        Label("取消转换", systemImage: "stop.fill")
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        viewModel.startConversion()
                    } label: {
                        Label("开始转换", systemImage: "waveform.badge.plus")
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!viewModel.canStartConversion)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.barBackground)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let group = DispatchGroup()
        let collector = URLCollector()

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
                viewModel.addURLs(urls)
            }
        }
        return true
    }
}

private final class URLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URL] = []

    func append(_ url: URL) {
        lock.lock()
        storage.append(url)
        lock.unlock()
    }

    var urls: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

private struct EmptyDropZoneView: View {
    let device: IPodDevice
    let isTargeted: Bool
    let onPickFiles: () -> Void
    let onPickFolder: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(isTargeted ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.08))
                    .frame(width: 176, height: 176)
                IPodIllustrationView(device: device, height: 158)
            }

            VStack(spacing: 6) {
                Text("将音乐文件或专辑文件夹拖放到此处")
                    .font(.system(size: 16, weight: .semibold))
                Text("当前目标：\(device.name)（\(device.specBadgeSummary)）")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                Text("支持 FLAC · WAV · ALAC · APE · DSD · OGG · Opus · WMA · MP3 · M4A")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }

            HStack(spacing: 12) {
                Button {
                    onPickFiles()
                } label: {
                    Label("选择音频文件", systemImage: "music.note.list")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    onPickFolder()
                } label: {
                    Label("选择整个文件夹", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.secondary.opacity(0.25),
                    style: StrokeStyle(lineWidth: isTargeted ? 2.5 : 1.5, dash: [7, 5])
                )
                .background(
                    (isTargeted ? Color.accentColor.opacity(0.05) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                )
                .padding(20)
        }
    }
}

private struct TrackRowView: View {
    let track: AudioTrack
    let device: IPodDevice
    let config: ConversionConfig
    let isConverting: Bool
    let isCurrentPlaybackTrack: Bool
    let isPlaying: Bool
    let isPlaybackLoading: Bool
    let onTogglePlay: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    @State private var isHoveringArtwork = false

    var body: some View {
        let compat = track.compatibility(for: device)
        let willCopy = AudioConverterService.shouldCopyDirectly(track: track, device: device, config: config)

        HStack(spacing: 12) {
            // 封面/格式图标：点击可直接播放或暂停该首歌曲
            Button(action: onTogglePlay) {
                ZStack {
                    TrackArtworkThumbView(
                        artworkData: track.artworkData,
                        showArtwork: device.supportsArtwork,
                        hasArtworkInSource: track.metadata?.hasArtwork == true
                    )

                    if isPlaybackLoading {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color.black.opacity(0.45))
                            .frame(width: 44, height: 44)
                        ProgressView()
                            .controlSize(.small)
                    } else if isPlaying || isHoveringArtwork || isCurrentPlaybackTrack {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color.black.opacity(isPlaying ? 0.36 : 0.44))
                            .frame(width: 44, height: 44)
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHoveringArtwork = hovering
            }
            .help(isPlaying ? "暂停播放" : "试听此歌曲")

            // 标题与技术参数
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(track.displayTitle)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if let dur = track.metadata?.formattedDuration {
                        Text(dur)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }

                Text(track.displayArtistAlbum)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if let meta = track.metadata {
                        Text(meta.formattedSummary)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("正在探测参数…")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }

                    Image(systemName: "arrow.right")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)

                    Text(willCopy ? "直通复制（无损原样）" : config.targetSummary)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(willCopy ? .green : .accentColor)
                }
            }

            Spacer(minLength: 8)

            // 状态区域
            statusView(compat: compat)

            // 操作按钮
            HStack(spacing: 6) {
                Button(action: onTogglePlay) {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle")
                        .font(.system(size: 15))
                        .foregroundStyle(isCurrentPlaybackTrack ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.borderless)
                .help(isPlaying ? "暂停播放" : "播放试听")

                Button {
                    onReveal()
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help("在 Finder 中显示")

                if !isConverting {
                    Button {
                        onRemove()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("从队列移除")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            isCurrentPlaybackTrack
                ? Color.accentColor.opacity(0.08)
                : Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isCurrentPlaybackTrack ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.06),
                    lineWidth: isCurrentPlaybackTrack ? 1.2 : 1
                )
        )
    }

    @ViewBuilder
    private func statusView(compat: TrackCompatibility) -> some View {
        switch track.state {
        case .probing:
            ProgressView()
                .controlSize(.small)
        case .idle:
            CompatibilityPill(compat: compat)
        case .queued:
            Text("排队中")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .converting(let progress):
            HStack(spacing: 6) {
                ProgressView(value: progress)
                    .frame(width: 68)
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, alignment: .trailing)
            }
        case .completed(_, let copied):
            Label(copied ? "已直通" : "已完成", systemImage: "checkmark.circle.fill")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.green)
        case .failed(let msg):
            Label("失败", systemImage: "xmark.octagon.fill")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.red)
                .help(msg)
        }
    }
}

struct TrackArtworkThumbView: View {
    let artworkData: Data?
    var artworkFileURL: URL? = nil
    let showArtwork: Bool
    let hasArtworkInSource: Bool

    var body: some View {
        ZStack {
            if showArtwork, let data = artworkData, let nsImage = NSImage(data: data) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8)
                    )
            } else if showArtwork, let url = artworkFileURL, let nsImage = NSImage(contentsOf: url) {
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
                Image(systemName: (showArtwork && hasArtworkInSource) ? "music.quarternote.3" : "waveform")
                    .font(.system(size: 17))
                    .foregroundStyle(Color.secondary)
            }
        }
        .help(showArtwork ? (hasArtworkInSource ? "已读取专辑封面" : "源文件无内嵌专辑封面") : "当前所选 iPod 机型不支持显示专辑封面")
    }
}

private struct CompatibilityPill: View {
    let compat: TrackCompatibility

    var color: Color {
        switch compat {
        case .unknown: return .secondary
        case .compatible: return .green
        case .needsConversion: return .orange
        case .unsupported: return .red
        }
    }

    var body: some View {
        Text(compat.badgeText)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
            .help(compat.detailReason)
    }
}

private struct BannerView: View {
    let icon: String
    let text: String
    let tint: Color
    var onDismiss: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 12))
                .lineLimit(2)
            Spacer()
            if let onDismiss {
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(tint.opacity(0.10))
    }
}

private struct SummaryBannerView: View {
    let summary: ConversionSummary
    let onOpenFinder: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: summary.failedCount == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(summary.failedCount == 0 ? .green : .orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("转换完成：转码 \(summary.convertedCount) 首 · 直通 \(summary.copiedCount) 首" + (summary.failedCount > 0 ? " · 失败 \(summary.failedCount) 首" : ""))
                    .font(.system(size: 12, weight: .medium))
            }

            Spacer()

            Button("在 Finder 中查看") {
                onOpenFinder()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color.green.opacity(0.10))
    }
}

/// 底部内置迷你试听播放条（共享于设备内曲库与本地转换队列）
struct MiniPlayerBar: View {
    let item: PlayableAudioItem
    let showArtwork: Bool
    @Bindable var player: AudioPlayerService
    let canSkip: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void
    var showSyncToIPod: Bool = false
    var isSyncingToIPod: Bool = false
    var onSyncToIPod: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0

    private var displayedTime: Double {
        isScrubbing ? scrubValue : player.currentTime
    }

    var body: some View {
        let theme = AppTheme(colorScheme: colorScheme)
        HStack(spacing: 12) {
            // 迷你封面 + 曲目信息
            HStack(spacing: 9) {
                TrackArtworkThumbView(
                    artworkData: item.artworkData,
                    artworkFileURL: item.artworkFileURL,
                    showArtwork: showArtwork,
                    hasArtworkInSource: item.hasArtwork
                )
                .scaleEffect(0.82)
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    if let err = player.playbackError {
                        Text(err)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.red)
                            .lineLimit(1)
                    } else {
                        Text(item.artistAlbum)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(width: 140, alignment: .leading)
            }

            // 播放控制按钮
            HStack(spacing: 10) {
                Button(action: onPrevious) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .disabled(!canSkip)
                .foregroundStyle(canSkip ? Color.primary : Color.secondary.opacity(0.4))

                Button {
                    player.togglePlay(item: item)
                } label: {
                    if player.isLoading {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 22, height: 22)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .buttonStyle(.plain)

                Button(action: onNext) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .disabled(!canSkip)
                .foregroundStyle(canSkip ? Color.primary : Color.secondary.opacity(0.4))
            }

            // 进度滑块与时间
            HStack(spacing: 6) {
                Text(formatTime(displayedTime))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .trailing)

                Slider(
                    value: Binding(
                        get: { displayedTime },
                        set: { newVal in
                            scrubValue = newVal
                        }
                    ),
                    in: 0...max(player.duration, 0.1)
                ) { editing in
                    isScrubbing = editing
                    if !editing {
                        player.seek(to: scrubValue)
                    }
                }
                .controlSize(.mini)
                .disabled(player.duration <= 0 || player.isLoading)

                Text(formatTime(player.duration))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .leading)
            }

            if showSyncToIPod, let onSyncToIPod {
                Button(action: onSyncToIPod) {
                    HStack(spacing: 4) {
                        if isSyncingToIPod {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                .font(.system(size: 11))
                        }
                        Text("同步到 iPod")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isSyncingToIPod || player.isLoading)
                .help("将当前播放进度写入 iPod 书签，并覆盖更新「继续播放」播放列表")
            }

            // 音量滑块
            HStack(spacing: 4) {
                Image(systemName: player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(
                        get: { Double(player.volume) },
                        set: { player.volume = Float($0) }
                    ),
                    in: 0...1
                )
                .controlSize(.mini)
                .frame(width: 64)
            }

            // 关闭迷你播放器
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("停止播放并关闭播放条")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(theme.barBackground)
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

import SwiftUI
import iPodTuneCore

struct InspectorSettingsView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = AppTheme(colorScheme: colorScheme)
        let device = viewModel.selectedDevice

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 1. 当前目标设备卡片
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        IPodIllustrationView(device: device, height: 48)
                            .frame(width: 46, height: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.name)
                                .font(.system(size: 14, weight: .semibold))
                            Text("\(device.releaseYears) · \(device.subtitle)")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 6) {
                        DeviceFactChip(title: "位深", value: "≤ \(device.maxBitDepth)-bit")
                        DeviceFactChip(title: "采样率", value: device.maxSampleRate >= 48000 ? "44.1/48k" : "44.1kHz")
                        DeviceFactChip(title: "ALAC", value: device.supportsALAC ? "支持" : "不支持")
                    }

                    Text(device.hardwareNotes)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                .padding(12)
                .background(theme.cardBackground, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(theme.cardBorderColor, lineWidth: 1)
                )

                // 1.5 FFmpeg 转码引擎检测与一键安装
                VStack(alignment: .leading, spacing: 8) {
                    Text("FFmpeg 转码引擎")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    FFmpegStatusCardView(
                        state: viewModel.ffmpegState,
                        isDisabled: viewModel.isConverting || viewModel.isImportingToDevice,
                        onInstall: { viewModel.installFFmpegOneClick() },
                        onRefresh: { viewModel.refreshFFmpegStatus() }
                    )
                }

                // 2. 一键推荐预设
                VStack(alignment: .leading, spacing: 8) {
                    Text("快捷预设")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    VStack(spacing: 6) {
                        ForEach(ConversionPreset.allCases, id: \.self) { preset in
                            PresetRowButton(
                                preset: preset,
                                supported: device.supports(format: preset.targetFormat),
                                isActive: isPresetActive(preset),
                                isConverting: viewModel.isConverting
                            ) {
                                viewModel.applyPreset(preset)
                            }
                        }
                    }
                }

                Divider()

                // 3. 精细编码参数（带设备安全护栏）
                VStack(alignment: .leading, spacing: 10) {
                    Text("输出参数（已锁定为当前设备安全规格）")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    LabeledContent("音频格式") {
                        Picker("", selection: $viewModel.config.format) {
                            ForEach(device.supportedFormats) { fmt in
                                Text(fmt.displayName).tag(fmt)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 155)
                        .onChange(of: viewModel.config.format) { _, _ in
                            viewModel.config.sanitize(for: device, adaptArtworkMode: false)
                        }
                    }

                    if viewModel.config.format.supportsBitrateSelection {
                        let bitrates = device.allowedBitrates(for: viewModel.config.format)
                        LabeledContent("比特率") {
                            Picker("", selection: $viewModel.config.bitrateKbps) {
                                ForEach(bitrates, id: \.self) { br in
                                    Text("\(br) kbps").tag(br)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 155)
                        }
                    }

                    LabeledContent("采样率") {
                        Picker("", selection: $viewModel.config.sampleRate) {
                            ForEach(device.supportedSampleRates, id: \.self) { rate in
                                Text(rate == 44100 ? "44.1 kHz (CD 标准)" : "\(rate / 1000) kHz").tag(rate)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 155)
                    }

                    if viewModel.config.format.isLossless {
                        LabeledContent("采样位深") {
                            Picker("", selection: $viewModel.config.bitDepth) {
                                ForEach(device.allowedBitDepths, id: \.self) { depth in
                                    Text("\(depth)-bit").tag(depth)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 155)
                        }
                    }

                    LabeledContent("专辑封面") {
                        Picker("", selection: $viewModel.config.artworkMode) {
                            ForEach(ArtworkHandlingMode.allCases) { mode in
                                Text(shortArtworkLabel(mode, device: device)).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 155)
                    }
                }
                .font(.system(size: 12.5))
                .disabled(viewModel.isConverting)

                Divider()

                // 4. 工作流选项
                VStack(alignment: .leading, spacing: 9) {
                    Text("同步与导出选项")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.secondary)

                    Toggle("插入 iPod 时阻止自动弹出访达管理页", isOn: $viewModel.config.suppressFinderAutoPopup)
                    Toggle("安全断开时自动同步试听进度到「继续播放」", isOn: $viewModel.config.autoSyncPlaybackProgressOnEject)
                    Toggle("原生兼容歌曲直通复制（免二次压缩）", isOn: $viewModel.config.copyCompatibleDirectly)
                    Toggle("导入 iPod 时同时保存一份到 Mac", isOn: $viewModel.config.alsoSaveCopyToMac)
                    Toggle("保留原专辑文件夹层级", isOn: $viewModel.config.preserveFolderStructure)
                }
                .font(.system(size: 12))
                .disabled(viewModel.isConverting || viewModel.isImportingToDevice)

                Divider()

                // 5. 歌曲转换缓存与 Mac 保存位置设置
                VStack(alignment: .leading, spacing: 10) {
                    Text("转换缓存与保存位置")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.secondary)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("转换缓存位置", systemImage: "internaldrive")
                                .font(.system(size: 11.5, weight: .medium))
                            Spacer()
                            Text("已占 \(formatBytes(viewModel.cacheSizeBytes))")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(Color.secondary)
                        }

                        Text(viewModel.config.cacheDirectory.path)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .help(viewModel.config.cacheDirectory.path)

                        if let avail = viewModel.cacheVolumeAvailableBytes {
                            Text("所在磁盘剩余空间：\(formatBytes(avail))")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.secondary)
                        }

                        HStack(spacing: 6) {
                            Button("更改位置…") {
                                viewModel.pickCacheDirectory()
                            }
                            .controlSize(.small)

                            Button("打开") {
                                viewModel.openCacheDirectoryInFinder()
                            }
                            .controlSize(.small)

                            Spacer()

                            Button("清空缓存") {
                                viewModel.clearCacheDirectory()
                            }
                            .controlSize(.small)
                        }
                        .disabled(viewModel.isConverting || viewModel.isImportingToDevice)
                    }
                    .padding(10)
                    .background(theme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.cardBorderColor, lineWidth: 1))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("Mac 保存/导出目录", systemImage: "folder")
                                .font(.system(size: 11.5, weight: .medium))
                            Spacer()
                        }
                        Text(viewModel.config.outputDirectory.path)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .help(viewModel.config.outputDirectory.path)

                        HStack(spacing: 6) {
                            Button("更改目录…") {
                                viewModel.pickOutputDirectory()
                            }
                            .controlSize(.small)

                            Button("打开") {
                                viewModel.openOutputDirectoryInFinder()
                            }
                            .controlSize(.small)
                            Spacer()
                        }
                        .disabled(viewModel.isConverting || viewModel.isImportingToDevice)
                    }
                    .padding(10)
                    .background(theme.cardBackground, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.cardBorderColor, lineWidth: 1))
                }
            }
            .padding(14)
        }
        .background(theme.inspectorBackground)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB, .useKB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    private func isPresetActive(_ preset: ConversionPreset) -> Bool {
        switch preset {
        case .losslessALAC:
            return viewModel.config.format == .alac
        case .balancedAAC:
            return viewModel.config.format == .aac && viewModel.config.bitrateKbps == 256
        case .highCapacityAAC:
            return viewModel.config.format == .aac && viewModel.config.bitrateKbps == 128
        case .universalMP3:
            return viewModel.config.format == .mp3 && viewModel.config.bitrateKbps == 320
        case .uncompressedAIFF:
            return viewModel.config.format == .aiff
        }
    }

    private func shortArtworkLabel(_ mode: ArtworkHandlingMode, device: IPodDevice) -> String {
        switch mode {
        case .optimizeForDevice:
            let dim = device.maxArtworkDimension ?? 600
            return "优化 ≤\(dim)px JPEG"
        case .stripArtwork:
            return "剥离封面省空间"
        case .keepOriginal:
            return "保留原始封面"
        }
    }
}

private struct PresetRowButton: View {
    let preset: ConversionPreset
    let supported: Bool
    let isActive: Bool
    let isConverting: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = AppTheme(colorScheme: colorScheme)

        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.rawValue)
                        .font(.system(size: 12, weight: .medium))
                    Text(supported ? preset.subtitle : "当前机型官方不支持 \(preset.targetFormat.rawValue)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(supported ? Color.secondary : Color.orange)
                }
                Spacer()
                if isActive && supported {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(theme.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                (isActive && supported)
                    ? theme.selectedCardBackground
                    : theme.cardBackground,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(
                        (isActive && supported) ? theme.selectedBorderStyle : AnyShapeStyle(theme.cardBorderColor),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(!supported || isConverting)
        .opacity(supported ? 1.0 : 0.55)
    }
}

private struct DeviceFactChip: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct FFmpegStatusCardView: View {
    let state: FFmpegInstallState
    let isDisabled: Bool
    let onInstall: () -> Void
    let onRefresh: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = AppTheme(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 8) {
            switch state {
            case .checking:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在检测 FFmpeg…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

            case let .installed(path, version):
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.green)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("FFmpeg 已安装")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("\(path)\(version.map { " · \($0)" } ?? "") · 就绪")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(path)
                    }

                    Spacer(minLength: 4)

                    Button(action: onRefresh) {
                        Label("重新检测", systemImage: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isDisabled)
                }

            case .notInstalled, .failed:
                let errorMessage: String? = {
                    if case let .failed(msg) = state { return msg }
                    return nil
                }()

                HStack(spacing: 8) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.red)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(errorMessage == nil ? "FFmpeg 未安装" : "FFmpeg 安装未完成")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("未检测到可用的 ffmpeg / ffprobe")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 5) {
                        Button(action: onInstall) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 11))
                                Text("一键安装")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                LinearGradient(
                                    colors: [AppTheme.brandBlue, AppTheme.brandPurple],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isDisabled)

                        Button(action: onRefresh) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("重新检测 FFmpeg")
                        .disabled(isDisabled)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.red)
                        Text("未安装 FFmpeg，无法进行音频格式转码")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.isDark ? Color(red: 1.0, green: 0.62, blue: 0.62) : Color(red: 0.78, green: 0.14, blue: 0.14))
                    }
                    if let errorMessage, !errorMessage.isEmpty {
                        Text(errorMessage)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color.red.opacity(theme.isDark ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            case let .installing(statusText, progress):
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(AppTheme.brandBlue)
                        Text("正在安装 FFmpeg…")
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        if let progress {
                            Text("\(Int(progress * 100))%")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let progress {
                        ProgressView(value: progress, total: 1.0)
                            .progressViewStyle(.linear)
                            .tint(AppTheme.brandBlue)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(AppTheme.brandBlue)
                    }

                    Text(statusText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(borderColor(theme: theme), lineWidth: 1.2)
        )
    }

    private func borderColor(theme: AppTheme) -> Color {
        switch state {
        case .checking:
            return theme.cardBorderColor
        case .installed:
            return Color.green.opacity(theme.isDark ? 0.55 : 0.45)
        case .notInstalled, .failed:
            return Color.red.opacity(theme.isDark ? 0.55 : 0.45)
        case .installing:
            return AppTheme.brandBlue.opacity(0.55)
        }
    }
}

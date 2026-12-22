import SwiftUI
import AppKit
import iPodTuneCore

/// 导入歌曲到已连接 iPod 的确认与自动转码配置弹窗
struct DeviceImportSheet: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    private var targetDevice: IPodDevice {
        viewModel.activeConnectedIPod?.recognizedDevice ?? viewModel.selectedDevice
    }

    private var compatibleTracksCount: Int {
        viewModel.pendingDeviceImportTracks.filter {
            $0.compatibility(for: targetDevice).isDirectlyCompatible
        }.count
    }

    private var needTranscodeCount: Int {
        viewModel.pendingDeviceImportTracks.count - compatibleTracksCount
    }

    private var isProbingAny: Bool {
        viewModel.pendingDeviceImportTracks.contains {
            if case .probing = $0.state { return true }
            return false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部标题
            HStack(spacing: 12) {
                IPodIllustrationView(device: targetDevice, height: 46)
                    .frame(width: 42, height: 50)

                VStack(alignment: .leading, spacing: 3) {
                    Text("导入歌曲到 \(targetDevice.name)")
                        .font(.system(size: 16, weight: .semibold))
                    HStack(spacing: 10) {
                        Text("共 \(viewModel.pendingDeviceImportTracks.count) 首")
                        Label("\(compatibleTracksCount) 首原生支持（直传）", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.green)
                        if needTranscodeCount > 0 {
                            Label("\(needTranscodeCount) 首不支持（自动转码后导入）", systemImage: "arrow.triangle.2.circlepath")
                                .foregroundStyle(Color.orange)
                        }
                    }
                    .font(.system(size: 12))
                }
                Spacer()
            }
            .padding(16)

            Divider()

            // 配置区：不支持格式转换参数 + 同时保存到 Mac + 转换缓存位置
            VStack(alignment: .leading, spacing: 12) {
                if needTranscodeCount > 0 || !viewModel.config.copyCompatibleDirectly {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("不兼容歌曲自动转换格式（已锁定为 \(targetDevice.name) 官方支持规格）")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.secondary)

                        HStack(spacing: 12) {
                            Picker("目标格式", selection: $viewModel.config.format) {
                                ForEach(targetDevice.supportedFormats) { fmt in
                                    Text(fmt.displayName).tag(fmt)
                                }
                            }
                            .frame(width: 220)
                            .onChange(of: viewModel.config.format) { _, _ in
                                viewModel.config.sanitize(for: targetDevice, adaptArtworkMode: false)
                            }

                            if viewModel.config.format.supportsBitrateSelection {
                                Picker("码率", selection: $viewModel.config.bitrateKbps) {
                                    ForEach(targetDevice.allowedBitrates(for: viewModel.config.format), id: \.self) { br in
                                        Text("\(br) kbps").tag(br)
                                    }
                                }
                                .frame(width: 145)
                            }

                            Picker("采样率", selection: $viewModel.config.sampleRate) {
                                ForEach(targetDevice.supportedSampleRates, id: \.self) { rate in
                                    Text(rate == 44100 ? "44.1 kHz" : "\(rate / 1000) kHz").tag(rate)
                                }
                            }
                            .frame(width: 145)
                        }
                    }
                    .disabled(viewModel.isImportingToDevice)
                }

                HStack(spacing: 16) {
                    Toggle("已兼容歌曲直接导入不重编码", isOn: $viewModel.config.copyCompatibleDirectly)
                    Toggle("同时保存一份到 Mac 本地目录", isOn: $viewModel.config.alsoSaveCopyToMac)
                }
                .font(.system(size: 12))
                .disabled(viewModel.isImportingToDevice)

                // Mac 本地保存目录 & 转换缓存目录
                VStack(spacing: 6) {
                    if viewModel.config.alsoSaveCopyToMac {
                        HStack(spacing: 8) {
                            Image(systemName: "desktopcomputer")
                                .foregroundStyle(Color.accentColor)
                            Text("Mac 保存目录：")
                                .font(.system(size: 11.5, weight: .medium))
                            Text(viewModel.config.outputDirectory.path)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("更改…") {
                                viewModel.pickOutputDirectory()
                            }
                            .controlSize(.small)
                            .disabled(viewModel.isImportingToDevice)
                        }
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "internaldrive")
                            .foregroundStyle(Color.secondary)
                        Text("转换缓存位置：")
                            .font(.system(size: 11.5, weight: .medium))
                        Text(viewModel.config.cacheDirectory.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let avail = viewModel.cacheVolumeAvailableBytes {
                            Text("(可用 \(formatBytes(avail)))")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.secondary)
                        }
                        Spacer()
                        Button("更改缓存位置…") {
                            viewModel.pickCacheDirectory()
                        }
                        .controlSize(.small)
                        .disabled(viewModel.isImportingToDevice)
                    }
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            }
            .padding(14)

            Divider()

            // 待导入歌曲清单
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(viewModel.pendingDeviceImportTracks) { track in
                        let compat = track.compatibility(for: targetDevice)
                        let willDirect = compat.isDirectlyCompatible && viewModel.config.copyCompatibleDirectly

                        HStack(spacing: 10) {
                            TrackArtworkThumbView(
                                artworkData: track.artworkData,
                                showArtwork: targetDevice.supportsArtwork,
                                hasArtworkInSource: track.metadata?.hasArtwork == true
                            )
                            .scaleEffect(0.84)
                            .frame(width: 36, height: 36)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.displayTitle)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                Text(track.metadata?.formattedSummary ?? "正在检测格式…")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Color.secondary)
                            }

                            Spacer()

                            if case .probing = track.state {
                                ProgressView().controlSize(.small)
                            } else {
                                Text(willDirect ? "原生支持 · 直接导入" : "自动转为 \(viewModel.config.targetSummary)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(willDirect ? Color.green : Color.orange)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background((willDirect ? Color.green : Color.orange).opacity(0.12), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(12)
            }

            Divider()

            // 底部执行与进度栏
            VStack(spacing: 8) {
                if viewModel.isImportingToDevice {
                    VStack(spacing: 4) {
                        ProgressView(value: viewModel.deviceImportProgress)
                            .progressViewStyle(.linear)
                        HStack {
                            Text(viewModel.deviceImportStatusText)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color.secondary)
                            Spacer()
                            Text("\(Int((viewModel.deviceImportProgress * 100).rounded()))%")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }

                HStack {
                    if let err = viewModel.deviceErrorMessage {
                        Text(err)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.red)
                            .lineLimit(2)
                    }
                    Spacer()

                    if viewModel.isImportingToDevice {
                        Button("取消导入", role: .destructive) {
                            viewModel.cancelDeviceImport()
                        }
                        .buttonStyle(.bordered)
                    } else {
                        Button("取消") {
                            viewModel.pendingDeviceImportTracks = []
                            dismiss()
                        }
                        .buttonStyle(.bordered)

                        Button {
                            viewModel.startImportToConnectedDevice()
                        } label: {
                            Label("开始导入到 iPod", systemImage: "square.and.arrow.down.on.square.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(isProbingAny || viewModel.pendingDeviceImportTracks.isEmpty)
                    }
                }
            }
            .padding(14)
            .background(.bar)
        }
        .frame(width: 720, height: 580)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

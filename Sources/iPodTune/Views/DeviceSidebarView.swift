import SwiftUI
import iPodTuneCore

struct DeviceSidebarView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = AppTheme(colorScheme: colorScheme)

        VStack(spacing: 0) {
            // 搜索框
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.secondary)
                    .font(.system(size: 12))
                TextField("搜索 \(IPodCatalog.allDevices.count) 款 iPod 机型…", text: $viewModel.deviceSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                if !viewModel.deviceSearchText.isEmpty {
                    Button {
                        viewModel.deviceSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.secondary)
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            // 顶部：已接入的真实 iPod 设备区
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("已连接设备", systemImage: "cable.connector.horizontal")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.secondary)
                    Spacer()
                    Button {
                        Task { await viewModel.refreshConnectedDevices(autoSelectIfFound: false) }
                    } label: {
                        if viewModel.isScanningDevices {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("重新扫描 USB 与已挂载的 iPod")
                }

                if viewModel.connectedIPods.isEmpty {
                    Text("未检测到接入的 iPod")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary.opacity(0.8))
                        .padding(.vertical, 4)
                } else {
                    ForEach(viewModel.connectedIPods) { ipod in
                        let isActive = viewModel.workspaceMode == .connectedDevice && viewModel.activeConnectedIPod?.id == ipod.id
                        let appearance = IPodAppearanceResolver.resolve(for: ipod)
                        Button {
                            viewModel.selectConnectedIPod(ipod)
                        } label: {
                            HStack(spacing: 9) {
                                ZStack(alignment: .bottomTrailing) {
                                    ConnectedIPodIconView(connected: ipod, size: 30)
                                    Circle()
                                        .fill(ipod.isMounted ? Color.green : (ipod.isManuallyDisconnected ? Color.secondary : Color.orange))
                                        .frame(width: 8, height: 8)
                                        .overlay(Circle().strokeBorder(Color(nsColor: .controlBackgroundColor), lineWidth: 1.3))
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ipod.recognizedDevice.name)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    Text(
                                        ipod.isMounted
                                            ? "\(appearance.shellColor.map { "\($0.displayName) · " } ?? "")\(ipod.tracks.count) 首歌曲"
                                            : (ipod.isManuallyDisconnected ? "已安全断开 · 可随时拔线" : "正在连接 / 待唤醒")
                                    )
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Color.secondary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(
                                isActive ? theme.selectedCardBackground : theme.cardBackground,
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(isActive ? theme.selectedBorderStyle : AnyShapeStyle(theme.cardBorderColor), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            Divider()

            // 机型大类可折叠列表
            HStack {
                Text("iPod 机型目录")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.secondary)
                Spacer()
                if viewModel.deviceSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(viewModel.areAllFamiliesExpanded ? "全部收起" : "全部展开") {
                        withAnimation(.snappy(duration: 0.2)) {
                            viewModel.toggleExpandOrCollapseAllFamilies()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.accentColor)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 4)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(viewModel.filteredFamilies, id: \.family) { group in
                        let isExpanded = viewModel.isFamilyExpanded(group.family)
                        let containsSelected = viewModel.workspaceMode == .localConverter && group.devices.contains(where: { $0.id == viewModel.selectedDevice.id })

                        VStack(alignment: .leading, spacing: 4) {
                            Button {
                                withAnimation(.snappy(duration: 0.2)) {
                                    viewModel.toggleFamilyExpansion(group.family)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Color.secondary)
                                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                                        .frame(width: 12)

                                    Image(systemName: group.family.symbolName)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(containsSelected ? theme.accentColor : Color.secondary)

                                    Text(group.family.rawValue)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Color.primary)
                                        .lineLimit(1)

                                    if containsSelected && !isExpanded {
                                        Circle()
                                            .fill(theme.accentColor)
                                            .frame(width: 6, height: 6)
                                    }

                                    Spacer(minLength: 4)

                                    Text("\(group.devices.count) 款")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(Color.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Color.secondary.opacity(0.10), in: Capsule())
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                                .background(
                                    theme.cardBackground.opacity(theme.isDark ? 0.8 : 0.55),
                                    in: RoundedRectangle(cornerRadius: 7)
                                )
                            }
                            .buttonStyle(.plain)

                            if isExpanded {
                                VStack(spacing: 3) {
                                    ForEach(group.devices) { device in
                                        let isSelected = viewModel.workspaceMode == .localConverter && device.id == viewModel.selectedDevice.id
                                        DeviceRowView(device: device, isSelected: isSelected)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 6)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(
                                                isSelected ? theme.selectedCardBackground : Color.clear,
                                                in: RoundedRectangle(cornerRadius: 7)
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 7)
                                                    .strokeBorder(isSelected ? theme.selectedBorderStyle : AnyShapeStyle(Color.clear), lineWidth: 1)
                                            )
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                viewModel.selectDevice(device, switchToLocalConverter: true)
                                            }
                                    }
                                }
                                .padding(.leading, 8)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            }
            .disabled(viewModel.isConverting || viewModel.isImportingToDevice)

            Divider()

            // 底部格式速查入口
            Button {
                viewModel.isShowingFormatMatrix = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "tablecells.badge.ellipsis")
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("全 \(IPodCatalog.allDevices.count) 款 iPod 格式支持矩阵")
                            .font(.system(size: 12, weight: .medium))
                        Text("2001 初代 – 2019 终代官方规格")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(theme.sidebarBackground)
    }
}

private struct DeviceRowView: View {
    let device: IPodDevice
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(device.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(device.releaseYears)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.secondary)
            }

            HStack(spacing: 5) {
                SpecMicroTag(text: "\(device.maxBitDepth)b/\(device.maxSampleRate >= 48000 ? "48k" : "44.1k")")
                if device.supportsALAC {
                    SpecMicroTag(text: "ALAC", tint: .green)
                } else {
                    SpecMicroTag(text: "无ALAC", tint: .orange)
                }
                if !device.supportsArtwork {
                    SpecMicroTag(text: device.screen.rawValue, tint: .secondary)
                }
            }
        }
        .padding(.vertical, 3)
    }
}

private struct SpecMicroTag: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

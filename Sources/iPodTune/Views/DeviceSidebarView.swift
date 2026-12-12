import SwiftUI
import iPodTuneCore

struct DeviceSidebarView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            // 搜索框
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                TextField("搜索 \(IPodCatalog.allDevices.count) 款 iPod 机型…", text: $viewModel.deviceSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                if !viewModel.deviceSearchText.isEmpty {
                    Button {
                        viewModel.deviceSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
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

            // 机型分组列表
            List(selection: Binding(
                get: { viewModel.selectedDevice.id },
                set: { newID in
                    if let device = IPodCatalog.allDevices.first(where: { $0.id == newID }) {
                        viewModel.selectDevice(device)
                    }
                }
            )) {
                ForEach(viewModel.filteredFamilies, id: \.family) { group in
                    Section {
                        ForEach(group.devices) { device in
                            DeviceRowView(
                                device: device,
                                isSelected: device.id == viewModel.selectedDevice.id
                            )
                            .tag(device.id)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                viewModel.selectDevice(device)
                            }
                        }
                    } header: {
                        Label(group.family.rawValue, systemImage: group.family.symbolName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.sidebar)
            .disabled(viewModel.isConverting)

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
                            .foregroundStyle(.secondary)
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
                    .foregroundStyle(.secondary)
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

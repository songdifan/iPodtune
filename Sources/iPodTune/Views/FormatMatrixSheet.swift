import SwiftUI
import iPodTuneCore

/// 全 20 款 iPod 官方支持音乐格式速查矩阵弹窗
struct FormatMatrixSheet: View {
    let selectedDeviceID: String
    let onSelectDevice: (IPodDevice) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedFamilyFilter: IPodFamily? = nil

    private var displayedDevices: [IPodDevice] {
        guard let filter = selectedFamilyFilter else {
            return IPodCatalog.allDevices
        }
        return IPodCatalog.devices(in: filter)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部标题栏
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("全系列 iPod 官方音频格式支持矩阵（2001 – 2019）")
                        .font(.system(size: 16, weight: .semibold))
                    Text("共收录 \(IPodCatalog.allDevices.count) 组细分型号，涵盖从初代 1G Scroll Wheel 到终代 touch 7G；点击「选用」直接切换目标设备。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("关闭") {
                    dismiss()
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(16)

            // 产品线筛选胶囊
            HStack(spacing: 8) {
                FilterChip(title: "全部 (\(IPodCatalog.allDevices.count))", isActive: selectedFamilyFilter == nil) {
                    selectedFamilyFilter = nil
                }
                ForEach(IPodFamily.allCases) { family in
                    FilterChip(
                        title: "\(family.rawValue) (\(IPodCatalog.devices(in: family).count))",
                        isActive: selectedFamilyFilter == family
                    ) {
                        selectedFamilyFilter = family
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            Divider()

            // 表头
            HStack(spacing: 8) {
                Text("型号与年份").frame(width: 210, alignment: .leading)
                Text("屏幕/封面").frame(width: 72, alignment: .center)
                Text("AAC").frame(width: 115, alignment: .center)
                Text("ALAC 无损").frame(width: 110, alignment: .center)
                Text("MP3").frame(width: 76, alignment: .center)
                Text("AIFF/WAV").frame(width: 78, alignment: .center)
                Text("位深/采样率").frame(width: 100, alignment: .center)
                Text("操作").frame(width: 64, alignment: .center)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            // 表格内容
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(displayedDevices) { device in
                        FormatMatrixRow(
                            device: device,
                            isSelected: device.id == selectedDeviceID,
                            onSelect: { onSelectDevice(device) }
                        )
                        Divider()
                    }
                }
            }
        }
        .frame(width: 920, height: 620)
    }
}

private struct FormatMatrixRow: View {
    let device: IPodDevice
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                    .font(.system(size: 12.5, weight: .medium))
                Text("\(device.releaseYears) · \(device.subtitle)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
            .frame(width: 210, alignment: .leading)

            Text(device.screen.rawValue)
                .font(.system(size: 11))
                .foregroundStyle(device.supportsArtwork ? Color.primary : Color.secondary)
                .frame(width: 72, alignment: .center)

            Text(device.aacNote)
                .font(.system(size: 11))
                .frame(width: 115, alignment: .center)

            Text(device.alacNote)
                .font(.system(size: 11, weight: device.supportsALAC ? .medium : .semibold))
                .foregroundStyle(device.supportsALAC ? Color.green : Color.orange)
                .frame(width: 110, alignment: .center)

            Text("\(device.minMP3Bitrate)–\(device.maxMP3Bitrate)k")
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 76, alignment: .center)

            Text(device.supportsAIFF ? "均支持" : "仅 WAV")
                .font(.system(size: 11))
                .foregroundStyle(device.supportsAIFF ? Color.primary : Color.orange)
                .frame(width: 78, alignment: .center)

            Text("\(device.maxBitDepth)b / \(device.maxSampleRate >= 48000 ? "48kHz" : "44.1kHz")")
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 100, alignment: .center)

            Button(isSelected ? "当前" : "选用", action: onSelect)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isSelected)
                .frame(width: 64, alignment: .center)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(isSelected ? Color.accentColor.opacity(0.08) : Color.clear)
        .help(device.hardwareNotes)
    }
}

private struct FilterChip: View {
    let title: String
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    isActive ? Color.accentColor : Color.secondary.opacity(0.12),
                    in: Capsule()
                )
                .foregroundStyle(isActive ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

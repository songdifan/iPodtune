import SwiftUI
import iPodTuneCore

struct ContentView: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = AppTheme(colorScheme: colorScheme)

        NavigationSplitView {
            DeviceSidebarView(viewModel: viewModel)
                .navigationSplitViewColumnWidth(min: 255, ideal: 280, max: 325)
        } detail: {
            HSplitView {
                // 中间主列：顶部模式切换（当检测到 iPod 时）+ 内容区 + 统一底部迷你播放条
                VStack(spacing: 0) {
                    if !viewModel.connectedIPods.isEmpty {
                        HStack(spacing: 10) {
                            Picker("", selection: $viewModel.workspaceMode) {
                                ForEach(MainWorkspaceMode.allCases) { mode in
                                    Text(mode.rawValue).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 280)

                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(theme.barBackground)
                        Divider()
                    }

                    Group {
                        if viewModel.workspaceMode == .connectedDevice && viewModel.activeConnectedIPod != nil {
                            ConnectedDeviceView(viewModel: viewModel)
                        } else {
                            TrackQueueView(viewModel: viewModel)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.windowBackground)

                    if let playingItem = viewModel.audioPlayer.currentItem {
                        Divider()
                        MiniPlayerBar(
                            item: playingItem,
                            showArtwork: viewModel.selectedDevice.supportsArtwork,
                            player: viewModel.audioPlayer,
                            canSkip: viewModel.canSkipPlayback,
                            onPrevious: { viewModel.playPreviousTrack() },
                            onNext: { viewModel.playNextTrack() },
                            onClose: { viewModel.audioPlayer.stop() },
                            showSyncToIPod: viewModel.currentPlayingDeviceTrack != nil,
                            isSyncingToIPod: viewModel.isSyncingPlaybackProgress,
                            onSyncToIPod: { viewModel.syncCurrentPlaybackProgressToIPod() }
                        )
                    }
                }
                .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.windowBackground)

                InspectorSettingsView(viewModel: viewModel)
                    .frame(minWidth: 300, idealWidth: 335, maxWidth: 375, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                BrandTopRightLogoView()
                    .padding(.trailing, 4)
            }
        }
        .sheet(isPresented: $viewModel.isShowingFormatMatrix) {
            FormatMatrixSheet(selectedDeviceID: viewModel.selectedDevice.id) { picked in
                viewModel.selectDevice(picked, switchToLocalConverter: true)
                viewModel.isShowingFormatMatrix = false
            }
        }
        .sheet(isPresented: $viewModel.isShowingDeviceImportSheet) {
            DeviceImportSheet(viewModel: viewModel)
        }
    }
}

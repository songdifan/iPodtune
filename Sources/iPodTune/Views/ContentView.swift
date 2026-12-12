import SwiftUI
import iPodTuneCore

struct ContentView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        NavigationSplitView {
            DeviceSidebarView(viewModel: viewModel)
                .navigationSplitViewColumnWidth(min: 250, ideal: 275, max: 320)
        } detail: {
            HSplitView {
                TrackQueueView(viewModel: viewModel)
                    .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)

                InspectorSettingsView(viewModel: viewModel)
                    .frame(minWidth: 300, idealWidth: 330, maxWidth: 370, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    viewModel.pickFiles()
                } label: {
                    Label("添加歌曲", systemImage: "plus")
                }
                .disabled(viewModel.isConverting)

                Button {
                    viewModel.pickFolder()
                } label: {
                    Label("添加文件夹", systemImage: "folder.badge.plus")
                }
                .disabled(viewModel.isConverting)

                Button {
                    viewModel.isShowingFormatMatrix = true
                } label: {
                    Label("格式支持矩阵", systemImage: "tablecells")
                }

                Button {
                    viewModel.openOutputDirectoryInFinder()
                } label: {
                    Label("打开输出目录", systemImage: "folder")
                }
            }
        }
        .sheet(isPresented: $viewModel.isShowingFormatMatrix) {
            FormatMatrixSheet(selectedDeviceID: viewModel.selectedDevice.id) { picked in
                viewModel.selectDevice(picked)
                viewModel.isShowingFormatMatrix = false
            }
        }
    }
}

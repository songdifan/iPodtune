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
        .sheet(isPresented: $viewModel.isShowingFormatMatrix) {
            FormatMatrixSheet(selectedDeviceID: viewModel.selectedDevice.id) { picked in
                viewModel.selectDevice(picked)
                viewModel.isShowingFormatMatrix = false
            }
        }
    }
}

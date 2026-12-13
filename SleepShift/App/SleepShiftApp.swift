import SwiftUI

@main
struct SleepShiftApp: App {
    @StateObject private var viewModel = SleepViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(viewModel)
                .environment(\.sleepPalette, viewModel.palette)
                .preferredColorScheme(.dark)
                .tint(viewModel.palette.sleepPrimary)
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        viewModel.reload()
                    }
                }
        }
    }
}

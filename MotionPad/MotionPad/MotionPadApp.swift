import SwiftUI

@main
struct MotionPadApp: App {
    @StateObject private var store = ProjectStore()

    var body: some Scene {
        WindowGroup("MotionPad") {
            ContentView()
                .environmentObject(store)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("開く…") { store.openProjectDialog() }
                    .keyboardShortcut("o", modifiers: .command)
                Button("保存…") { store.saveProjectDialog() }
                    .keyboardShortcut("s", modifiers: .command)
            }
        }
    }
}

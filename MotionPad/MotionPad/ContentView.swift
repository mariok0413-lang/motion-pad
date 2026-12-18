import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// 画面全体の配置：左＝オブジェクト一覧、中央＝ステージ、右＝パッド類、下＝タイムライン。
/// 操作と状態が全部1画面に見える構成。
struct ContentView: View {
    @EnvironmentObject var store: ProjectStore
    @State private var exportMessage: String?
    @State private var isExporting = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ObjectListView()
                    .frame(width: 240)
                Divider()
                StageView()
                    .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                PadsPanelView()
                    .frame(width: 320)
            }
            Divider()
            TimelineView()
                .frame(height: 168)
        }
        .frame(minWidth: 1080, minHeight: 680)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("開く") { store.openProjectDialog() }
                Button("保存") { store.saveProjectDialog() }
                Divider()
                Menu("書き出し") {
                    Button("MP4（動画）") { export(format: .mp4) }
                    Button("GIF（アニメーション）") { export(format: .gif) }
                }
                .disabled(isExporting)
            }
        }
        .overlay {
            if isExporting {
                ZStack {
                    Color.black.opacity(0.25)
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("書き出し中…").font(.callout)
                    }
                    .padding(20)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .windowBackgroundColor)))
                }
            }
        }
        .alert("書き出し", isPresented: Binding(
            get: { exportMessage != nil },
            set: { if !$0 { exportMessage = nil } }
        )) {
            Button("OK") { exportMessage = nil }
        } message: {
            Text(exportMessage ?? "")
        }
    }

    private func export(format: ExportFormat) {
        let panel = NSSavePanel()
        switch format {
        case .mp4:
            panel.allowedContentTypes = [.mpeg4Movie]
            panel.nameFieldStringValue = "motionpad.mp4"
        case .gif:
            panel.allowedContentTypes = [.gif]
            panel.nameFieldStringValue = "motionpad.gif"
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        isExporting = true
        let project = store.project
        Exporter.export(project: project, format: format, to: url) { success in
            DispatchQueue.main.async {
                isExporting = false
                exportMessage = success
                    ? "書き出しました：\(url.lastPathComponent)"
                    : "書き出しに失敗しました"
            }
        }
    }
}

import SwiftUI
import AppKit

/// 左側のパネル：オブジェクト一覧と、選択中のオブジェクトの設定。
/// 一覧の各行の右端にあるリンク印をドラッグして別の行に重ねると「親子付け」ができる。
/// 親を動かすと子も一緒に動く（グループに入れるのと同じ考え方）。
struct ObjectListView: View {
    @EnvironmentObject var store: ProjectStore
    @State private var rowFrames: [String: CGRect] = [:]
    @State private var whipSourceId: String? = nil
    @State private var whipPoint: CGPoint? = nil

    private let spaceName = "objectListSpace"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("オブジェクト")
                .font(.headline)
                .padding([.horizontal, .top], 12)
                .padding(.bottom, 6)
            addButtons
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(store.project.objects) { obj in
                        row(obj)
                    }
                }
                .padding(.horizontal, 8)
            }
            .frame(maxHeight: .infinity)
            Divider()
            inspector
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .coordinateSpace(name: spaceName)
        .overlay(whipLine)
    }

    // MARK: - 追加ボタン

    private var addButtons: some View {
        HStack(spacing: 6) {
            Button("＋図形") { store.addObject(kind: .shape) }
            Button("＋文字") { store.addObject(kind: .text) }
            Button("＋グループ") { store.addObject(kind: .group) }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    // MARK: - 一覧の行

    private func row(_ obj: AnimObject) -> some View {
        let selected = store.selectedObjectId == obj.id
        let isWhipTarget = whipSourceId != nil && whipSourceId != obj.id &&
            whipPoint.map { rowFrames[obj.id]?.contains($0) ?? false } ?? false
        return HStack(spacing: 6) {
            Image(systemName: iconName(for: obj))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 0) {
                Text(obj.name).lineLimit(1)
                if let pid = obj.parentId, let parent = store.project.object(id: pid) {
                    Text("\(parent.name) の子")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            // 親子付けのつまみ（リンク印）
            Image(systemName: "link")
                .font(.caption)
                .padding(5)
                .background(Circle().fill(Color.secondary.opacity(0.18)))
                .help("ドラッグして別の行に重ねると親子付けできます")
                .gesture(whipGesture(for: obj))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isWhipTarget ? Color.accentColor.opacity(0.35)
                      : (selected ? Color.accentColor.opacity(0.18) : Color.clear))
        )
        .background(frameReader(for: obj.id))
        .contentShape(Rectangle())
        .onTapGesture { store.selectObject(obj.id) }
    }

    private func iconName(for obj: AnimObject) -> String {
        switch obj.kind {
        case .shape: return "square.fill"
        case .text: return "textformat"
        case .group: return "square.dashed"
        }
    }

    private func frameReader(for id: String) -> some View {
        GeometryReader { geo in
            Color.clear
                .onAppear { rowFrames[id] = geo.frame(in: .named(spaceName)) }
                .onChange(of: geo.frame(in: .named(spaceName))) { _, newFrame in
                    rowFrames[id] = newFrame
                }
        }
    }

    // MARK: - 親子付けのドラッグ

    private func whipGesture(for obj: AnimObject) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(spaceName))
            .onChanged { value in
                whipSourceId = obj.id
                whipPoint = value.location
            }
            .onEnded { value in
                defer {
                    whipSourceId = nil
                    whipPoint = nil
                }
                guard let source = whipSourceId else { return }
                if let target = rowFrames.first(where: { $0.key != source && $0.value.contains(value.location) })?.key {
                    store.setParent(childId: source, parentId: target)
                }
            }
    }

    @ViewBuilder
    private var whipLine: some View {
        if let source = whipSourceId, let point = whipPoint,
           let frame = rowFrames[source] {
            Path { p in
                p.move(to: CGPoint(x: frame.maxX - 12, y: frame.midY))
                p.addLine(to: point)
            }
            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .allowsHitTesting(false)
        }
    }

    // MARK: - 選択中のオブジェクトの設定

    @ViewBuilder
    private var inspector: some View {
        if let obj = store.selectedObject {
            VStack(alignment: .leading, spacing: 8) {
                Text("設定").font(.subheadline).bold()
                HStack {
                    Text("名前").font(.caption).foregroundStyle(.secondary)
                    TextField("名前", text: nameBinding(for: obj))
                        .textFieldStyle(.roundedBorder)
                }
                if obj.kind == .text {
                    HStack {
                        Text("文字").font(.caption).foregroundStyle(.secondary)
                        TextField("文字", text: textBinding(for: obj))
                            .textFieldStyle(.roundedBorder)
                    }
                }
                if obj.kind == .shape {
                    Text("図形の種類").font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        shapePresetButton("丸", for: obj) {
                            store.setObjectShape(obj.id, to: .polygon)
                            store.updateEditingState { s in s.verts = 12; s.round = 100 }
                        }
                        shapePresetButton("四角", for: obj) {
                            store.setObjectShape(obj.id, to: .polygon)
                            store.updateEditingState { s in s.verts = 4; s.round = 12 }
                        }
                        shapePresetButton("星", for: obj) {
                            store.setObjectShape(obj.id, to: .star)
                        }
                    }
                    HStack(spacing: 6) {
                        shapePresetButton("立方体", for: obj) { store.setObjectShape(obj.id, to: .cube) }
                        shapePresetButton("球", for: obj) { store.setObjectShape(obj.id, to: .sphere) }
                        shapePresetButton("円柱", for: obj) { store.setObjectShape(obj.id, to: .cylinder) }
                    }
                }
                if let pid = obj.parentId, let parent = store.project.object(id: pid) {
                    HStack {
                        Text("親：\(parent.name)").font(.caption)
                        Spacer()
                        Button("親を外す") { store.setParent(childId: obj.id, parentId: nil) }
                            .controlSize(.small)
                    }
                } else {
                    Text("行の右端のリンク印をドラッグして別の行に重ねると、親子付けできます")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Button("このオブジェクトを削除", role: .destructive) {
                    store.deleteObject(obj.id)
                }
                .controlSize(.small)
            }
            .padding(12)
        } else {
            Text("オブジェクトが選ばれていません")
                .font(.caption).foregroundStyle(.secondary)
                .padding(12)
        }
    }

    private func shapePresetButton(_ label: String, for obj: AnimObject, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.bordered)
            .controlSize(.small)
    }

    private func nameBinding(for obj: AnimObject) -> Binding<String> {
        Binding(get: { store.project.object(id: obj.id)?.name ?? obj.name },
                set: { store.renameObject(obj.id, to: $0) })
    }

    private func textBinding(for obj: AnimObject) -> Binding<String> {
        Binding(get: { store.project.object(id: obj.id)?.text ?? obj.text },
                set: { store.setObjectText(obj.id, to: $0) })
    }
}

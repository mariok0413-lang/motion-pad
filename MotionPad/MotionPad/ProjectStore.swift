import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// アプリ全体の状態を持つクラス。画面はこのクラスの値を読んで描く。
final class ProjectStore: ObservableObject {
    @Published var project: Project {
        didSet { scheduleAutosave() }
    }
    @Published var selectedObjectId: String?
    @Published var selectedKeyframeId: String?
    @Published var currentTime: Double = 0
    @Published var isPlaying: Bool = false

    /// 編集中のファイル（自動保存とは別に「開く／保存」で使う）
    var currentFileURL: URL?

    private var playTimer: Timer?
    private var lastTickDate: Date?
    private var autosaveWorkItem: DispatchWorkItem?

    init() {
        if let saved = ProjectStore.loadAutosave() {
            project = saved
        } else {
            project = Project.sample()
        }
        selectedObjectId = project.objects.first?.id
    }

    // MARK: - 選択まわり

    var selectedObject: AnimObject? {
        guard let id = selectedObjectId else { return nil }
        return project.object(id: id)
    }

    func selectObject(_ id: String?) {
        selectedObjectId = id
        selectedKeyframeId = nil
    }

    /// パッドが編集するキーフレーム：
    /// 選択中のキーフレームがあればそれ、無ければ再生ヘッド位置にある（または直前の）キーフレーム。
    func editingKeyframe(of object: AnimObject) -> Keyframe? {
        if let kid = selectedKeyframeId,
           let kf = object.keyframes.first(where: { $0.id == kid }) {
            return kf
        }
        var candidate: Keyframe? = object.keyframes.first
        for kf in object.keyframes {
            if kf.time <= currentTime + 0.0001 {
                candidate = kf
            } else {
                break
            }
        }
        return candidate
    }

    // MARK: - 編集

    private func mutateObject(_ id: String, _ change: (inout AnimObject) -> Void) {
        guard let idx = project.objects.firstIndex(where: { $0.id == id }) else { return }
        change(&project.objects[idx])
        project.objects[idx].keyframes.sort { $0.time < $1.time }
    }

    /// パッドの操作を、編集中キーフレームの状態へ反映する。
    func updateEditingState(_ change: (inout AnimState) -> Void) {
        guard let obj = selectedObject,
              let kf = editingKeyframe(of: obj) else { return }
        mutateObject(obj.id) { o in
            guard let ki = o.keyframes.firstIndex(where: { $0.id == kf.id }) else { return }
            change(&o.keyframes[ki].state)
        }
    }

    /// パッドが今表示すべき状態（編集中キーフレームの状態）。
    var editingState: AnimState? {
        guard let obj = selectedObject, let kf = editingKeyframe(of: obj) else { return nil }
        return kf.state
    }

    /// イージングパッドが編集する区間（編集中キーフレーム→次のキーフレーム）。
    /// 最後のキーフレームのときは nil（次の区間がない）。
    var editingSegmentEasing: Easing? {
        guard let obj = selectedObject,
              let kf = editingKeyframe(of: obj),
              let idx = obj.keyframes.firstIndex(where: { $0.id == kf.id }),
              idx < obj.keyframes.count - 1 else { return nil }
        return obj.keyframes[idx].easing
    }

    func updateEditingEasing(_ change: (inout Easing) -> Void) {
        guard let obj = selectedObject,
              let kf = editingKeyframe(of: obj) else { return }
        mutateObject(obj.id) { o in
            guard let ki = o.keyframes.firstIndex(where: { $0.id == kf.id }) else { return }
            change(&o.keyframes[ki].easing)
        }
    }

    // MARK: - オブジェクトの追加・削除

    func addObject(kind: ObjectKind) {
        var count = project.objects.filter { $0.kind == kind }.count + 1
        var name: String
        switch kind {
        case .shape: name = "図形\(count)"
        case .text: name = "文字\(count)"
        case .group: name = "グループ\(count)"
        }
        // 名前が重なったら振り直す
        while project.objects.contains(where: { $0.name == name }) {
            count += 1
            switch kind {
            case .shape: name = "図形\(count)"
            case .text: name = "文字\(count)"
            case .group: name = "グループ\(count)"
            }
        }
        var st = AnimState.standard
        st.x = 0.5; st.y = 0.5
        let obj = AnimObject(
            name: name,
            kind: kind,
            shape: .polygon,
            text: kind == .text ? "文字" : "",
            keyframes: [
                Keyframe(time: 0, state: st, easing: .smooth),
                Keyframe(time: project.duration, state: st, easing: .smooth),
            ]
        )
        project.objects.append(obj)
        selectObject(obj.id)
    }

    func deleteObject(_ id: String) {
        project.objects.removeAll { $0.id == id }
        // 子の親子付けは外す
        for i in project.objects.indices where project.objects[i].parentId == id {
            project.objects[i].parentId = nil
            project.objects[i].parentRef = nil
        }
        if selectedObjectId == id {
            selectObject(project.objects.first?.id)
        }
    }

    func renameObject(_ id: String, to name: String) {
        mutateObject(id) { $0.name = name }
    }

    func setObjectText(_ id: String, to text: String) {
        mutateObject(id) { $0.text = text }
    }

    func setObjectShape(_ id: String, to shape: ShapeKind) {
        mutateObject(id) { $0.shape = shape }
    }

    // MARK: - 親子付け

    func setParent(childId: String, parentId: String?) {
        guard let child = project.object(id: childId) else { return }
        if let parentId = parentId {
            guard parentId != childId,
                  let parent = project.object(id: parentId),
                  !project.isDescendant(parent, of: childId) else { return }
            let ref = project.worldState(of: parent, at: currentTime)
            mutateObject(childId) { o in
                o.parentId = parentId
                o.parentRef = ref
            }
        } else {
            mutateObject(childId) { o in
                o.parentId = nil
                o.parentRef = nil
            }
        }
    }

    // MARK: - キーフレーム操作

    func addKeyframe(for objectId: String) {
        guard let obj = project.object(id: objectId) else { return }
        let t = (currentTime * 20).rounded() / 20  // 0.05秒単位にそろえる
        if let existing = obj.keyframes.first(where: { abs($0.time - t) < 0.001 }) {
            selectedKeyframeId = existing.id
            return
        }
        let state = obj.state(at: t)
        let kf = Keyframe(time: t, state: state, easing: .smooth)
        mutateObject(objectId) { $0.keyframes.append(kf) }
        selectedKeyframeId = kf.id
    }

    func deleteKeyframe(_ keyframeId: String, of objectId: String) {
        mutateObject(objectId) { o in
            o.keyframes.removeAll { $0.id == keyframeId && $0.time > 0.0001 }
        }
        if selectedKeyframeId == keyframeId {
            selectedKeyframeId = nil
        }
    }

    func moveKeyframe(_ keyframeId: String, of objectId: String, to newTime: Double) {
        let clamped = min(max(newTime, 0.05), project.duration)
        mutateObject(objectId) { o in
            guard let ki = o.keyframes.firstIndex(where: { $0.id == keyframeId }) else { return }
            if o.keyframes[ki].time <= 0.0001 { return }  // 0秒のキーフレームは固定
            o.keyframes[ki].time = clamped
        }
    }

    func selectKeyframe(_ keyframeId: String?, at time: Double? = nil) {
        selectedKeyframeId = keyframeId
        if let time = time {
            currentTime = time
        }
    }

    // MARK: - 再生

    func togglePlay() {
        isPlaying ? pause() : play()
    }

    func play() {
        if currentTime >= project.duration - 0.0001 {
            currentTime = 0
        }
        isPlaying = true
        lastTickDate = Date()
        playTimer?.invalidate()
        playTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func pause() {
        isPlaying = false
        playTimer?.invalidate()
        playTimer = nil
    }

    func seek(to time: Double) {
        currentTime = min(max(time, 0), project.duration)
    }

    private func tick() {
        let now = Date()
        if let last = lastTickDate {
            currentTime += now.timeIntervalSince(last)
        }
        lastTickDate = now
        if currentTime >= project.duration {
            currentTime = project.duration
            pause()
        }
    }

    // MARK: - 保存・読み込み

    static var autosaveURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("MotionPad", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("autosave.json")
    }

    static func loadAutosave() -> Project? {
        guard let data = try? Data(contentsOf: autosaveURL) else { return nil }
        return try? JSONDecoder().decode(Project.self, from: data)
    }

    private func scheduleAutosave() {
        autosaveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if let data = try? ProjectStore.encoder.encode(self.project) {
                try? data.write(to: ProjectStore.autosaveURL, options: .atomic)
            }
        }
        autosaveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    /// 「開く」ダイアログでプロジェクトファイルを読み込む。
    func openProjectDialog() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.json]
        panel.allowsMultipleSelection = false
        panel.message = "プロジェクトファイル（JSON）を選んでください"
        if panel.runModal() == .OK, let url = panel.url,
           let data = try? Data(contentsOf: url),
           let loaded = try? JSONDecoder().decode(Project.self, from: data) {
            pause()
            project = loaded
            currentFileURL = url
            currentTime = 0
            selectObject(project.objects.first?.id)
        }
    }

    /// 「保存」ダイアログでプロジェクトファイルを書き出す。
    func saveProjectDialog() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.json]
        panel.nameFieldStringValue = currentFileURL?.lastPathComponent ?? "motionpad-project.json"
        panel.message = "プロジェクトファイル（JSON）として保存します"
        if panel.runModal() == .OK, let url = panel.url,
           let data = try? ProjectStore.encoder.encode(project) {
            try? data.write(to: url, options: .atomic)
            currentFileURL = url
        }
    }
}

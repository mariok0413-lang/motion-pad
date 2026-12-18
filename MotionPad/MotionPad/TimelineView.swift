import SwiftUI
import AppKit

/// 下部のタイムライン：物差し・再生ヘッド・オブジェクトごとのトラック・キーフレーム。
struct TimelineView: View {
    @EnvironmentObject var store: ProjectStore

    private let labelWidth: CGFloat = 120
    private let rulerHeight: CGFloat = 22
    private let trackHeight: CGFloat = 28

    var body: some View {
        VStack(spacing: 0) {
            transportBar
            Divider()
            HStack(spacing: 0) {
                labelColumn
                GeometryReader { geo in
                    lanes(width: geo.size.width)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - 操作バー

    private var transportBar: some View {
        HStack(spacing: 10) {
            Button {
                store.pause()
                store.seek(to: 0)
            } label: {
                Image(systemName: "backward.end.fill")
            }
            .help("先頭へ")
            Button {
                store.togglePlay()
            } label: {
                Image(systemName: store.isPlaying ? "pause.fill" : "play.fill")
            }
            .help(store.isPlaying ? "一時停止" : "再生")
            Text(String(format: "%.2f秒 / %.0f秒", store.currentTime, store.project.duration))
                .font(.callout)
                .monospacedDigit()
            Spacer()
            if let obj = store.selectedObject {
                Button("キーフレーム追加") {
                    store.addKeyframe(for: obj.id)
                }
                .help("今の時刻に、今の状態でキーフレームを追加します")
                Button("キーフレーム削除") {
                    if let kid = store.selectedKeyframeId {
                        store.deleteKeyframe(kid, of: obj.id)
                    }
                }
                .disabled(!canDeleteSelectedKeyframe)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var canDeleteSelectedKeyframe: Bool {
        guard let obj = store.selectedObject,
              let kid = store.selectedKeyframeId,
              let kf = obj.keyframes.first(where: { $0.id == kid }) else { return false }
        return kf.time > 0.0001
    }

    // MARK: - 左の名前列

    private var labelColumn: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: rulerHeight)
            ForEach(store.project.objects) { obj in
                Text(obj.name)
                    .font(.caption)
                    .lineLimit(1)
                    .frame(height: trackHeight)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 10)
                    .background(store.selectedObjectId == obj.id
                                ? Color.accentColor.opacity(0.15) : Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture { store.selectObject(obj.id) }
            }
            Spacer(minLength: 0)
        }
        .frame(width: labelWidth)
    }

    // MARK: - レーン側

    private func lanes(width: CGFloat) -> some View {
        let duration = store.project.duration
        let pps = width / CGFloat(duration)  // 1秒あたりの幅
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ruler(width: width, pps: pps)
                ForEach(store.project.objects) { obj in
                    trackLane(obj: obj, width: width, pps: pps)
                }
                Spacer(minLength: 0)
            }
            // 再生ヘッド
            Rectangle()
                .fill(Color.red)
                .frame(width: 2)
                .offset(x: CGFloat(store.currentTime) * pps - 1)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    // レーン部分のクリック／ドラッグで再生ヘッドを動かす
                    if value.location.y < rulerHeight + CGFloat(store.project.objects.count) * trackHeight {
                        store.pause()
                        store.seek(to: Double(value.location.x / pps))
                    }
                }
        )
    }

    private func ruler(width: CGFloat, pps: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color(nsColor: .controlBackgroundColor))
            ForEach(Array(stride(from: 0.0, through: store.project.duration, by: 0.5)), id: \.self) { t in
                Rectangle()
                    .fill(Color.secondary.opacity(0.5))
                    .frame(width: 1, height: t.truncatingRemainder(dividingBy: 1) == 0 ? 10 : 6)
                    .offset(x: CGFloat(t) * pps, y: rulerHeight - (t.truncatingRemainder(dividingBy: 1) == 0 ? 10 : 6))
                if t.truncatingRemainder(dividingBy: 1) == 0 {
                    Text("\(Int(t))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .offset(x: CGFloat(t) * pps + 3, y: 1)
                }
            }
        }
        .frame(height: rulerHeight)
    }

    private func trackLane(obj: AnimObject, width: CGFloat, pps: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(store.selectedObjectId == obj.id
                      ? Color.accentColor.opacity(0.07)
                      : Color(nsColor: .textBackgroundColor).opacity(0.5))
            Rectangle()
                .fill(Color.secondary.opacity(0.25))
                .frame(height: 1)
                .offset(y: trackHeight - 1)
            ForEach(obj.keyframes) { kf in
                KeyframeDiamond(object: obj, keyframe: kf, pps: pps)
                    .position(x: CGFloat(kf.time) * pps, y: trackHeight / 2)
            }
        }
        .frame(height: trackHeight)
        .contentShape(Rectangle())
        .onTapGesture {
            store.selectObject(obj.id)
        }
    }
}

/// キーフレームのダイヤ印。クリックで選択、横ドラッグで時刻を移動（0秒のものは固定）。
private struct KeyframeDiamond: View {
    @EnvironmentObject var store: ProjectStore
    let object: AnimObject
    let keyframe: Keyframe
    let pps: CGFloat
    @State private var dragBaseTime: Double? = nil

    private var isSelected: Bool {
        store.selectedKeyframeId == keyframe.id && store.selectedObjectId == object.id
    }

    var body: some View {
        Rectangle()
            .fill(isSelected ? Color.orange : Color(nsColor: .controlAccentColor))
            .frame(width: 13, height: 13)
            .rotationEffect(.degrees(45))
            .overlay(
                Rectangle()
                    .stroke(Color.white, lineWidth: 1)
                    .frame(width: 13, height: 13)
                    .rotationEffect(.degrees(45))
            )
            .contentShape(Rectangle())
            .onTapGesture {
                store.selectObject(object.id)
                store.selectKeyframe(keyframe.id, at: keyframe.time)
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        if keyframe.time <= 0.0001 { return }  // 0秒は固定
                        if dragBaseTime == nil { dragBaseTime = keyframe.time }
                        store.selectObject(object.id)
                        store.selectKeyframe(keyframe.id)
                        let delta = Double(value.translation.width / pps)
                        store.moveKeyframe(keyframe.id, of: object.id, to: (dragBaseTime ?? keyframe.time) + delta)
                    }
                    .onEnded { _ in
                        dragBaseTime = nil
                        store.seek(to: store.selectedObject?.keyframes.first(where: { $0.id == keyframe.id })?.time ?? store.currentTime)
                    }
            )
    }
}

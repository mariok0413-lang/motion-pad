import SwiftUI
import AppKit

/// イージングパッド：キーフレーム間の動きの加速・減速をカーブで編集する部品。
/// 正方形の面が「横＝時間の進み、縦＝進み具合」のグラフになっていて、
/// 線（カーブ）のつまみをドラッグして曲げることで
/// 「最初ゆっくり→最後速い」「最初速い→最後ピタッ」などを決める。
/// 設定はキーフレームの区間ごとに持つ。プリセットを選ぶこともでき、
/// パッドで曲げるとその区間は「カスタム」扱いになる。
struct EasingPadView: View {
    @EnvironmentObject var store: ProjectStore
    @State private var activeHandle: Int? = nil  // ドラッグ中のつまみ（1 or 2）
    /// ドラッグ開始時点のつまみの値（Shift固定の基準）と、固定中の軸。
    @State private var dragStartCP: (x: Double, y: Double)? = nil
    @State private var lockedAxis: PadAxisLock? = nil

    /// 編集中の区間（キーフレーム→次のキーフレーム）の情報。
    private var segment: (from: Double, to: Double, easing: Easing)? {
        guard let obj = store.selectedObject,
              let kf = store.editingKeyframe(of: obj),
              let idx = obj.keyframes.firstIndex(where: { $0.id == kf.id }),
              idx < obj.keyframes.count - 1 else { return nil }
        return (kf.time, obj.keyframes[idx + 1].time, kf.easing)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("イージング").font(.subheadline).bold()
                if let seg = segment {
                    Text(String(format: "%.1f秒 → %.1f秒", seg.from, seg.to))
                        .font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text(seg.easing.kind.label)
                        .font(.caption).bold()
                        .foregroundStyle(seg.easing.kind == .custom ? Color.accentColor : .secondary)
                }
            }
            if let seg = segment {
                presetButtons(current: seg.easing.kind)
                pad(easing: seg.easing)
                Text(seg.easing.kind == .bounce
                     ? "「弾む」はプリセット専用です。面をドラッグするとカスタムになります。"
                     : "つまみ（丸）をドラッグするとカーブが曲がり、カスタムになります。Shiftを押しながらだと横だけ／縦だけに固定できます。")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("最後のキーフレームには、次の区間がありません")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - プリセット

    private func presetButtons(current: EasingKind) -> some View {
        HStack(spacing: 6) {
            ForEach([EasingKind.linear, .smooth, .bounce], id: \.self) { kind in
                Button(kind.label) {
                    store.updateEditingEasing { $0 = Easing.preset(kind) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(current == kind)
            }
            Spacer()
        }
    }

    // MARK: - カーブ編集の面

    private func pad(easing: Easing) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor))
                // 対角線（まっすぐの参考線）
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h))
                    p.addLine(to: CGPoint(x: w, y: 0))
                }
                .stroke(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                // カーブ本体
                curvePath(easing: easing, w: w, h: h)
                    .stroke(Color.accentColor, lineWidth: 2.5)
                // 制御点の線とつまみ（弾むのときは出さない）
                if easing.kind != .bounce {
                    controlLines(easing: easing, w: w, h: h)
                    handle(at: CGPoint(x: easing.cp1x * Double(w), y: (1 - easing.cp1y) * Double(h)))
                    handle(at: CGPoint(x: easing.cp2x * Double(w), y: (1 - easing.cp2y) * Double(h)))
                }
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.secondary.opacity(0.45), lineWidth: 1)
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(easing: easing, w: w, h: h))
        }
        .frame(height: 280)
    }

    private func curvePath(easing: Easing, w: CGFloat, h: CGFloat) -> Path {
        Path { p in
            let steps = 40
            for i in 0...steps {
                let u = Double(i) / Double(steps)
                let v = easing.evaluate(u)
                let pt = CGPoint(x: CGFloat(u) * w, y: CGFloat(1 - v) * h)
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
        }
    }

    private func controlLines(easing: Easing, w: CGFloat, h: CGFloat) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: h))
            p.addLine(to: CGPoint(x: CGFloat(easing.cp1x) * w, y: CGFloat(1 - easing.cp1y) * h))
            p.move(to: CGPoint(x: w, y: 0))
            p.addLine(to: CGPoint(x: CGFloat(easing.cp2x) * w, y: CGFloat(1 - easing.cp2y) * h))
        }
        .stroke(Color.orange.opacity(0.6), lineWidth: 1)
    }

    private func handle(at point: CGPoint) -> some View {
        Circle()
            .fill(Color.orange)
            .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
            .frame(width: 14, height: 14)
            .position(point)
    }

    // MARK: - ドラッグでカーブを曲げる

    private func dragGesture(easing: Easing, w: CGFloat, h: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // ドラッグ開始時に、近い方のつまみを選ぶ
                if activeHandle == nil {
                    let start = value.startLocation
                    let d1 = hypot(start.x - CGFloat(easing.cp1x) * w, start.y - CGFloat(1 - easing.cp1y) * h)
                    let d2 = hypot(start.x - CGFloat(easing.cp2x) * w, start.y - CGFloat(1 - easing.cp2y) * h)
                    activeHandle = d1 <= d2 ? 1 : 2
                    // プリセットのまま曲げ始めたらカスタムにする（弾むは ゆっくり入り の形から）
                    let base = easing.kind == .bounce ? Easing.smooth : easing
                    // ドラッグ開始時点のつまみの値を記録する（Shift固定の基準）
                    dragStartCP = activeHandle == 1
                        ? (base.cp1x, base.cp1y) : (base.cp2x, base.cp2y)
                    if easing.kind != .custom {
                        store.updateEditingEasing { e in
                            e = base
                            e.kind = .custom
                        }
                    }
                }
                var gx = min(1, max(0, Double(value.location.x / w)))
                var gy = min(1, max(0, 1 - Double(value.location.y / h)))
                if NSEvent.modifierFlags.contains(.shift), let startCP = dragStartCP {
                    // Shift押下中：開始点から移動量の大きい方の軸だけ動かし、
                    // もう一方は開始時点の値に固定する（XYパッドと同じ挙動）
                    if lockedAxis == nil {
                        let dx = Double(value.translation.width / w)
                        let dy = -Double(value.translation.height / h)
                        lockedAxis = abs(dx) >= abs(dy) ? .horizontal : .vertical
                    }
                    if lockedAxis == .horizontal {
                        gy = startCP.y
                    } else {
                        gx = startCP.x
                    }
                } else {
                    // Shiftを離したら通常の2軸ドラッグに戻る
                    lockedAxis = nil
                }
                if activeHandle == 1 {
                    store.updateEditingEasing { e in
                        e.kind = .custom
                        e.cp1x = gx; e.cp1y = gy
                    }
                } else if activeHandle == 2 {
                    store.updateEditingEasing { e in
                        e.kind = .custom
                        e.cp2x = gx; e.cp2y = gy
                    }
                }
            }
            .onEnded { _ in
                activeHandle = nil
                dragStartCP = nil
                lockedAxis = nil
            }
    }
}

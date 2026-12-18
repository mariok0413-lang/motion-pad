import SwiftUI
import AppKit

/// Shiftドラッグで固定する軸。
enum PadAxisLock {
    case horizontal
    case vertical
}

/// XYパッド：正方形の面で点をドラッグして、横軸と縦軸の2つの値を同時に決める部品。
/// x は 0（左）〜1（右）、y は 0（下）〜1（上）に正規化した値でやり取りする。
/// ドラッグ中に Shift を押すと、ドラッグ開始点から見て移動量の大きい方の軸だけに
/// 動きが固定され、もう一方の軸はドラッグ開始時点の値のままになる。
/// Shift を離すと通常の2軸ドラッグに戻る。
struct XYPadView: View {
    let title: String
    let xLabel: String
    let yLabel: String
    @Binding var xValue: Double
    @Binding var yValue: Double
    var disabled: Bool = false
    /// 位置パッド専用：値が 0〜1 の外（-1.0〜2.0）まで出られるようにする。
    /// ステージの画面外に物を置くためのもの。
    var allowsOverflow: Bool = false
    /// パッドの辺（右辺・下辺）に付ける追加のスライダー。
    /// 1つのパッドで扱える値を増やすための仕組み。
    var rightEdge: EdgeSliderConfig? = nil
    var bottomEdge: EdgeSliderConfig? = nil

    /// ドラッグ開始時点の値（Shift固定の基準）と、固定中の軸。
    @State private var dragOrigin: (x: Double, y: Double)? = nil
    @State private var lockedAxis: PadAxisLock? = nil

    /// パッド内に描くための表示位置（0〜1に収めたもの）と、外に出ているか。
    private var displayX: Double { min(1, max(0, xValue)) }
    private var displayY: Double { min(1, max(0, yValue)) }
    private var isOutside: Bool {
        xValue < 0 || xValue > 1 || yValue < 0 || yValue > 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title).font(.subheadline).bold()
                Spacer()
                Text(xLabel).font(.caption2).foregroundStyle(.secondary)
                Text(yLabel).font(.caption2).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 6) {
                VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor))
                    // 中央の十字線
                    Path { p in
                        p.move(to: CGPoint(x: w / 2, y: 0))
                        p.addLine(to: CGPoint(x: w / 2, y: h))
                        p.move(to: CGPoint(x: 0, y: h / 2))
                        p.addLine(to: CGPoint(x: w, y: h / 2))
                    }
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    // Shift固定中のガイド線（固定している軸の向きに、点を通る線を引く）
                    if let axis = lockedAxis {
                        Path { p in
                            if axis == .horizontal {
                                let y = CGFloat(1 - displayY) * h
                                p.move(to: CGPoint(x: 0, y: y))
                                p.addLine(to: CGPoint(x: w, y: y))
                            } else {
                                let x = CGFloat(displayX) * w
                                p.move(to: CGPoint(x: x, y: 0))
                                p.addLine(to: CGPoint(x: x, y: h))
                            }
                        }
                        .stroke(Color.accentColor.opacity(0.55), lineWidth: 1)
                    }
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.secondary.opacity(0.45), lineWidth: 1)
                    // 値がパッドの外（画面外の位置）にある間は、点を端に寄せて半透明にする
                    Circle()
                        .fill(Color.accentColor.opacity(isOutside ? 0.4 : 1.0))
                        .overlay(
                            Circle().stroke(Color.accentColor, lineWidth: isOutside ? 2 : 0)
                        )
                        .frame(width: 16, height: 16)
                        .shadow(radius: 2)
                        .position(x: CGFloat(displayX) * w, y: CGFloat(1 - displayY) * h)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            guard !disabled else { return }
                            // 位置パッドは端の外までドラッグできる（値は -1.0〜2.0）。
                            // 他のパッドは従来どおり 0〜1 に収める。
                            let lo = allowsOverflow ? -1.0 : 0.0
                            let hi = allowsOverflow ? 2.0 : 1.0
                            let nx = min(hi, max(lo, Double(v.location.x / w)))
                            let ny = min(hi, max(lo, 1 - Double(v.location.y / h)))
                            // ドラッグ開始時点の値を記録する（Shift固定の基準）
                            let origin: (x: Double, y: Double)
                            if let o = dragOrigin {
                                origin = o
                            } else {
                                origin = (xValue, yValue)
                                dragOrigin = origin
                            }
                            if NSEvent.modifierFlags.contains(.shift) {
                                // Shift押下中：開始点から移動量の大きい方の軸だけ動かし、
                                // もう一方は開始時点の値に固定する
                                if lockedAxis == nil {
                                    lockedAxis = abs(nx - origin.x) >= abs(ny - origin.y)
                                        ? .horizontal : .vertical
                                }
                                if lockedAxis == .horizontal {
                                    xValue = nx
                                    yValue = origin.y
                                } else {
                                    xValue = origin.x
                                    yValue = ny
                                }
                            } else {
                                // Shiftを離したら通常の2軸ドラッグに戻る
                                lockedAxis = nil
                                xValue = nx
                                yValue = ny
                            }
                        }
                        .onEnded { _ in
                            dragOrigin = nil
                            lockedAxis = nil
                        }
                )
            }
            .frame(height: 142)
                    if let bottomEdge {
                        EdgeSliderView(config: bottomEdge, vertical: false)
                    }
                }
                if let rightEdge {
                    EdgeSliderView(config: rightEdge, vertical: true)
                        .frame(height: 142)
                }
            }
            .opacity(disabled ? 0.45 : 1.0)
        }
    }
}

/// パッドの辺に付ける細いスライダーの設定。
struct EdgeSliderConfig {
    let label: String
    let binding: Binding<Double>
    let range: ClosedRange<Double>
    let display: (Double) -> String
}

/// パッドの周り（辺）に置く細いスライダー。縦置き・横置き両対応。
/// パッドの面のドラッグとは場所が分かれているので、取り合いにならない。
struct EdgeSliderView: View {
    let config: EdgeSliderConfig
    let vertical: Bool

    private var fraction: Double {
        let span = config.range.upperBound - config.range.lowerBound
        guard span > 0 else { return 0 }
        return min(1, max(0, (config.binding.wrappedValue - config.range.lowerBound) / span))
    }

    var body: some View {
        if vertical {
            VStack(spacing: 3) {
                GeometryReader { geo in
                    track(size: geo.size)
                }
                .frame(width: 18)
                Text(config.label)
                    .font(.caption2).foregroundStyle(.secondary)
                Text(config.display(config.binding.wrappedValue))
                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
        } else {
            HStack(spacing: 6) {
                Text(config.label)
                    .font(.caption2).foregroundStyle(.secondary)
                GeometryReader { geo in
                    track(size: geo.size)
                }
                .frame(height: 18)
                Text(config.display(config.binding.wrappedValue))
                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    private func track(size: CGSize) -> some View {
        let w = size.width
        let h = size.height
        let thumb: CGFloat = 14
        let pos = vertical
            ? CGPoint(x: w / 2, y: (1 - CGFloat(fraction)) * max(h - thumb, 0) + thumb / 2)
            : CGPoint(x: CGFloat(fraction) * max(w - thumb, 0) + thumb / 2, y: h / 2)
        return ZStack {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.secondary.opacity(0.22))
            Circle()
                .fill(Color.accentColor)
                .frame(width: thumb, height: thumb)
                .shadow(radius: 1)
                .position(pos)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let f: Double
                    if vertical {
                        let usable = max(h - thumb, 1)
                        f = 1 - Double(min(max(v.location.y - thumb / 2, 0), usable) / usable)
                    } else {
                        let usable = max(w - thumb, 1)
                        f = Double(min(max(v.location.x - thumb / 2, 0), usable) / usable)
                    }
                    let span = config.range.upperBound - config.range.lowerBound
                    config.binding.wrappedValue = config.range.lowerBound + f * span
                }
        )
    }
}

/// 数字で直接入力する欄。パッドで大まかに決めたあと、最後の詰めに使う。
/// Enterか、欄の外をクリックした時点で確定し、範囲の外の値は丸める。
struct NumberInputField: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var suffix: String = ""

    @State private var text: String = ""
    @FocusState private var isFocused: Bool

    private func formatted(_ v: Double) -> String { "\(Int(v.rounded()))" }

    private func commit() {
        let cleaned = text.replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "％", with: "")
            .replacingOccurrences(of: "%", with: "")
        if let v = Double(cleaned) {
            value = min(range.upperBound, max(range.lowerBound, v.rounded()))
        }
        text = formatted(value)
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 58)
                .font(.caption).monospacedDigit()
                .focused($isFocused)
                .onSubmit { commit() }
                .onChange(of: isFocused) { _, focused in
                    if !focused { commit() }
                }
                .onAppear { text = formatted(value) }
                .onChange(of: value) { _, v in
                    if !isFocused { text = formatted(v) }
                }
            if !suffix.isEmpty {
                Text(suffix).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// 右側のパネル：4つのXYパッド＋「いまの値」表示＋イージングパッド。
struct PadsPanelView: View {
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if store.selectedObject == nil {
                    Text("オブジェクトを選んでください")
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                } else {
                    Text("パッド（編集中のキーフレーム）")
                        .font(.headline)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        XYPadView(title: "位置", xLabel: "横", yLabel: "縦",
                                  xValue: positionX, yValue: positionY,
                                  allowsOverflow: true)
                        XYPadView(title: "サイズ", xLabel: "横", yLabel: "縦",
                                  xValue: sizeX, yValue: sizeY,
                                  rightEdge: EdgeSliderConfig(
                                      label: "回転", binding: rotation, range: -180...180,
                                      display: { "\(Int($0.rounded()))°" }),
                                  bottomEdge: EdgeSliderConfig(
                                      label: "全体", binding: uniformScale, range: 0.2...3.0,
                                      display: { "\(Int(($0 * 100).rounded()))%" }))
                        // パッドの役割は、選んでいる物に合わせて切り替わる。
                        // 立体を選んでいる間は「変形」ではなく「3D回転」になる。
                        if isPseudo3DSelected {
                            XYPadView(title: "3D回転", xLabel: "横回転", yLabel: "縦回転",
                                      xValue: rotYPadding, yValue: rotXPadding)
                        } else {
                            XYPadView(title: "変形", xLabel: "頂点", yLabel: "丸み",
                                      xValue: morphX, yValue: morphY)
                        }
                        XYPadView(title: "色", xLabel: "色味", yLabel: "濃さ",
                                  xValue: colorX, yValue: colorY)
                    }
                    HStack {
                        Spacer()
                        Button("回転を0°に戻す") {
                            store.updateEditingState { $0.rot = 0 }
                        }
                        .font(.caption)
                    }
                    Text("Shiftを押しながらドラッグすると、横だけ／縦だけに固定できます")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("位置のパッドは、端の外までドラッグすると画面の外にも置けます")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("ステージの上でも物をドラッグして動かせます。Commandを押しながらだと中央や他の物に吸着し、Optionだとゆっくり動きます")
                        .font(.caption).foregroundStyle(.secondary)
                    if isPseudo3DSelected {
                        Text("立体を選んでいる間、「変形」の場所は「3D回転」に切り替わります")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    readouts
                    Divider()
                    EasingPadView()
                }
            }
            .padding(12)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// 立体（立方体・球・円柱）を選んでいるか。この間、変形パッドは3D回転パッドに切り替わる。
    private var isPseudo3DSelected: Bool {
        guard let obj = store.selectedObject else { return false }
        return obj.kind == .shape && obj.shape.isPseudo3D
    }

    // MARK: - サイズパッドの辺スライダー（回転・全体の大きさ）

    private var rotation: Binding<Double> {
        Binding(get: { store.editingState?.rot ?? 0 },
                set: { v in store.updateEditingState { $0.rot = v } })
    }

    /// 全体の大きさ：横と縦を同じ割合で拡縮する（横縦の比は保つ）。
    /// 表示値は横と縦の平均。ドラッグすると、その比率で両方に掛け算する。
    private var uniformScale: Binding<Double> {
        Binding(
            get: {
                let s = store.editingState
                return ((s?.scaleX ?? 1.0) + (s?.scaleY ?? 1.0)) / 2
            },
            set: { newValue in
                store.updateEditingState { st in
                    let current = (st.scaleX + st.scaleY) / 2
                    guard current > 0.001 else { return }
                    let factor = newValue / current
                    st.scaleX = min(3.0, max(0.2, st.scaleX * factor))
                    st.scaleY = min(3.0, max(0.2, st.scaleY * factor))
                }
            })
    }

    // MARK: - 値の表示と数字入力

    /// 「いまの値」は数字でも直接変えられる（微調整用）。
    private var readouts: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("いまの値（数字でも変えられます）").font(.subheadline).bold()
            if store.editingState != nil {
                HStack(spacing: 10) {
                    Text("位置").font(.caption).frame(width: 44, alignment: .leading)
                    NumberInputField(label: "横", value: posXPercent, range: -100...200, suffix: "%")
                    NumberInputField(label: "縦", value: posYPercent, range: -100...200, suffix: "%")
                }
                HStack(spacing: 10) {
                    Text("大きさ").font(.caption).frame(width: 44, alignment: .leading)
                    NumberInputField(label: "横", value: scaleXPercent, range: 20...300, suffix: "%")
                    NumberInputField(label: "縦", value: scaleYPercent, range: 20...300, suffix: "%")
                }
                HStack(spacing: 10) {
                    Text("回転").font(.caption).frame(width: 44, alignment: .leading)
                    NumberInputField(label: "", value: rotationField, range: -180...180, suffix: "°")
                }
                if isPseudo3DSelected {
                    HStack(spacing: 10) {
                        Text("3D回転").font(.caption).frame(width: 44, alignment: .leading)
                        NumberInputField(label: "横", value: rotYField, range: -180...180, suffix: "°")
                        NumberInputField(label: "縦", value: rotXField, range: -180...180, suffix: "°")
                    }
                } else {
                    HStack(spacing: 10) {
                        Text("変形").font(.caption).frame(width: 44, alignment: .leading)
                        NumberInputField(label: "頂点", value: vertsField, range: 3...12)
                        NumberInputField(label: "丸み", value: roundField, range: 0...100, suffix: "%")
                    }
                }
                HStack(spacing: 10) {
                    Text("色").font(.caption).frame(width: 44, alignment: .leading)
                    NumberInputField(label: "色味", value: hueField, range: 0...360, suffix: "°")
                    NumberInputField(label: "濃さ", value: satField, range: 0...100, suffix: "%")
                }
            } else {
                Text("キーフレームがありません").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 数字入力用の対応づけ（表示は%や°に直した値でやり取りする）

    private var posXPercent: Binding<Double> {
        Binding(get: { (store.editingState?.x ?? 0.5) * 100 },
                set: { v in store.updateEditingState { $0.x = v / 100 } })
    }
    private var posYPercent: Binding<Double> {
        Binding(get: { (store.editingState?.y ?? 0.5) * 100 },
                set: { v in store.updateEditingState { $0.y = v / 100 } })
    }
    private var scaleXPercent: Binding<Double> {
        Binding(get: { (store.editingState?.scaleX ?? 1.0) * 100 },
                set: { v in store.updateEditingState { $0.scaleX = v / 100 } })
    }
    private var scaleYPercent: Binding<Double> {
        Binding(get: { (store.editingState?.scaleY ?? 1.0) * 100 },
                set: { v in store.updateEditingState { $0.scaleY = v / 100 } })
    }
    private var rotationField: Binding<Double> {
        Binding(get: { store.editingState?.rot ?? 0 },
                set: { v in store.updateEditingState { $0.rot = v } })
    }
    private var rotYField: Binding<Double> {
        Binding(get: { store.editingState?.rotY ?? 0 },
                set: { v in store.updateEditingState { $0.rotY = v } })
    }
    private var rotXField: Binding<Double> {
        Binding(get: { store.editingState?.rotX ?? 0 },
                set: { v in store.updateEditingState { $0.rotX = v } })
    }
    private var vertsField: Binding<Double> {
        Binding(get: { Double(store.editingState?.verts ?? 4) },
                set: { v in store.updateEditingState { $0.verts = Int(v.rounded()) } })
    }
    private var roundField: Binding<Double> {
        Binding(get: { store.editingState?.round ?? 0 },
                set: { v in store.updateEditingState { $0.round = v } })
    }
    private var hueField: Binding<Double> {
        Binding(get: { store.editingState?.hue ?? 0 },
                set: { v in store.updateEditingState { $0.hue = v } })
    }
    private var satField: Binding<Double> {
        Binding(get: { store.editingState?.sat ?? 0 },
                set: { v in store.updateEditingState { $0.sat = v } })
    }

    // MARK: - パッドと値の対応づけ

    private var positionX: Binding<Double> {
        Binding(get: { store.editingState?.x ?? 0.5 },
                set: { v in store.updateEditingState { $0.x = v } })
    }
    private var positionY: Binding<Double> {
        Binding(get: { 1 - (store.editingState?.y ?? 0.5) },
                set: { v in store.updateEditingState { $0.y = 1 - v } })
    }
    private var sizeX: Binding<Double> {
        Binding(get: { ((store.editingState?.scaleX ?? 1.0) - 0.2) / 2.8 },
                set: { v in store.updateEditingState { $0.scaleX = 0.2 + v * 2.8 } })
    }
    private var sizeY: Binding<Double> {
        Binding(get: { ((store.editingState?.scaleY ?? 1.0) - 0.2) / 2.8 },
                set: { v in store.updateEditingState { $0.scaleY = 0.2 + v * 2.8 } })
    }
    private var rotYPadding: Binding<Double> {
        Binding(get: { ((store.editingState?.rotY ?? 0) + 180) / 360 },
                set: { v in store.updateEditingState { $0.rotY = v * 360 - 180 } })
    }
    private var rotXPadding: Binding<Double> {
        Binding(get: { ((store.editingState?.rotX ?? 0) + 180) / 360 },
                set: { v in store.updateEditingState { $0.rotX = v * 360 - 180 } })
    }
    private var morphX: Binding<Double> {
        Binding(get: { Double((store.editingState?.verts ?? 4) - 3) / 9.0 },
                set: { v in
                    store.updateEditingState { $0.verts = 3 + Int((v * 9).rounded()) }
                })
    }
    private var morphY: Binding<Double> {
        Binding(get: { (store.editingState?.round ?? 0) / 100 },
                set: { v in store.updateEditingState { $0.round = v * 100 } })
    }
    private var colorX: Binding<Double> {
        Binding(get: { (store.editingState?.hue ?? 0) / 360 },
                set: { v in store.updateEditingState { $0.hue = v * 360 } })
    }
    private var colorY: Binding<Double> {
        Binding(get: { (store.editingState?.sat ?? 0) / 100 },
                set: { v in store.updateEditingState { $0.sat = v * 100 } })
    }
}

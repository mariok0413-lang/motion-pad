import SwiftUI
import AppKit

/// 中央のステージ。今の時刻の状態で全オブジェクトを描く。
/// 物はドラッグでも動かせる。修飾キーの役割はパッドとそろえてある：
/// Shift＝横・縦の固定、Option＝ゆっくり微調整、Command＝吸着（スナップ）。
struct StageView: View {
    @EnvironmentObject var store: ProjectStore

    // ステージ上ドラッグの作業用
    @State private var dragObjectId: String? = nil
    @State private var dragStartState: AnimState? = nil
    @State private var dragStartWorld: AnimState? = nil
    @State private var dragAxisLock: PadAxisLock? = nil
    @State private var snapGuideX: Double? = nil
    @State private var snapGuideY: Double? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Rectangle()
                    .fill(Color(nsColor: .textBackgroundColor))
                // 薄い方眼（位置の目安）
                gridLines(size: geo.size)
                ForEach(store.project.objects) { obj in
                    objectView(obj, stageSize: geo.size)
                }
                // 吸着中のガイド線
                snapGuides(size: geo.size)
            }
            .clipped()
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func snapGuides(size: CGSize) -> some View {
        Path { p in
            if let gx = snapGuideX {
                let x = CGFloat(gx) * size.width
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x, y: size.height))
            }
            if let gy = snapGuideY {
                let y = CGFloat(gy) * size.height
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
    }

    private func gridLines(size: CGSize) -> some View {
        Path { p in
            let step: CGFloat = 40
            var x: CGFloat = step
            while x < size.width {
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = step
            while y < size.height {
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
        }
        .stroke(Color.secondary.opacity(0.12), lineWidth: 1)
    }

    @ViewBuilder
    private func objectView(_ obj: AnimObject, stageSize: CGSize) -> some View {
        let state = store.project.worldState(of: obj, at: store.currentTime)
        let center = CGPoint(x: CGFloat(state.x) * stageSize.width,
                             y: CGFloat(state.y) * stageSize.height)
        let base = min(stageSize.width, stageSize.height) * 0.30
        // 大きさは scaleEffect で横・縦別々に効かせるため、ここは等倍（scale=1）の寸法で描く
        let radius = base / 2
        let selected = store.selectedObjectId == obj.id

        ZStack {
            switch obj.kind {
            case .shape:
                if obj.shape.isPseudo3D {
                    // 立体は3D回転（横回転・縦回転）を奥行き感つきで効かせる
                    shapeView(obj: obj, state: state, radius: radius)
                        .rotation3DEffect(.degrees(state.rotY), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                        .rotation3DEffect(.degrees(state.rotX), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                } else {
                    shapeView(obj: obj, state: state, radius: radius)
                }
            case .text:
                Text(obj.text.isEmpty ? "文字" : obj.text)
                    .font(.system(size: 54, weight: .bold))
                    .foregroundStyle(ShapeGeometry.color(hue: state.hue, sat: state.sat))
                    .lineLimit(1)
            case .group:
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .frame(width: radius * 2.4, height: radius * 2.4)
                    .overlay(
                        Text(obj.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(4),
                        alignment: .topLeading
                    )
            }
            if selected {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .frame(width: radius * 2.3, height: radius * 2.3)
            }
        }
        .scaleEffect(x: CGFloat(state.scaleX), y: CGFloat(state.scaleY))
        .rotationEffect(.degrees(state.rot))
        .position(center)
        .onTapGesture {
            store.selectObject(obj.id)
        }
        .gesture(stageDragGesture(obj: obj, stageSize: stageSize))
    }

    // MARK: - ステージ上ドラッグ（位置の編集）

    private func stageDragGesture(obj: AnimObject, stageSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { v in
                if dragObjectId != obj.id {
                    // ドラッグ開始：対象を選んで、開始時点の状態を記録する
                    store.pause()
                    store.selectObject(obj.id)
                    dragObjectId = obj.id
                    dragStartState = store.editingKeyframe(of: obj)?.state
                    dragStartWorld = store.project.worldState(of: obj, at: store.currentTime)
                    dragAxisLock = nil
                }
                guard let start = dragStartState, let world = dragStartWorld else { return }
                var dx = Double(v.translation.width / stageSize.width)
                var dy = Double(v.translation.height / stageSize.height)
                let flags = NSEvent.modifierFlags
                if flags.contains(.option) {
                    // Option：通常の1/10の速さで動かして微調整する
                    dx *= 0.1
                    dy *= 0.1
                }
                if flags.contains(.shift) {
                    // Shift：移動量の大きい方の軸だけに固定する（パッドと同じ）
                    if dragAxisLock == nil {
                        dragAxisLock = abs(dx) >= abs(dy) ? .horizontal : .vertical
                    }
                    if dragAxisLock == .horizontal { dy = 0 } else { dx = 0 }
                } else {
                    dragAxisLock = nil
                }
                var newX = start.x + dx
                var newY = start.y + dy
                snapGuideX = nil
                snapGuideY = nil
                if flags.contains(.command) {
                    // Command：ステージの中央・端、他の物の中央・端・頂点へ吸着する。
                    // 中央同士が合う候補を優先するので、重ねる時は中央に吸着しやすい。
                    let targets = snapTargets(excluding: obj.id, stageSize: stageSize)
                    let halfW = halfWidthFraction(of: obj, world: world, stageSize: stageSize)
                    let halfH = halfHeightFraction(of: obj, world: world, stageSize: stageSize)
                    if let s = snapAxis(worldCenter: world.x + dx, half: halfW,
                                        targets: targets.x, threshold: 10 / Double(stageSize.width)) {
                        newX += s.delta
                        snapGuideX = s.line
                    }
                    if let s = snapAxis(worldCenter: world.y + dy, half: halfH,
                                        targets: targets.y, threshold: 10 / Double(stageSize.height)) {
                        newY += s.delta
                        snapGuideY = s.line
                    }
                }
                store.updateEditingState {
                    $0.x = min(2.0, max(-1.0, newX))
                    $0.y = min(2.0, max(-1.0, newY))
                }
            }
            .onEnded { _ in
                dragObjectId = nil
                dragStartState = nil
                dragStartWorld = nil
                dragAxisLock = nil
                snapGuideX = nil
                snapGuideY = nil
            }
    }

    /// 吸着先の候補（横の線・縦の線）を集める。ステージの端と中央は常に入る。
    private func snapTargets(excluding excludedId: String, stageSize: CGSize) -> (x: [Double], y: [Double]) {
        var xs: [Double] = [0, 0.5, 1]
        var ys: [Double] = [0, 0.5, 1]
        for other in store.project.objects where other.id != excludedId {
            let w = store.project.worldState(of: other, at: store.currentTime)
            let hw = halfWidthFraction(of: other, world: w, stageSize: stageSize)
            let hh = halfHeightFraction(of: other, world: w, stageSize: stageSize)
            xs += [w.x - hw, w.x, w.x + hw]
            ys += [w.y - hh, w.y, w.y + hh]
            // 多角形と星は、頂点の位置も吸着先にする
            if other.kind == .shape && (other.shape == .polygon || other.shape == .star) {
                for p in vertexFractions(of: other, world: w, stageSize: stageSize) {
                    xs.append(Double(p.x))
                    ys.append(Double(p.y))
                }
            }
        }
        return (xs, ys)
    }

    /// 物の横幅の半分（ステージ横幅に対する割合）。描画寸法からの近似。
    private func halfWidthFraction(of obj: AnimObject, world: AnimState, stageSize: CGSize) -> Double {
        let r = Double(min(stageSize.width, stageSize.height)) * 0.15
        let factor: Double
        switch obj.kind {
        case .shape: factor = 1.0
        case .text: factor = 1.15
        case .group: factor = 1.2
        }
        return r * factor * world.scaleX / Double(stageSize.width)
    }

    /// 物の縦幅の半分（ステージ縦幅に対する割合）。
    private func halfHeightFraction(of obj: AnimObject, world: AnimState, stageSize: CGSize) -> Double {
        let r = Double(min(stageSize.width, stageSize.height)) * 0.15
        let factor: Double
        switch obj.kind {
        case .shape: factor = 1.0
        case .text: factor = 1.15
        case .group: factor = 1.2
        }
        return r * factor * world.scaleY / Double(stageSize.height)
    }

    /// 多角形・星の頂点を、ステージ上の位置（割合）に直す。
    private func vertexFractions(of obj: AnimObject, world: AnimState, stageSize: CGSize) -> [CGPoint] {
        var unit: [CGPoint] = []
        if obj.shape == .polygon {
            unit = ShapeGeometry.polygonPoints(center: .zero, radius: 1, verts: world.verts)
        } else {
            // 星：外側と内側の頂点を交互に（ShapeGeometry.starPath と同じ並び）
            for i in 0..<10 {
                let r: CGFloat = (i % 2 == 0) ? 1 : 0.52
                let a = -CGFloat.pi / 2 + CGFloat(i) * (CGFloat.pi / 5)
                unit.append(CGPoint(x: r * cos(a), y: r * sin(a)))
            }
        }
        let radiusPx = Double(min(stageSize.width, stageSize.height)) * 0.15
        let rotRad = world.rot * .pi / 180
        return unit.map { p in
            let sx = Double(p.x) * radiusPx * world.scaleX
            let sy = Double(p.y) * radiusPx * world.scaleY
            let rx = sx * cos(rotRad) - sy * sin(rotRad)
            let ry = sx * sin(rotRad) + sy * cos(rotRad)
            return CGPoint(x: world.x + rx / Double(stageSize.width),
                           y: world.y + ry / Double(stageSize.height))
        }
    }

    /// 吸着の計算：自分の中央・左右端（上下端）のうち、候補の線に一番近い組み合わせを探す。
    /// 中央（ずらし0）を先に調べるので、中央同士の吸着が優先される。
    private func snapAxis(worldCenter: Double, half: Double,
                          targets: [Double], threshold: Double) -> (delta: Double, line: Double)? {
        var best: (delta: Double, line: Double)? = nil
        for offset in [0.0, -half, half] {
            for t in targets {
                let delta = (t - offset) - worldCenter
                if abs(delta) <= threshold, best == nil || abs(delta) < abs(best!.delta) {
                    best = (delta, t)
                }
            }
        }
        return best
    }

    @ViewBuilder
    private func shapeView(obj: AnimObject, state: AnimState, radius: CGFloat) -> some View {
        let center = CGPoint(x: radius, y: radius)
        ZStack {
            ForEach(Array(ShapeGeometry.shapeParts(kind: obj.shape, center: center, radius: radius,
                                                   verts: state.verts, roundPercent: state.round).enumerated()),
                    id: \.offset) { _, part in
                Path(part.path)
                    .fill(ShapeGeometry.color(hue: state.hue, sat: state.sat, shade: part.shade))
            }
        }
        .frame(width: radius * 2, height: radius * 2)
    }
}

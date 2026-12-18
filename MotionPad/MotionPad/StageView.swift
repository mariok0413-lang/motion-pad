import SwiftUI
import AppKit

/// 中央のステージ。今の時刻の状態で全オブジェクトを描く。
struct StageView: View {
    @EnvironmentObject var store: ProjectStore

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
            }
            .clipped()
        }
        .background(Color(nsColor: .controlBackgroundColor))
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

import SwiftUI
import AppKit
import CoreGraphics

/// 図形のパスを作るユーティリティ。
/// 座標は「y軸が下向き」の画面座標で作る（SwiftUI と書き出し描画で共通）。
enum ShapeGeometry {

    // MARK: - 色

    /// 色味・濃さから基本色を作る。shade は明るさの倍率（立体の面の陰影用）。
    static func color(hue: Double, sat: Double, shade: Double = 1.0) -> Color {
        let brightness = min(1.0, max(0.08, 0.85 * shade))
        return Color(hue: hue / 360.0, saturation: sat / 100.0, brightness: brightness)
    }

    static func cgColor(hue: Double, sat: Double, shade: Double = 1.0) -> CGColor {
        let brightness = min(1.0, max(0.08, 0.85 * shade))
        let ns = NSColor(hue: CGFloat(hue / 360.0), saturation: CGFloat(sat / 100.0),
                         brightness: CGFloat(brightness), alpha: 1.0)
        return ns.cgColor
    }

    // MARK: - 多角形（頂点の数と丸みで変形）

    static func polygonPoints(center: CGPoint, radius: CGFloat, verts: Int) -> [CGPoint] {
        let n = max(3, verts)
        return (0..<n).map { i in
            let angle = -CGFloat.pi / 2 + CGFloat(i) * (2 * CGFloat.pi / CGFloat(n))
            return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }
    }

    /// 角を丸くした多角形のパス。roundPercent は 0〜100。
    static func roundedPolygonPath(points: [CGPoint], roundPercent: Double) -> CGPath {
        let path = CGMutablePath()
        let n = points.count
        guard n >= 3 else { return path }
        if roundPercent <= 0.5 {
            path.move(to: points[0])
            for i in 1..<n { path.addLine(to: points[i]) }
            path.closeSubpath()
            return path
        }
        // 丸みの半径：隣り合う辺の長さの半分を超えないようにする
        var minEdge = CGFloat.greatestFiniteMagnitude
        for i in 0..<n {
            let a = points[i], b = points[(i + 1) % n]
            minEdge = min(minEdge, hypot(b.x - a.x, b.y - a.y))
        }
        // 頂点間距離のおおよそ：半径は points が円周上にある前提で代表値を使う
        let corner = min(minEdge * 0.48, minEdge * CGFloat(roundPercent / 100.0))
        func pointToward(_ from: CGPoint, _ to: CGPoint, distance: CGFloat) -> CGPoint {
            let dx = to.x - from.x, dy = to.y - from.y
            let len = max(hypot(dx, dy), 0.0001)
            return CGPoint(x: from.x + dx / len * distance, y: from.y + dy / len * distance)
        }
        for i in 0..<n {
            let v = points[i]
            let prev = points[(i - 1 + n) % n]
            let next = points[(i + 1) % n]
            let a = pointToward(v, prev, distance: corner)
            let b = pointToward(v, next, distance: corner)
            if i == 0 {
                path.move(to: a)
            } else {
                path.addLine(to: a)
            }
            path.addQuadCurve(to: b, control: v)
        }
        path.closeSubpath()
        return path
    }

    static func polygonPath(center: CGPoint, radius: CGFloat, verts: Int, roundPercent: Double) -> CGPath {
        let pts = polygonPoints(center: center, radius: radius, verts: verts)
        return roundedPolygonPath(points: pts, roundPercent: roundPercent)
    }

    // MARK: - 星

    static func starPath(center: CGPoint, radius: CGFloat, roundPercent: Double) -> CGPath {
        let spikes = 5
        var pts: [CGPoint] = []
        for i in 0..<(spikes * 2) {
            let r = (i % 2 == 0) ? radius : radius * 0.52
            let angle = -CGFloat.pi / 2 + CGFloat(i) * (CGFloat.pi / CGFloat(spikes))
            pts.append(CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle)))
        }
        return roundedPolygonPath(points: pts, roundPercent: roundPercent * 0.45)
    }

    // MARK: - 立体風（面ごとにパスと陰影の倍率を返す）

    /// 立方体： [前面, 上面, 右面]
    static func cubeParts(center: CGPoint, size: CGFloat) -> [(path: CGPath, shade: Double)] {
        let s = size
        let dx = s * 0.36, dy = -s * 0.36
        let fl = CGPoint(x: center.x - s / 2, y: center.y - s / 2)
        let fr = CGPoint(x: center.x + s / 2, y: center.y - s / 2)
        let br = CGPoint(x: center.x + s / 2, y: center.y + s / 2)
        let bl = CGPoint(x: center.x - s / 2, y: center.y + s / 2)
        let flb = CGPoint(x: fl.x + dx, y: fl.y + dy)
        let frb = CGPoint(x: fr.x + dx, y: fr.y + dy)
        let brb = CGPoint(x: br.x + dx, y: br.y + dy)

        func poly(_ pts: [CGPoint]) -> CGPath {
            let p = CGMutablePath()
            p.move(to: pts[0])
            for pt in pts.dropFirst() { p.addLine(to: pt) }
            p.closeSubpath()
            return p
        }
        let front = CGPath(roundedRect: CGRect(x: fl.x, y: fl.y, width: s, height: s),
                           cornerWidth: s * 0.04, cornerHeight: s * 0.04, transform: nil)
        return [
            (path: front, shade: 1.0),
            (path: poly([fl, fr, frb, flb]), shade: 1.22),
            (path: poly([fr, frb, brb, br]), shade: 0.72),
        ]
    }

    /// 球： [本体, ハイライト]
    static func sphereParts(center: CGPoint, radius: CGFloat) -> [(path: CGPath, shade: Double)] {
        let body = CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                            width: radius * 2, height: radius * 2), transform: nil)
        let hlRect = CGRect(x: center.x - radius * 0.52, y: center.y - radius * 0.62,
                            width: radius * 0.72, height: radius * 0.5)
        let highlight = CGPath(ellipseIn: hlRect, transform: nil)
        return [
            (path: body, shade: 0.95),
            (path: highlight, shade: 1.35),
        ]
    }

    /// 円柱： [胴体, 底面, 上面]
    static func cylinderParts(center: CGPoint, size: CGFloat) -> [(path: CGPath, shade: Double)] {
        let w = size
        let h = size * 1.15
        let eh = w * 0.32  // 楕円の高さ
        let top = center.y - h / 2
        let bottom = center.y + h / 2
        let body = CGPath(rect: CGRect(x: center.x - w / 2, y: top + eh / 2, width: w, height: h - eh), transform: nil)
        let bottomEllipse = CGPath(ellipseIn: CGRect(x: center.x - w / 2, y: bottom - eh / 2, width: w, height: eh), transform: nil)
        let topEllipse = CGPath(ellipseIn: CGRect(x: center.x - w / 2, y: top, width: w, height: eh), transform: nil)
        return [
            (path: body, shade: 0.9),
            (path: bottomEllipse, shade: 0.7),
            (path: topEllipse, shade: 1.2),
        ]
    }

    /// 図形全体のパーツ（単色の図形は1要素）。
    static func shapeParts(kind: ShapeKind, center: CGPoint, radius: CGFloat,
                           verts: Int, roundPercent: Double) -> [(path: CGPath, shade: Double)] {
        switch kind {
        case .polygon:
            return [(path: polygonPath(center: center, radius: radius, verts: verts, roundPercent: roundPercent), shade: 1.0)]
        case .star:
            return [(path: starPath(center: center, radius: radius, roundPercent: roundPercent), shade: 1.0)]
        case .cube:
            return cubeParts(center: center, size: radius * 1.7)
        case .sphere:
            return sphereParts(center: center, radius: radius)
        case .cylinder:
            return cylinderParts(center: center, size: radius * 1.55)
        }
    }
}

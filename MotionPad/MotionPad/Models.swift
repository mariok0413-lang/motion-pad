import Foundation

// MARK: - データモデル
//
// JSONのキーは試作スペース（JavaScript版）と同じ英語キーにそろえてある。
// 将来のWindows版でもこのJSONをそのまま読み書きできるように、
// Apple固有の型は使わず、文字列・数値・配列だけで構成する。

/// 1つのキーフレームにおける「状態」。パッドで編集する値の集まり。
struct AnimState: Codable, Equatable {
    var x: Double = 0.5      // ステージ上の横位置 0.0〜1.0（左端〜右端）。画面の外に置けるよう -1.0〜2.0 まで許す
    var y: Double = 0.5      // ステージ上の縦位置 0.0〜1.0（上端〜下端）。範囲は x と同じ
    var scaleX: Double = 1.0 // 横の大きさ 0.2〜3.0
    var scaleY: Double = 1.0 // 縦の大きさ 0.2〜3.0
    var rot: Double = 0.0    // 回転（度） -180〜180
    var rotX: Double = 0.0   // 立体の縦回転（度） -180〜180。前後に傾ける
    var rotY: Double = 0.0   // 立体の横回転（度） -180〜180。左右に回す
    var hue: Double = 200.0  // 色味 0〜360
    var sat: Double = 70.0   // 濃さ 0〜100
    var verts: Int = 4       // 頂点の数 3〜12
    var round: Double = 20.0 // 丸み 0〜100

    static let standard = AnimState()

    /// もう一方の状態へ progress（0〜1）だけ近づけた中間の状態を返す。
    func interpolated(to other: AnimState, progress: Double) -> AnimState {
        func lerp(_ a: Double, _ b: Double) -> Double { a + (b - a) * progress }
        return AnimState(
            x: lerp(x, other.x),
            y: lerp(y, other.y),
            scaleX: lerp(scaleX, other.scaleX),
            scaleY: lerp(scaleY, other.scaleY),
            rot: lerp(rot, other.rot),
            rotX: lerp(rotX, other.rotX),
            rotY: lerp(rotY, other.rotY),
            hue: lerp(hue, other.hue),
            sat: lerp(sat, other.sat),
            verts: Int(lerp(Double(verts), Double(other.verts)).rounded()),
            round: lerp(round, other.round)
        )
    }

    // 保存JSONの読み書き。初期実装では大きさが scale（横縦共通）だったため、
    // 古いファイルは scale を scaleX / scaleY の両方に読み替える。
    private enum CodingKeys: String, CodingKey {
        case x, y, scaleX, scaleY, scale, rot, rotX, rotY, hue, sat, verts, round
    }

    init() {}

    init(x: Double, y: Double, scaleX: Double, scaleY: Double, rot: Double,
         rotX: Double = 0, rotY: Double = 0,
         hue: Double, sat: Double, verts: Int, round: Double) {
        self.x = x; self.y = y
        self.scaleX = scaleX; self.scaleY = scaleY
        self.rot = rot; self.rotX = rotX; self.rotY = rotY
        self.hue = hue; self.sat = sat
        self.verts = verts; self.round = round
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 0.5
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 0.5
        let legacyScale = try c.decodeIfPresent(Double.self, forKey: .scale)
        scaleX = try c.decodeIfPresent(Double.self, forKey: .scaleX) ?? legacyScale ?? 1.0
        scaleY = try c.decodeIfPresent(Double.self, forKey: .scaleY) ?? legacyScale ?? 1.0
        rot = try c.decodeIfPresent(Double.self, forKey: .rot) ?? 0.0
        rotX = try c.decodeIfPresent(Double.self, forKey: .rotX) ?? 0.0
        rotY = try c.decodeIfPresent(Double.self, forKey: .rotY) ?? 0.0
        hue = try c.decodeIfPresent(Double.self, forKey: .hue) ?? 200.0
        sat = try c.decodeIfPresent(Double.self, forKey: .sat) ?? 70.0
        verts = try c.decodeIfPresent(Int.self, forKey: .verts) ?? 4
        round = try c.decodeIfPresent(Double.self, forKey: .round) ?? 20.0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(x, forKey: .x)
        try c.encode(y, forKey: .y)
        try c.encode(scaleX, forKey: .scaleX)
        try c.encode(scaleY, forKey: .scaleY)
        try c.encode(rot, forKey: .rot)
        try c.encode(rotX, forKey: .rotX)
        try c.encode(rotY, forKey: .rotY)
        try c.encode(hue, forKey: .hue)
        try c.encode(sat, forKey: .sat)
        try c.encode(verts, forKey: .verts)
        try c.encode(round, forKey: .round)
    }
}

/// イージングの種類。rawValue がそのままJSONに入る。
enum EasingKind: String, Codable, CaseIterable {
    case linear   // まっすぐ
    case smooth   // ゆっくり入り（イーズイン・アウト）
    case bounce   // 弾む
    case custom   // パッドで曲げたカスタムカーブ

    var label: String {
        switch self {
        case .linear: return "まっすぐ"
        case .smooth: return "ゆっくり入り"
        case .bounce: return "弾む"
        case .custom: return "カスタム"
        }
    }
}

/// キーフレーム1つ分のイージング設定。
/// 「このキーフレームから次のキーフレームへ」の区間に適用される。
/// custom のときは3次ベジェ曲線の制御点（cp1, cp2）でカーブを表す。
/// グラフは 横＝時間の進み（0〜1）、縦＝進み具合（0〜1）。
struct Easing: Codable, Equatable {
    var kind: EasingKind = .smooth
    var cp1x: Double = 0.42
    var cp1y: Double = 0.0
    var cp2x: Double = 0.58
    var cp2y: Double = 1.0

    static let linear = Easing(kind: .linear, cp1x: 0, cp1y: 0, cp2x: 1, cp2y: 1)
    static let smooth = Easing(kind: .smooth, cp1x: 0.42, cp1y: 0, cp2x: 0.58, cp2y: 1)
    static let bounce = Easing(kind: .bounce, cp1x: 0.42, cp1y: 0, cp2x: 0.58, cp2y: 1)

    static func preset(_ kind: EasingKind) -> Easing {
        switch kind {
        case .linear: return .linear
        case .smooth: return .smooth
        case .bounce: return .bounce
        case .custom: return .smooth
        }
    }

    /// 進み具合 u（0〜1）に対して、イージングを適用した値を返す。
    func evaluate(_ u: Double) -> Double {
        let t = min(1, max(0, u))
        switch kind {
        case .linear:
            return t
        case .smooth, .custom:
            return Easing.cubicBezierY(forX: t, x1: cp1x, y1: cp1y, x2: cp2x, y2: cp2y)
        case .bounce:
            return Easing.easeOutBounce(t)
        }
    }

    // 3次ベジェ曲線： x から t を逆算して y を返す（ニュートン法）
    static func cubicBezierY(forX x: Double, x1: Double, y1: Double, x2: Double, y2: Double) -> Double {
        var t = x
        for _ in 0..<8 {
            let bx = bezierComponent(t, a1: x1, a2: x2)
            let diff = bx - x
            if abs(diff) < 1e-6 { break }
            let d = bezierDerivative(t, a1: x1, a2: x2)
            if abs(d) < 1e-6 { break }
            t -= diff / d
            t = min(1, max(0, t))
        }
        return bezierComponent(t, a1: y1, a2: y2)
    }

    private static func bezierComponent(_ t: Double, a1: Double, a2: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * a1 + 3 * u * t * t * a2 + t * t * t
    }

    private static func bezierDerivative(_ t: Double, a1: Double, a2: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * a1 + 6 * u * t * (a2 - a1) + 3 * t * t * (1 - a2)
    }

    static func easeOutBounce(_ x: Double) -> Double {
        let n1 = 7.5625
        let d1 = 2.75
        if x < 1 / d1 {
            return n1 * x * x
        } else if x < 2 / d1 {
            let t = x - 1.5 / d1
            return n1 * t * t + 0.75
        } else if x < 2.5 / d1 {
            let t = x - 2.25 / d1
            return n1 * t * t + 0.9375
        } else {
            let t = x - 2.625 / d1
            return n1 * t * t + 0.984375
        }
    }
}

/// キーフレーム。time は秒。easing は「次のキーフレームまでの区間」の設定。
struct Keyframe: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var time: Double
    var state: AnimState
    var easing: Easing = .smooth
}

enum ObjectKind: String, Codable {
    case shape  // 図形
    case text   // 文字
    case group  // グループ（子をまとめて動かすための透明な箱）
}

enum ShapeKind: String, Codable, CaseIterable {
    case polygon   // 多角形（頂点の数と丸みで変形）
    case star      // 星
    case cube      // 立方体（立体風）
    case sphere    // 球（立体風）
    case cylinder  // 円柱（立体風）

    var label: String {
        switch self {
        case .polygon: return "多角形"
        case .star: return "星"
        case .cube: return "立方体"
        case .sphere: return "球"
        case .cylinder: return "円柱"
        }
    }

    var isPseudo3D: Bool {
        self == .cube || self == .sphere || self == .cylinder
    }
}

/// ステージ上の物（図形・文字・グループ）。
struct AnimObject: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var kind: ObjectKind
    var shape: ShapeKind = .polygon  // kind == .shape のときだけ使う
    var text: String = ""            // kind == .text のときだけ使う
    var parentId: String? = nil      // 親子付けで付けた親
    /// 親子付けした瞬間の「親の状態」。親の変化量を子へ伝える基準になる。
    var parentRef: AnimState? = nil
    var keyframes: [Keyframe] = []   // time の昇順に保つ

    /// 時刻 t における、この物自身の状態（親の影響を含まない）。
    func state(at t: Double) -> AnimState {
        guard let first = keyframes.first else { return .standard }
        if t <= first.time { return first.state }
        guard let last = keyframes.last else { return first.state }
        if t >= last.time { return last.state }
        for i in 0..<(keyframes.count - 1) {
            let a = keyframes[i]
            let b = keyframes[i + 1]
            if t >= a.time && t <= b.time {
                let span = max(b.time - a.time, 0.0001)
                let u = (t - a.time) / span
                return a.state.interpolated(to: b.state, progress: a.easing.evaluate(u))
            }
        }
        return last.state
    }
}

/// プロジェクト全体。保存ファイル（JSON）の最上位。
struct Project: Codable, Equatable {
    var version: Int = 1
    var duration: Double = 4.0
    var objects: [AnimObject] = []

    func object(id: String) -> AnimObject? {
        objects.first { $0.id == id }
    }

    /// 時刻 t における、親の影響まで含めた最終的な状態。
    func worldState(of object: AnimObject, at t: Double, depth: Int = 0) -> AnimState {
        var s = object.state(at: t)
        guard depth < 10,
              let parentId = object.parentId,
              let parent = self.object(id: parentId),
              let ref = object.parentRef else {
            return s
        }
        let pw = worldState(of: parent, at: t, depth: depth + 1)
        s.x += pw.x - ref.x
        s.y += pw.y - ref.y
        if abs(ref.scaleX) > 0.0001 {
            s.scaleX *= pw.scaleX / ref.scaleX
        }
        if abs(ref.scaleY) > 0.0001 {
            s.scaleY *= pw.scaleY / ref.scaleY
        }
        s.rot += pw.rot - ref.rot
        return s
    }

    /// target の先祖をたどって source が含まれていたら true（循環防止用）。
    func isDescendant(_ target: AnimObject, of sourceId: String) -> Bool {
        var current: AnimObject? = target
        var guardCount = 0
        while let obj = current, guardCount < 20 {
            if obj.id == sourceId { return true }
            guard let pid = obj.parentId else { break }
            current = self.object(id: pid)
            guardCount += 1
        }
        return false
    }

    /// 初回起動時に表示するサンプル。
    static func sample() -> Project {
        var shapeState0 = AnimState()
        shapeState0.x = 0.3; shapeState0.y = 0.55; shapeState0.scaleX = 1.0; shapeState0.scaleY = 1.0
        shapeState0.hue = 210; shapeState0.sat = 75; shapeState0.verts = 4; shapeState0.round = 15
        var shapeState1 = AnimState()
        shapeState1.x = 0.68; shapeState1.y = 0.45; shapeState1.scaleX = 1.35; shapeState1.scaleY = 1.35; shapeState1.rot = 90
        shapeState1.hue = 320; shapeState1.sat = 85; shapeState1.verts = 12; shapeState1.round = 100

        var textState0 = AnimState()
        textState0.x = 0.5; textState0.y = 0.82; textState0.scaleX = 0.9; textState0.scaleY = 0.9
        textState0.hue = 20; textState0.sat = 85
        var textState1 = AnimState()
        textState1.x = 0.5; textState1.y = 0.2; textState1.scaleX = 1.1; textState1.scaleY = 1.1
        textState1.hue = 140; textState1.sat = 85

        let shape = AnimObject(
            name: "図形1", kind: .shape, shape: .polygon,
            keyframes: [
                Keyframe(time: 0, state: shapeState0, easing: .smooth),
                Keyframe(time: 4, state: shapeState1, easing: .smooth),
            ]
        )
        let text = AnimObject(
            name: "文字1", kind: .text, text: "うごけ！",
            keyframes: [
                Keyframe(time: 0, state: textState0, easing: .bounce),
                Keyframe(time: 4, state: textState1, easing: .smooth),
            ]
        )
        return Project(version: 1, duration: 4.0, objects: [shape, text])
    }
}

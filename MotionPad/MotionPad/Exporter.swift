import Foundation
import CoreGraphics
import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

enum ExportFormat {
    case mp4
    case gif
}

/// ステージの1フレームを CoreGraphics で描くレンダラー。
/// 画面表示（SwiftUI）とは別に、書き出し専用に同じ見た目を再現する。
/// グループは目安の枠なので、書き出しには含めない。
enum SceneRenderer {
    static func image(project: Project, time: Double, width: Int, height: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        // y軸を下向きにそろえる（画面表示と同じ座標系にする）
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        // 背景（ステージと同じ白）
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let stageSize = CGSize(width: width, height: height)
        for obj in project.objects where obj.kind != .group {
            let state = project.worldState(of: obj, at: time)
            drawObject(obj, state: state, in: ctx, stageSize: stageSize)
        }
        return ctx.makeImage()
    }

    private static func drawObject(_ obj: AnimObject, state: AnimState, in ctx: CGContext, stageSize: CGSize) {
        let center = CGPoint(x: CGFloat(state.x) * stageSize.width,
                             y: CGFloat(state.y) * stageSize.height)
        let base = min(stageSize.width, stageSize.height) * 0.30
        // 大きさは ctx.scaleBy で横・縦別々に効かせるため、ここは等倍（scale=1）の寸法で描く
        let radius = base / 2

        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: CGFloat(state.rot) * .pi / 180)
        ctx.scaleBy(x: CGFloat(state.scaleX), y: CGFloat(state.scaleY))

        switch obj.kind {
        case .shape:
            if obj.shape.isPseudo3D {
                // 画面表示の3D回転の近似：回転角の cos で横・縦につぶす
                ctx.scaleBy(x: CGFloat(cos(state.rotY * .pi / 180)),
                            y: CGFloat(cos(state.rotX * .pi / 180)))
            }
            let parts = ShapeGeometry.shapeParts(kind: obj.shape, center: .zero, radius: radius,
                                                 verts: state.verts, roundPercent: state.round)
            for part in parts {
                ctx.addPath(part.path)
                ctx.setFillColor(ShapeGeometry.cgColor(hue: state.hue, sat: state.sat, shade: part.shade))
                ctx.fillPath()
            }
        case .text:
            let fontSize = min(stageSize.width, stageSize.height) * 0.09
            let text = obj.text.isEmpty ? "文字" : obj.text
            let color = NSColor(hue: CGFloat(state.hue / 360), saturation: CGFloat(state.sat / 100),
                                brightness: 0.85, alpha: 1)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: fontSize),
                .foregroundColor: color,
            ]
            let attributed = NSAttributedString(string: text, attributes: attrs)
            let size = attributed.size()
            let gctx = NSGraphicsContext(cgContext: ctx, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = gctx
            attributed.draw(at: NSPoint(x: -size.width / 2, y: -size.height / 2))
            NSGraphicsContext.restoreGraphicsState()
        case .group:
            break
        }
        ctx.restoreGState()
    }
}

/// MP4 と GIF の書き出し。
enum Exporter {
    static func export(project: Project, format: ExportFormat, to url: URL,
                       completion: @escaping (Bool) -> Void) {
        switch format {
        case .mp4: exportMP4(project: project, to: url, completion: completion)
        case .gif: exportGIF(project: project, to: url, completion: completion)
        }
    }

    // MARK: - MP4（AVFoundation）

    private static func exportMP4(project: Project, to url: URL, completion: @escaping (Bool) -> Void) {
        let width = 960, height = 960
        let fps: Int32 = 30
        let frameCount = max(1, Int(project.duration * Double(fps)))

        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else {
            completion(false)
            return
        }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ]
        )
        guard writer.canAdd(input) else {
            completion(false)
            return
        }
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let queue = DispatchQueue(label: "motionpad.export.mp4")
        var frameIndex: Int32 = 0
        input.requestMediaDataWhenReady(on: queue) {
            while input.isReadyForMoreMediaData {
                if frameIndex >= frameCount {
                    input.markAsFinished()
                    writer.finishWriting {
                        completion(writer.status == .completed)
                    }
                    return
                }
                let time = Double(frameIndex) / Double(fps)
                guard let image = SceneRenderer.image(project: project, time: time, width: width, height: height),
                      let pool = adaptor.pixelBufferPool,
                      let buffer = makePixelBuffer(from: image, pool: pool) else {
                    frameIndex += 1
                    continue
                }
                let pts = CMTime(value: CMTimeValue(frameIndex), timescale: fps)
                adaptor.append(buffer, withPresentationTime: pts)
                frameIndex += 1
            }
        }
    }

    private static func makePixelBuffer(from image: CGImage, pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let pixelBuffer = buffer else { return nil }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard let ctx = CGContext(data: base, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pixelBuffer
    }

    // MARK: - GIF（ImageIO）

    private static func exportGIF(project: Project, to url: URL, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let width = 720, height = 720
            let fps = 20.0
            let frameCount = max(1, Int(project.duration * fps))
            guard let dest = CGImageDestinationCreateWithURL(url as CFURL,
                                                             UTType.gif.identifier as CFString,
                                                             frameCount, nil) else {
                completion(false)
                return
            }
            let fileProps: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
            ]
            CGImageDestinationSetProperties(dest, fileProps as CFDictionary)
            let frameProps: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1.0 / fps],
            ]
            for i in 0..<frameCount {
                let time = Double(i) / fps
                if let image = SceneRenderer.image(project: project, time: time, width: width, height: height) {
                    CGImageDestinationAddImage(dest, image, frameProps as CFDictionary)
                }
            }
            completion(CGImageDestinationFinalize(dest))
        }
    }
}

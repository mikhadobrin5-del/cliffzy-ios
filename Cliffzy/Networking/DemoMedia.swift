#if DEBUG
import AVFoundation
import UIKit

/// Posters and short clips drawn on the device for the demo server, so screenshots and UI tests need
/// neither the network nor anyone's key art. Not part of the App Store build.
enum DemoMedia {
    /// Length of a demo episode: `-CliffzyDemoClip <seconds>`, 20 by default.
    static var clipSeconds: Int {
        let value = UserDefaults.standard.integer(forKey: "CliffzyDemoClip")
        return value > 0 ? value : 20
    }

    private static let palettes: [(UInt32, UInt32)] = [
        (0x8E2B4B, 0x1C0A14), (0x3550A8, 0x0B1230), (0xA8742C, 0x241406), (0x2F8573, 0x082019),
        (0x7440A6, 0x180A2A), (0xA83A3A, 0x260909), (0x4A6B8A, 0x0C151E), (0x8A4A6B, 0x1E0C15),
    ]

    /// 9:16 like the real posters; the second one is wide, to show that no shape breaks a page.
    static func poster(_ index: Int) -> URL? {
        let url = FileManager.default.temporaryDirectory.appending(path: "demo-poster-\(index).jpg")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let size = index == 1 ? CGSize(width: 960, height: 540) : CGSize(width: 540, height: 960)
        guard let data = art(index, size: size).jpegData(compressionQuality: 0.85) else { return nil }
        try? data.write(to: url, options: .atomic)
        return url
    }

    /// A silent clip with the series' art and a bar that moves with time.
    static func clip(_ index: Int, episode: Int) async throws -> URL {
        let seconds = clipSeconds
        let url = FileManager.default.temporaryDirectory.appending(path: "demo-clip-\(index)-\(episode)-\(seconds).mp4")
        if FileManager.default.fileExists(atPath: url.path) { return url }

        let draft = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        let size = CGSize(width: 360, height: 640)
        // Few frames: a build machine without a video encoder takes many seconds for a smooth clip.
        let fps: Int32 = 2
        guard let frame = art(index, size: size, label: "\(episode)").cgImage else { throw APIError.invalidResponse }

        let writer = try AVAssetWriter(outputURL: draft, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? APIError.invalidResponse }
        writer.startSession(atSourceTime: .zero)

        let count = seconds * Int(fps)
        for number in 0..<count {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(4)) }
            guard let pool = adaptor.pixelBufferPool else { throw APIError.invalidResponse }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw APIError.invalidResponse }
            draw(frame, progress: Double(number) / Double(count), size: size, into: buffer)
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(number), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? APIError.invalidResponse }
        try? FileManager.default.moveItem(at: draft, to: url)
        return url
    }

    private static func draw(_ frame: CGImage, progress: Double, size: CGSize, into buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }
        context.draw(frame, in: CGRect(origin: .zero, size: size))
        context.setFillColor(UIColor.white.withAlphaComponent(0.7).cgColor)
        context.fill(CGRect(x: 0, y: size.height * 0.45, width: size.width * progress, height: 3))
    }

    /// Two figures against a glow: enough shape to judge crops and text over a picture.
    private static func art(_ index: Int, size: CGSize, label: String? = nil) -> UIImage {
        let top = UIColor(rgb: palettes[index % palettes.count].0)
        let bottom = UIColor(rgb: palettes[index % palettes.count].1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            if let gradient = CGGradient(colorsSpace: nil, colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1]) {
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            let unit = min(size.width, size.height)
            for (x, height, shade) in [(0.32, 0.30, 0.55), (0.66, 0.36, 0.35)] {
                let head = unit * 0.24
                let center = CGPoint(x: size.width * x, y: size.height * height)
                UIColor.white.withAlphaComponent(shade).setFill()
                UIBezierPath(ovalIn: CGRect(x: center.x - head / 2, y: center.y - head / 2, width: head, height: head * 1.2)).fill()
                UIBezierPath(roundedRect: CGRect(x: center.x - head, y: center.y + head * 0.8, width: head * 2, height: size.height), cornerRadius: head * 0.7).fill()
            }
            if let label {
                let font = UIFont.systemFont(ofSize: unit * 0.16, weight: .heavy)
                (label as NSString).draw(at: CGPoint(x: unit * 0.08, y: size.height * 0.16), withAttributes: [.font: font, .foregroundColor: UIColor.white.withAlphaComponent(0.8)])
            }
        }
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
#endif

// Nimmt das Live-Bild als MP4 auf (640x960, 10 Bilder je Sekunde, ohne Ton). Quer liegende Bilder kommen mit schwarzem Rand hinein.
import AppKit
import AVFoundation

final class Aufnahme {
    static let b = 640, h = 960
    let datei = FileManager.default.temporaryDirectory.appendingPathComponent("NanoVNA-Aufnahme-\(UUID().uuidString).mp4")
    let start = ProcessInfo.processInfo.systemUptime
    var dauer: Double { ProcessInfo.processInfo.systemUptime - start }
    private let schreiber: AVAssetWriter, eingang: AVAssetWriterInput, adapter: AVAssetWriterInputPixelBufferAdaptor
    private let reihe = DispatchQueue(label: "aufnahme", qos: .userInitiated), uhr: DispatchSourceTimer, bild: () -> CGImage?
    private var letzte = CMTime.negativeInfinity

    init(_ bild: @escaping () -> CGImage?) throws {
        self.bild = bild
        schreiber = try AVAssetWriter(outputURL: datei, fileType: .mp4)
        eingang = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Self.b, AVVideoHeightKey: Self.h,
                                                                       AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_000_000]])
        eingang.expectsMediaDataInRealTime = true
        adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: eingang, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Self.b, kCVPixelBufferHeightKey as String: Self.h])
        schreiber.add(eingang)
        uhr = DispatchSource.makeTimerSource(queue: reihe)
        guard schreiber.startWriting() else { throw schreiber.error ?? CocoaError(.fileWriteUnknown) }
        schreiber.startSession(atSourceTime: .zero)
        uhr.schedule(deadline: .now(), repeating: 0.1); uhr.setEventHandler { [weak self] in self?.nimm() }; uhr.resume()
    }
    private func nimm() {
        let t = CMTime(seconds: dauer, preferredTimescale: 600)
        guard t > letzte, eingang.isReadyForMoreMediaData, let c = bild(), let vorrat = adapter.pixelBufferPool else { return }
        var p: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, vorrat, &p); guard let p else { return }
        CVPixelBufferLockBaseAddress(p, []); defer { CVPixelBufferUnlockBaseAddress(p, []) }
        guard let g = CGContext(data: CVPixelBufferGetBaseAddress(p), width: Self.b, height: Self.h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(p), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        g.setFillColor(CGColor(gray: 0, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: Self.b, height: Self.h))
        let f = min(CGFloat(Self.b) / CGFloat(c.width), CGFloat(Self.h) / CGFloat(c.height)), w = CGFloat(c.width) * f, h = CGFloat(c.height) * f
        g.interpolationQuality = f == f.rounded() ? .none : .high
        g.draw(c, in: CGRect(x: (CGFloat(Self.b) - w) / 2, y: (CGFloat(Self.h) - h) / 2, width: w, height: h))
        if adapter.append(p, withPresentationTime: t) { letzte = t }
    }
    /// Schließt das Video ab und legt es in den Ordner. Wartet, bis es fertig ist.
    func fertig(_ o: Bildordner) throws -> URL {
        reihe.sync { uhr.cancel(); nimm(); eingang.markAsFinished(); schreiber.endSession(atSourceTime: CMTime(seconds: dauer, preferredTimescale: 600)) }
        let s = DispatchSemaphore(value: 0); schreiber.finishWriting { s.signal() }
        guard s.wait(timeout: .now() + 15) == .success, schreiber.status == .completed else { throw schreiber.error ?? CocoaError(.fileWriteUnknown) }
        return try o.uebernimm(datei)
    }
}

func videoVorschau(_ u: URL, bei t: Double = 0) -> CGImage? {
    let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.appliesPreferredTrackTransform = true
    g.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600); g.requestedTimeToleranceAfter = g.requestedTimeToleranceBefore
    return try? g.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil)
}

import Foundation
import JavaScriptCore
import CoreGraphics

// MARK: - Panel detector (JavaScriptCore)
//
// Guided View's panel geometry comes from the web reader's own
// detector — src/shared/panels.js + rowcut.js + fixes.js +
// profiles.js, bundled verbatim by ios/tools/gen-panel-detector.mjs
// into PanelDetectorJS.swift and run here in JavaScriptCore. There
// is no second, native detector: the numbers the native reader
// walks are the numbers the web detector produces, including the
// per-series profiles and Noah's hand corrections (fixedDet).
//
// Detection input matches the web's detectFrom: the page rendered
// small (long side 800, DETECT_SIDE in reader.js) as RGBA pixels.
// All JS work runs on a private serial queue; the context is
// created lazily and kept for the process.

final class KHPanelDetector {
    static let shared = KHPanelDetector()

    private let queue = DispatchQueue(label: "com.kody.comics.panels")
    private var context: JSContext?
    private var loadFailed = false

    private func api() -> JSValue? {
        if let context {
            return context.objectForKeyedSubscript("KHPanelAPI")
        }
        guard !loadFailed, !KHPanelScript.js.isEmpty else { return nil }
        let ctx = JSContext()
        ctx?.exceptionHandler = { _, _ in }
        ctx?.evaluateScript(KHPanelScript.js)
        if let api = ctx?.objectForKeyedSubscript("KHPanelAPI"),
           !api.isUndefined, !api.isNull {
            context = ctx
            return api
        }
        loadFailed = true
        return nil
    }

    /// DETECTOR_VERSION from the bundled panels.js.
    var version: Int {
        queue.sync { Int(api()?.objectForKeyedSubscript("version")?.toInt32() ?? 0) }
    }

    /// detectorKey(profileFor(...)): "36" for the default profile,
    /// "36:<profile>.<v>" for a matched per-series profile. This
    /// is the key the /api/panels POST carries, exactly as the
    /// web's flush sends it.
    func detectKey(title: String, path: String) -> String {
        queue.sync {
            let api = api()
            return api?.objectForKeyedSubscript("detectKey")
                ?.call(withArguments: [title, path])?.toString()
                ?? "\(api?.objectForKeyedSubscript("version")?.toInt32() ?? 0)"
        }
    }

    /// fixedDet for one page (1-based) over the book's corrections
    /// (the /api/meta `fixes` payload, as a JSON string). Nil when
    /// the page has no correction.
    func fixedSteps(fixesJSON: String?, page: Int) -> KHPageSteps? {
        guard let fixesJSON, !fixesJSON.isEmpty else { return nil }
        return queue.sync {
            guard let out = api()?.objectForKeyedSubscript("fixed")
                ?.call(withArguments: [fixesJSON, page])?.toString(),
                  !out.isEmpty,
                  let data = out.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { return nil }
            return khParsePageSteps(obj)
        }
    }

    /// The cover step (page 1): the whole page, fallback "cover".
    func coverSteps() -> KHPageSteps? {
        queue.sync {
            guard let out = api()?.objectForKeyedSubscript("cover")
                ?.call(withArguments: [])?.toString(),
                  let data = out.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { return nil }
            return khParsePageSteps(obj)
        }
    }

    /// Run the detector over a rendered page. The image is drawn
    /// onto an opaque white bitmap (pdf.js's default page
    /// background) at the web's detection size — long side 800 —
    /// and handed over as base64 RGBA. Completion runs on the
    /// detector queue; hop to main before touching UI.
    func detect(image: CGImage, title: String, path: String,
                completion: @escaping (KHPageSteps?) -> Void) {
        queue.async {
            guard let api = self.api(),
                  let rgba = Self.rgbaBytes(image),
                  let out = api.objectForKeyedSubscript("detect")
                    ?.call(withArguments: [rgba.base64, rgba.width, rgba.height, title, path])
                    ?.toString(),
                  let data = out.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else {
                completion(nil)
                return
            }
            completion(khParsePageSteps(obj))
        }
    }

    /// Downscale to the web's DETECT_SIDE (800px long side, canvas
    /// drawImage with high smoothing) and read back RGBA bytes.
    private static func rgbaBytes(_ image: CGImage)
        -> (base64: String, width: Int, height: Int)? {
        let detectSide = 800.0
        let srcW = Double(image.width), srcH = Double(image.height)
        let k = detectSide / max(srcW, srcH)
        let w = max(1, Int((srcW * k).rounded()))
        let h = max(1, Int((srcH * k).rounded()))
        let bytesPerRow = w * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * h)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // The detector expects unpremultiplied RGBA (canvas
        // ImageData). Page art is opaque (white-filled above), so
        // premultiplication is a no-op for real pages; unpremultiply
        // anyway for correctness on any translucent pixel.
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let a = bytes[i + 3]
            if a > 0, a < 255 {
                let f = 255.0 / Double(a)
                bytes[i] = UInt8(min(255, Double(bytes[i]) * f))
                bytes[i + 1] = UInt8(min(255, Double(bytes[i + 1]) * f))
                bytes[i + 2] = UInt8(min(255, Double(bytes[i + 2]) * f))
            }
        }
        return (Data(bytes).base64EncodedString(), w, h)
    }
}

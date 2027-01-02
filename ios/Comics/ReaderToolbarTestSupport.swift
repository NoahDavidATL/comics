import UIKit
import PDFKit

#if DEBUG && targetEnvironment(simulator)
/// Simulator screenshots only: shows the real native reader with a
/// generated comic at the open Duo landscape size (1024x720) or the
/// closed Duo size. Launch:
///   -ComicsReaderToolbarTest <report path> [-ComicsReaderTestClosed] [-ComicsReaderTestCurl]
///   [-ComicsReaderTestMenu] [-ComicsReaderTestMidCurl]
final class KHReaderToolbarTestHost: UIViewController {
    private let reader: OfflineComicReaderViewController
    private let target: CGSize
    private let reportPath: String?

    init(closed: Bool, curl: Bool, menu: Bool, reportPath: String?) {
        target = closed ? CGSize(width: 466, height: 678) : CGSize(width: 1024, height: 720)
        self.reportPath = reportPath
        let url = KHReaderToolbarTestHost.makeComic()
        let entry = OfflineComicStore.Entry(
            path: khComicsRoot + "Marvel/Marvel 1602 (2003)/Marvel 1602 (2003) #1.pdf",
            title: "Marvel 1602 (2003) #1", size: 0, savedAt: 0, contentType: "application/pdf",
            rev: "", id: "", series: "Marvel 1602 (2003)", seriesDir: "", issueNum: "1",
            coverUrl: "", smart: false, pages: 12)
        reader = OfflineComicReaderViewController(entry: entry, fileURL: url)
        reader.debugKeepsOptionsMenuOpen = menu
        UserDefaults.standard.set(curl ? "curl" : "slide", forKey: khReaderPageTurnKey)
        UserDefaults.standard.set("page", forKey: "kh.readerMode.comic")
        UserDefaults.standard.set(false, forKey: "kh.readerFill")
        UserDefaults.standard.set(true, forKey: "kh.readerDuo")
        UserDefaults.standard.set(1, forKey: "offlineReaderPage:" + OfflineComicStore.key(for: entry.path))
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        addChild(reader)
        view.addSubview(reader.view)
        reader.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let scale = min(view.bounds.width / target.width, view.bounds.height / target.height)
        reader.view.transform = .identity
        reader.view.bounds = CGRect(origin: .zero, size: target)
        reader.view.transform = CGAffineTransform(scaleX: scale, y: scale)
        reader.view.center = CGPoint(x: target.width * scale / 2, y: target.height * scale / 2)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in self?.writeReport() }
        if ProcessInfo.processInfo.arguments.contains("-ComicsReaderTestMidCurl") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                self?.reader.debugCurlTurnSlowly()
            }
        }
    }

    private func writeReport() {
        guard let reportPath else { return }
        reader.view.layoutIfNeeded()
        var out: [String: [Double]] = [:]
        func put(_ key: String, _ v: UIView?) {
            guard let v else { return }
            let f = v.convert(v.bounds, to: reader.view)
            out[key] = [Double(f.minX), Double(f.minY), Double(f.width), Double(f.height)]
        }
        func find(_ id: String, in root: UIView) -> UIView? {
            if root.accessibilityIdentifier == id { return root }
            for sub in root.subviews { if let hit = find(id, in: sub) { return hit } }
            return nil
        }
        func findLabel(_ text: String, in root: UIView) -> UIView? {
            if let b = root as? UIButton, b.configuration?.title == text || b.title(for: .normal) == text { return b }
            for sub in root.subviews { if let hit = findLabel(text, in: sub) { return hit } }
            return nil
        }
        out["reader"] = [0, 0, Double(reader.view.bounds.width), Double(reader.view.bounds.height)]
        put("share", find("reader.share", in: reader.view))
        put("options", find("reader.pageOptions", in: reader.view))
        put("menu", find("reader.pageOptionsMenu", in: reader.view).flatMap { $0.isHidden ? nil : $0.subviews.first })
        put("library", findLabel("Library", in: reader.view))
        put("guided", findLabel("Guided View", in: reader.view) ?? findLabel("Full Page", in: reader.view))
        put("fill", findLabel("Fill Screen", in: reader.view).flatMap { $0.isHidden ? nil : $0 })
        if let data = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: reportPath), options: .atomic)
        }
    }

    /// A 12-page comic drawn with big page numbers.
    static func makeComic() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cb204-reader-test.pdf")
        let size = CGSize(width: 420, height: 646)
        let colors: [UIColor] = [.systemIndigo, .systemTeal, .systemOrange, .systemPink, .systemGreen, .systemBlue]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size))
        try? renderer.writePDF(to: url) { ctx in
            for i in 0..<12 {
                ctx.beginPage()
                colors[i % colors.count].withAlphaComponent(0.85).setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                UIColor.white.setFill()
                ctx.fill(CGRect(x: 24, y: 24, width: size.width - 48, height: size.height - 48))
                let text = i == 0 ? "Cover" : "Page \(i + 1)"
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 64),
                    .foregroundColor: colors[i % colors.count],
                ]
                let s = (text as NSString).size(withAttributes: attrs)
                (text as NSString).draw(at: CGPoint(x: (size.width - s.width) / 2, y: (size.height - s.height) / 2), withAttributes: attrs)
            }
        }
        return url
    }
}

final class KHReaderToolbarTestWindow {
    static var window: UIWindow?
    static func installIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-ComicsReaderToolbarTest") else { return }
        let report = i + 1 < args.count ? args[i + 1] : nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            let host = KHReaderToolbarTestHost(
                closed: args.contains("-ComicsReaderTestClosed"),
                curl: args.contains("-ComicsReaderTestCurl"),
                menu: args.contains("-ComicsReaderTestMenu"),
                reportPath: report)
            let w = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: UIScreen.main.bounds)
            w.rootViewController = host
            w.windowLevel = .alert + 1
            w.makeKeyAndVisible()
            window = w
        }
    }
}
#endif


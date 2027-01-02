import SwiftUI
import UIKit

// One action icon set shared with the web (home.js ACTION_ICONS).
// Menus must use Image: SwiftUI context menus drop arbitrary KHFAIcon views.
enum KHActionIcon: String {
    case read, markRead, markUnread, add, saved, download, downloaded, details, rate, like, dislike, love, remove, cancel, follow, sort, coverFlow, edit, waiting, failed, share, previous, next, fill, spread, saveImage, smartDownloads, more

    var glyph: KHFAIconDef {
        switch self {
        case .read: return KHFA.book
        case .markRead: return KHFA.check
        case .markUnread: return KHFA.undo
        case .add: return KHFA.plus
        case .saved: return KHFA.check
        case .download: return KHFA.arrowDown
        case .downloaded: return KHFA.check
        case .details: return KHFA.info
        case .rate: return KHFA.thumbsUp
        case .like: return KHFA.thumbsUp
        case .dislike: return KHFA.thumbsDown
        case .love: return KHFA.fire
        case .remove: return KHFA.trash
        case .cancel: return KHFA.xmark
        case .follow: return KHFA.bell
        case .sort: return KHFA.sort
        case .coverFlow: return KHFA.coverFlow
        case .edit: return KHFA.pencil
        case .waiting: return KHFA.clock
        case .failed: return KHFA.alert
        case .share: return KHFA.share
        case .previous: return KHFA.previous
        case .next: return KHFA.next
        case .fill: return KHFA.fill
        case .spread: return KHFA.spread
        case .saveImage: return KHFA.saveImage
        case .smartDownloads: return KHFA.gear
        case .more: return KHFA.ellipsisVertical
        }
    }

    static func myList(_ saved: Bool) -> KHActionIcon { saved ? .saved : .add }
    static func mark(_ done: Bool) -> KHActionIcon { done ? .markUnread : .markRead }

    @MainActor private static var cache: [String: UIImage] = [:]

    @MainActor func uiImage(size: CGFloat = 22, ring: Bool = false) -> UIImage {
        let key = "\(rawValue)-\(size)-\(ring)"
        if let cached = Self.cache[key] { return cached }
        let def = glyph
        let inner = ring ? size * 0.62 : size
        let scale = inner / CGFloat(max(def.viewW, def.viewH))
        // Match the web rings, whose square SVG boxes preserve the glyph's aspect ratio.
        let rect = CGRect(x: (size - CGFloat(def.viewW) * scale) / 2,
                          y: (size - CGFloat(def.viewH) * scale) / 2,
                          width: CGFloat(def.viewW) * scale,
                          height: CGFloat(def.viewH) * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 3
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            cg.setStrokeColor(UIColor.black.cgColor)
            if ring {
                cg.setLineWidth(1.5)
                cg.strokeEllipse(in: CGRect(x: 1, y: 1, width: size - 2, height: size - 2))
            }
            cg.addPath(khFAPath(def, in: rect).cgPath)
            if def.stroke {
                cg.setLineWidth(CGFloat(def.strokeWidth) * scale)
                cg.setLineCap(.round)
                cg.setLineJoin(.round)
                cg.strokePath()
            } else {
                cg.fillPath()
            }
        }.withRenderingMode(.alwaysTemplate)
        Self.cache[key] = image
        return image
    }
}

// Return the actual SwiftUI Label for menus so UIKit can extract its image.
@MainActor
func KHMenuLabel(_ title: String, _ icon: KHActionIcon) -> Label<Text, Image> {
    Label {
        Text(title)
    } icon: {
        Image(uiImage: icon.uiImage(size: 26, ring: true))
    }
}

struct KHActionLabel: View {
    let title: String
    let icon: KHActionIcon

    init(_ title: String, _ icon: KHActionIcon) {
        self.title = title
        self.icon = icon
    }

    var body: some View {
        HStack(spacing: 6) {
            KHFAIcon(def: icon.glyph, height: 14)
                .accessibilityHidden(true)
            Text(title)
        }
    }
}

@MainActor
enum KHRatingImage {
    static func make(_ icon: KHActionIcon, selected: Bool) -> UIImage {
        let image = icon.uiImage(size: 30, ring: true)
        guard selected else { return image }
        let green = UIColor(red: 52 / 255, green: 199 / 255, blue: 89 / 255, alpha: 1)
        return image.withTintColor(green, renderingMode: .alwaysOriginal)
    }
}

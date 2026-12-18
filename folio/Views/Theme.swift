import SwiftUI
import AppKit

enum Theme {
    // MARK: - Adaptive colours (work in both light and dark mode)

    /// Warm cream in light mode, dark charcoal in dark mode
    static let background = Color(NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
            : NSColor(red: 0.968, green: 0.961, blue: 0.950, alpha: 1)
    })

    /// Slightly warmer/darker panel (sidebar, gallery)
    static let panel = Color(NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.15, green: 0.15, blue: 0.16, alpha: 1)
            : NSColor(red: 0.922, green: 0.914, blue: 0.902, alpha: 1)
    })

    /// Card background for photo thumbnails
    static let card = Color(NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.20, green: 0.20, blue: 0.21, alpha: 1)
            : NSColor.white
    })

    /// Soft chip/tag pill background
    static let chipBg = Color(NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.31, green: 0.56, blue: 0.95, alpha: 0.25)
            : NSColor(red: 0.31, green: 0.56, blue: 0.95, alpha: 0.13)
    })

    /// Muted blue accent — same in both modes
    static let accent = Color(red: 0.31, green: 0.56, blue: 0.95)

    static let hairline = Color(nsColor: .separatorColor)
    static let selection = Color.accentColor
    static let brandGround = Color(red: 0.99, green: 0.94, blue: 0.85)
    static let photoTint = Color(nsColor: .systemTeal)
    static let composeTint = Color.blue
    static let scanTint = Color(nsColor: .systemPurple)
    static let libraryTint = Color.orange
    static let curateTint = Color.green
    static let shadow = Color.black.opacity(0.06)

    enum Settings {
        static let heading = Font.body.weight(.semibold)
        static let hint = Font.callout
        static let cardInset: CGFloat = 14
        static let radius: CGFloat = 10
        static let numberWidth: CGFloat = 70
        static let labelWidth: CGFloat = 108
        static let width: CGFloat = 760
        static let height: CGFloat = 580
    }

    enum Layout {
        static let small: CGFloat = 6
        static let gap: CGFloat = 12
        static let inset: CGFloat = 20
        static let radius: CGFloat = 14
        static let actionHeight: CGFloat = 104
        static let actionWidth: CGFloat = 724
        static let brandGap: CGFloat = 44
        static let brandSize: CGFloat = 56
        static let symbolSize: CGFloat = 28
        static let iconBox: CGFloat = 46
        static let mergeWidth: CGFloat = 480
        static let mergeHeight: CGFloat = 460
        static let dateWidth: CGFloat = 100
        static let ocrThumbnailSize: Double = 200
        static let ocrThumbnailRange: ClosedRange<Double> = 80...240

        static func thumbnailSize(preference: Double, adjustment: Double?) -> Double {
            let size = adjustment ?? preference
            guard size.isFinite else { return ocrThumbnailSize }
            return min(ocrThumbnailRange.upperBound, max(ocrThumbnailRange.lowerBound, size))
        }

        static let zoomWidth: CGFloat = 112
        static let statusHeight: CGFloat = 74
    }
}

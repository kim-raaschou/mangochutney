import AppKit

/// A short mark on a window's card in the overview and the switcher, in the card's upper left corner.
/// Port extension: chutney_fullscreen_tag, a window's F tag ("F3").
@MainActor
enum CardMark {
    static let name = "mark"
    static let font = NSFont.systemFont(ofSize: 12, weight: .bold)
    static let inset: CGFloat = 8

    static func layer() -> CATextLayer {
        let l = CATextLayer()
        l.name = name
        l.font = font
        l.fontSize = font.pointSize
        l.foregroundColor = NSColor.white.cgColor
        l.backgroundColor = NSColor(calibratedWhite: 0, alpha: 0.78).cgColor
        l.cornerRadius = 5
        l.alignmentMode = .center
        l.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        return l
    }

    /// The mark's text and place on a card of `bounds`; hidden with no mark or on a card too small for it.
    static func set(_ l: CALayer, _ mark: String?, in bounds: CGRect) {
        guard let l = l as? CATextLayer else { return }
        let t = ((mark ?? "") as NSString).size(withAttributes: [.font: font])
        let size = CGSize(width: ceil(t.width) + 10, height: ceil(t.height) + 2)
        l.string = mark
        l.frame = CGRect(x: inset, y: inset, width: size.width, height: size.height)
        l.isHidden = mark == nil || size.width + 2 * inset > bounds.width || size.height + 2 * inset > bounds.height
    }
}

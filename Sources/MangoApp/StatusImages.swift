import AppKit
import SwiftUI
import Mango
import Port

/// The status item's pictures: the logo, the tags, the keymode and the layout.
extension AppDelegate {
    private static var logos: [Bool: NSImage] = [:]

    static func logo(mono: Bool) -> NSImage? {
        if let img = logos[mono] { return img }
        guard let img = loadLogo(mono: mono) else { return nil }
        logos[mono] = img
        return img
    }

    private static func loadLogo(mono: Bool) -> NSImage? {
        var url = Bundle.main.url(forResource: "mango", withExtension: "svg")
        if url == nil {
            var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
            for _ in 0..<6 {
                let c = dir.appendingPathComponent("Resources/mango.svg")
                if FileManager.default.fileExists(atPath: c.path) { url = c; break }
                dir = dir.deletingLastPathComponent()
            }
        }
        guard let url, let img = NSImage(contentsOf: url) else { return nil }
        img.size = NSSize(width: 16, height: 16)
        guard mono else { return img }
        let shape = tinted(img, .labelColor)
        shape.accessibilityDescription = "mango"
        return shape
    }

    /// Drawn once each: a new image every refresh costs the status item a fresh symbol lookup when it draws.
    private static var tagImages: [String: NSImage] = [:]

    static func tagImage(_ t: MenuBarTag, style: String, dim: Bool = false) -> NSImage? {
        let key = "\(t.number)|\(t.active)|\(t.overlap)|\(style)|\(dim)"
        if let img = tagImages[key] { return img }
        let shape = style == "circle" ? "circle" : "square"
        let name = (t.number == 0 ? "star" : "\(t.number)") + ".\(shape)" + (t.active ? ".fill" : "")
        let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: "tag \(t.number)")?
            .withSymbolConfiguration(cfg) else { return nil }
        img.isTemplate = true
        let out = t.overlap ? tinted(img, overlapColor.withAlphaComponent(dim ? 0.6 : 1)) : dim ? tinted(img, .secondaryLabelColor) : img
        tagImages[key] = out
        return out
    }

    static let overlapColor = NSColor.systemOrange   // Port extension: chutney_overlap_warning

    static func tinted(_ symbol: NSImage, _ color: NSColor) -> NSImage {
        let img = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        img.accessibilityDescription = symbol.accessibilityDescription
        return img
    }

    static let separatorImage = NSImage(size: NSSize(width: 2, height: 14), flipped: false) { rect in
        NSColor.labelColor.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: CGRect(x: 0.25, y: 0, width: 1.5, height: rect.height), xRadius: 0.75, yRadius: 0.75).fill()
        return true
    }

    static func modeImage(_ mode: String, style: String, active: Bool) -> NSImage? {
        guard let c = (active ? mode.lowercased().first : "m"), c.isLetter, c.isASCII else { return nil }
        let shape = style == "circle" ? "circle" : "square"
        let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let img = NSImage(systemSymbolName: "\(c).\(shape)" + (active ? ".fill" : ""), accessibilityDescription: "\(mode) mode")?
            .withSymbolConfiguration(cfg)
        img?.isTemplate = true
        return img
    }

    static func layoutImage(_ kind: LayoutKind, dim: Bool = false) -> NSImage {
        let size = NSSize(width: 18, height: 12)
        let frames = LayoutIcon.frames(kind, in: CGRect(origin: .zero, size: size))
        func half(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }
        let img = NSImage(size: size, flipped: true) { _ in
            for (r, alpha) in frames {
                let x = half(r.minX + 0.5), y = half(r.minY + 0.5)
                let sharp = CGRect(x: x, y: y, width: half(r.maxX - 0.5) - x, height: half(r.maxY - 0.5) - y)
                guard sharp.width > 0, sharp.height > 0 else { continue }
                (dim ? NSColor.secondaryLabelColor : NSColor.labelColor).withAlphaComponent(max(alpha, 0.5)).setFill()
                NSBezierPath(roundedRect: sharp, xRadius: 1, yRadius: 1).fill()
            }
            return true
        }
        img.accessibilityDescription = "layout \(kind.name)"
        return img
    }
}

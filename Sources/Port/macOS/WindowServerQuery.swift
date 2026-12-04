import CoreGraphics
import Foundation
import MangoPrivate

/// The window server's lists of windows, asked for on the main thread only. Asked on another thread while
/// the main thread commits its own windows, the two hold each other till the window server gives up, half
/// a second; a thread that is not the main one asks here and waits for the main thread's answer.
enum WindowServerQuery {
    /// `CGWindowListCopyWindowInfo`.
    static func windowInfo(_ option: CGWindowListOption, _ id: CGWindowID = kCGNullWindowID) -> [[String: Any]] {
        onMain { (CGWindowListCopyWindowInfo(option, id) as? [[String: Any]]) ?? [] }
    }

    /// The window server's window ids, without their descriptions.
    static func allWindowIDs() -> [CGWindowID] { onMain { ids(mango_WindowListCreate()) } }

    /// The ids of the windows on screen, front to back.
    static func onScreenOrder() -> [CGWindowID] { onMain { ids(mango_WindowListCreateOnScreen()) } }

    private static func ids(_ list: CFArray?) -> [CGWindowID] {
        guard let list else { return [] }
        return (0..<CFArrayGetCount(list)).map {
            CGWindowID(truncatingIfNeeded: UInt(bitPattern: CFArrayGetValueAtIndex(list, $0)))
        }
    }

    private static func onMain<T>(_ ask: () -> T) -> T {
        Thread.isMainThread ? ask() : DispatchQueue.main.sync(execute: ask)
    }
}

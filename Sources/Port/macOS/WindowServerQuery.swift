import CoreGraphics
import Foundation
import QuartzCore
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
        if Thread.isMainThread { return counted(ask) }
        return DispatchQueue.main.sync {
            let before = MainActivity.begin("a window list for another thread")
            defer { MainActivity.end(before) }
            return counted(ask)
        }
    }

    private static func counted<T>(_ ask: () -> T) -> T {
        guard MainActivity.watched else { return ask() }
        let start = CACurrentMediaTime()
        defer { count(CACurrentMediaTime() - start) }
        return ask()
    }

    // What the lists cost the main thread, for the watchdog's summary.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var asked = 0
    nonisolated(unsafe) private static var total = 0.0
    nonisolated(unsafe) private static var longest = 0.0

    private static func count(_ seconds: Double) {
        lock.lock()
        asked += 1
        total += seconds
        longest = max(longest, seconds)
        lock.unlock()
    }

    /// The count since it was last taken: how many, their time on the main thread in all and the longest, in ms.
    static func takeCount() -> (asked: Int, totalMs: Double, longestMs: Double) {
        lock.lock(); defer { asked = 0; total = 0; longest = 0; lock.unlock() }
        return (asked, total * 1000, longest * 1000)
    }
}

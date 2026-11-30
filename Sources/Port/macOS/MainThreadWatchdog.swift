import Foundation
import QuartzCore
import Mango

/// Watches that the main thread answers. While it stands still, its call stack is read every tick; at
/// `reportAfter` the stacks so far are logged with what it was doing and what the other threads calling
/// the window server or an app are in. Every ten minutes the blocks are counted by where they stood.
public final class MainThreadWatchdog: @unchecked Sendable {
    private let queue = DispatchQueue(label: "mango.watchdog", qos: .utility)
    private var timer: DispatchSourceTimer?
    private let lock = NSLock()
    private var pingSent: CFTimeInterval?
    private var mainThread: thread_t = 0
    private let stacks = ThreadStacks()

    /// The block being watched: the main thread's stacks, by how long it had stood still, and whether it is reported.
    private var captures: [(ms: Int, stack: ThreadStacks.Stack)] = []
    private var reported = false

    /// The blocks since the last summary, by where the main thread stood.
    private var causes: [String: Int] = [:]
    private var blocks = 0
    private var longestMs = 0.0
    private var summarized = CACurrentMediaTime()

    static let reportAfter = 0.3
    static let summaryEvery = 600.0

    public init() {}

    public func start(interval: TimeInterval = 0.1) {
        MainActivity.watched = true
        DispatchQueue.main.async { [self] in
            lock.lock()
            mainThread = mach_thread_self()
            lock.unlock()
        }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(10))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    public func stop() { timer?.cancel(); timer = nil }

    private func tick() {
        let now = CACurrentMediaTime()
        lock.lock()
        let main = mainThread
        guard let sent = pingSent else {
            pingSent = now
            let summary = now - summarized > Self.summaryEvery ? takeSummary(now) : nil
            lock.unlock()
            if let summary { wlrLog(.info, summary) }
            DispatchQueue.main.async { [weak self] in self?.answered() }
            return
        }
        let blocked = now - sent
        let done = reported
        lock.unlock()
        guard main != 0, !done else { return }
        let stack = stacks.capture(main, named: "main")
        let activity = MainActivity.current
        lock.lock()
        // the main thread answered while its stack was read: no block is left to report
        guard pingSent == sent else { lock.unlock(); return }
        captures.append((Int(blocked * 1000), stack))
        let report = blocked >= Self.reportAfter
        if report { reported = true }
        let seen = captures
        lock.unlock()
        if report { self.report(seen, activity: activity, others: stacks.captureOthers(except: main).filter(stacks.isCallingOut)) }
    }

    /// The main thread ran the ping: the block, if there was one, is over.
    private func answered() {
        lock.lock()
        let ms = ((CACurrentMediaTime()) - (pingSent ?? CACurrentMediaTime())) * 1000
        let wasReported = reported
        pingSent = nil
        captures.removeAll()
        reported = false
        if wasReported { longestMs = max(longestMs, ms) }
        lock.unlock()
        if wasReported { wlrLog(.info, String(format: "main thread: the block lasted %.0f ms", ms)) }
    }

    private func report(_ seen: [(ms: Int, stack: ThreadStacks.Stack)], activity: String, others: [ThreadStacks.Stack]) {
        guard let last = seen.last else { return }
        let cause = stacks.cause(last.stack)
        lock.lock()
        blocks += 1
        causes[cause, default: 0] += 1
        lock.unlock()
        var lines = ["main thread: blocked for \(last.ms) ms" + (activity.isEmpty ? "" : " in \(activity)") + ", at \(cause)"]
        // the same stack at several ticks is written once
        var runs: [(ms: [Int], line: String)] = []
        for (ms, stack) in seen {
            let line = stacks.line(stack)
            if runs.last?.line == line { runs[runs.count - 1].ms.append(ms) } else { runs.append(([ms], line)) }
        }
        for run in runs { lines.append("  at \(run.ms.map(String.init).joined(separator: ", ")) ms: \(run.line)") }
        for other in others { lines.append("  meanwhile \(other.thread): \(stacks.line(other))") }
        wlrLog(.info, lines.joined(separator: "\n"))
    }

    /// The count since the last one, and a new one: the blocks by where the main thread stood, and what the
    /// window lists cost it. Called with the lock held.
    private func takeSummary(_ now: CFTimeInterval) -> String? {
        defer { summarized = now; blocks = 0; longestMs = 0; causes.removeAll() }
        let lists = WindowServerQuery.takeCount()
        guard blocks > 0 || lists.asked > 0 else { return nil }
        let minutes = Int(Self.summaryEvery / 60)
        var line = "main thread: \(blocks) block(s) over \(Int(Self.reportAfter * 1000)) ms in the last \(minutes) min"
        if blocks > 0 {
            let top = causes.sorted { $0.value > $1.value }.prefix(5).map { "\($0.value)× \($0.key)" }.joined(separator: "; ")
            line += String(format: ", the longest %.0f ms: %@", longestMs, top)
        }
        return line + String(format: "; %d window list(s), %.0f ms on the main thread in all, the longest %.1f ms",
                             lists.asked, lists.totalMs, lists.longestMs)
    }
}

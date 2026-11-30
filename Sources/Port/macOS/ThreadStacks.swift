import Darwin
import Foundation

/// What the main thread is doing, named where its work comes in (a key, an app's event, a frame). The
/// watchdog reads it when the main thread stands still; while no watchdog runs, nothing is named.
enum MainActivity {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var name = ""
    /// Set once, by the watchdog as it starts.
    nonisolated(unsafe) static var watched = false

    static var current: String {
        lock.lock(); defer { lock.unlock() }
        return name
    }

    /// Names the work till `end` is given what this returned (the work it came in on top of).
    static func begin(_ activity: @autoclosure () -> String) -> String? {
        guard watched else { return nil }
        let activity = activity()
        lock.lock(); defer { lock.unlock() }
        let before = name
        name = activity
        return before
    }

    static func end(_ before: String?) {
        guard let before else { return }
        lock.lock()
        name = before
        lock.unlock()
    }
}

/// The call stacks of this process's threads, read from outside them: a thread is suspended, its frame
/// pointers are walked, and it runs again. Nothing is allocated and no lock is taken while a thread is
/// suspended (it may hold malloc's); the names are looked up afterwards.
final class ThreadStacks {
    struct Stack {
        var thread: String
        var frames: [UInt]
    }

    struct Frame {
        var name: String
        var ours: Bool
        var image: String
    }

    private static let maxFrames = 64
    private let addresses = UnsafeMutablePointer<UInt>.allocate(capacity: ThreadStacks.maxFrames)
    private let state = UnsafeMutablePointer<UInt64>.allocate(capacity: 64)
    private let pair = UnsafeMutablePointer<UInt>.allocate(capacity: 2)
    private let ourImage: String
    #if arch(arm64)
    private let stateCount = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
    #endif

    /// `ourImage` is the binary whose frames are ours (the tests give their own).
    init(ourImage: String = Bundle.main.executableURL?.lastPathComponent ?? "mango") {
        self.ourImage = ourImage
        #if arch(arm64)
        // once on a thread that runs, so the walk of a suspended thread asks the runtime for nothing new
        let me = mach_thread_self()
        _ = walk(me)
        mach_port_deallocate(mach_task_self_, me)
        #endif
    }

    deinit {
        addresses.deallocate(); state.deallocate(); pair.deallocate()
    }

    /// One thread's stack, the innermost frame first; empty where it cannot be read.
    func capture(_ thread: thread_t, named name: String? = nil) -> Stack {
        let name = name ?? Self.name(of: thread)
        var n = 0
        #if arch(arm64)
        if thread_suspend(thread) == KERN_SUCCESS {
            n = walk(thread)
            thread_resume(thread)
        }
        #endif
        return Stack(thread: name, frames: (0..<n).map { addresses[$0] })
    }

    /// Every other thread of the process (not the calling one, not `except`).
    func captureOthers(except: thread_t) -> [Stack] {
        var list: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return [] }
        let me = mach_thread_self()
        var stacks: [Stack] = []
        for i in 0..<Int(count) {
            let t = list[i]
            if t != me && t != except { stacks.append(capture(t)) }
            mach_port_deallocate(mach_task_self_, t)
        }
        mach_port_deallocate(mach_task_self_, me)
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: list)), vm_size_t(Int(count) * MemoryLayout<thread_t>.size))
        return stacks
    }

    #if arch(arm64)
    /// The suspended thread's frames into `addresses`; how many. arm64's thread state is x0–x28, fp, lr, sp, pc.
    private func walk(_ thread: thread_t) -> Int {
        var count = stateCount
        let got = state.withMemoryRebound(to: natural_t.self, capacity: Int(count)) {
            thread_get_state(thread, ARM_THREAD_STATE64, $0, &count)
        }
        guard got == KERN_SUCCESS else { return 0 }
        let strip: UInt = 0x0000_7FFF_FFFF_FFFF   // without the pointer's signature
        var fp = UInt(state[29]) & strip
        var n = 0
        addresses[n] = UInt(state[32]) & strip; n += 1
        addresses[n] = UInt(state[30]) & strip; n += 1
        while fp != 0 && n < Self.maxFrames {
            var size: vm_size_t = 0
            let read = vm_read_overwrite(mach_task_self_, vm_address_t(fp), vm_size_t(2 * MemoryLayout<UInt>.size),
                                         vm_address_t(UInt(bitPattern: pair)), &size)
            guard read == KERN_SUCCESS, size == 2 * MemoryLayout<UInt>.size else { break }
            let next = pair[0] & strip, ret = pair[1] & strip
            if ret == 0 { break }
            if ret != addresses[n - 1] { addresses[n] = ret; n += 1 }
            guard next > fp else { break }
            fp = next
        }
        return n
    }
    #endif

    static func name(of thread: thread_t) -> String {
        guard let p = pthread_from_mach_thread_np(thread) else { return "thread \(thread)" }
        var buffer = [CChar](repeating: 0, count: 128)
        pthread_getname_np(p, &buffer, buffer.count)
        let name = String(cString: buffer)
        return name.isEmpty ? "thread \(thread)" : name
    }

    func frame(_ address: UInt) -> Frame {
        var info = Dl_info()
        guard dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 else {
            return Frame(name: String(address, radix: 16), ours: false, image: "?")
        }
        let image = info.dli_fname.map { URL(fileURLWithPath: String(cString: $0)).lastPathComponent } ?? "?"
        let name = info.dli_sname.map { Self.demangle(String(cString: $0)) } ?? String(address, radix: 16)
        return Frame(name: name, ours: image == ourImage, image: image)
    }

    /// A Swift symbol as it reads in the source, without its module, arguments and result.
    static func demangle(_ symbol: String) -> String {
        guard symbol.hasPrefix("$s") || symbol.hasPrefix("_$s"),
              let c = swiftDemangle(symbol, UInt(symbol.utf8.count), nil, nil, 0) else { return symbol }
        defer { free(c) }
        var name = String(cString: c)
        for word in ["specialized ", "static ", "Port.", "Mango.", "partial apply for ", "@objc "] {
            name = name.replacingOccurrences(of: word, with: "")
        }
        if let arrow = name.range(of: " -> ") { name = String(name[..<arrow.lowerBound]) }
        return name.count > 90 ? String(name.prefix(90)) + "…" : name
    }

    /// One line of a stack: where it stands (the innermost frames), then every frame of ours up to the
    /// thread's start, `…` for what is left out between.
    func line(_ stack: Stack) -> String {
        let frames = stack.frames.map(frame)
        guard !frames.isEmpty else { return "(no stack)" }
        var parts: [String] = []
        var skipped = false
        for (i, f) in frames.enumerated() {
            if i < 4 || f.ours {
                if skipped { parts.append("…"); skipped = false }
                parts.append(f.ours ? f.name : "\(f.name) (\(f.image))")
            } else {
                skipped = true
            }
        }
        return parts.joined(separator: " ← ")
    }

    /// The innermost frame of ours and the frame the thread stands in: what a block is counted under.
    func cause(_ stack: Stack) -> String {
        let frames = stack.frames.map(frame)
        guard let leaf = frames.first else { return "?" }
        guard let ours = frames.first(where: \.ours) else { return leaf.name }
        return ours.name == leaf.name ? ours.name : "\(ours.name) in \(leaf.name)"
    }

    /// Whether the thread is in a call to the window server or to an app (Accessibility), not idle.
    func isCallingOut(_ stack: Stack) -> Bool {
        stack.frames.contains { ["SkyLight", "CoreGraphics", "HIServices", "QuartzCore"].contains(image($0)) }
    }

    private func image(_ address: UInt) -> String {
        var info = Dl_info()
        guard dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0, let name = info.dli_fname else { return "?" }
        return URL(fileURLWithPath: String(cString: name)).lastPathComponent
    }
}

@_silgen_name("swift_demangle")
private func swiftDemangle(_ mangledName: UnsafePointer<CChar>?, _ mangledNameLength: UInt,
                           _ outputBuffer: UnsafeMutablePointer<CChar>?, _ outputBufferSize: UnsafeMutablePointer<UInt>?,
                           _ flags: UInt32) -> UnsafeMutablePointer<CChar>?

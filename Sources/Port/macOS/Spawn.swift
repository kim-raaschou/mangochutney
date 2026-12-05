import Foundation
import Mango

public enum Spawn {
    public static func run(_ command: String) {
        shell(command)
    }

    public static func shell(_ command: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", command]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { wlrLog(.error, "spawn failed: \(command): \(error)") }
    }
}

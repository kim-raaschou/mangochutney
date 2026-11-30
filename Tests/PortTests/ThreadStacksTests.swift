import XCTest
@testable import Port

final class ThreadStacksTests: XCTestCase {
    @inline(never) func standsStillHere(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    func testAStandingThreadsStackNamesWhereItStands() throws {
        #if !arch(arm64)
        throw XCTSkip("the stack is walked on arm64 only")
        #endif
        let main = mach_thread_self()
        let stacks = ThreadStacks(ourImage: Bundle(for: Self.self).executableURL!.lastPathComponent)
        let read = expectation(description: "read")
        nonisolated(unsafe) var cause = ""
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) {
            cause = stacks.cause(stacks.capture(main, named: "main"))
            read.fulfill()
        }

        standsStillHere(0.2)

        wait(for: [read], timeout: 2)
        XCTAssertTrue(cause.contains("standsStillHere"), cause)   // the innermost frame of ours
    }
}

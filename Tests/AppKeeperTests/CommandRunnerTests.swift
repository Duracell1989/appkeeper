import Foundation
import Testing

@testable import AppKeeper

@Suite struct CommandRunnerTests {
    /// `print` buffers when stdout is not a terminal (a pipe, launchd's log
    /// file), while the child writes straight to the inherited descriptor. Our
    /// headers must therefore be flushed before the child starts, or they land
    /// after its output.
    @Test func flushesOwnOutputBeforeTheChildStarts() throws {
        let log = FileManager.default.temporaryDirectory
            .appendingPathComponent("appkeeper-runner-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: log) }
        FileManager.default.createFile(atPath: log.path, contents: nil)

        let runner = ProcessCommandRunner(brewPath: "/bin/sh", dotnetPath: "/bin/sh") {
            appendLine("flush", to: log)
        }
        let status = try runner.run(MaintenanceStep(tool: .brew, arguments: ["-c", "echo child >> '\(log.path)'"]))

        #expect(status == 0)
        #expect(try String(contentsOf: log, encoding: .utf8) == "flush\nchild\n")
    }

    /// `Process` starts its child in a new process group. The terminal then
    /// belongs to our group, not the child's, so the first prompt the child
    /// reads (brew's own [y/n], sudo's password) stops it with SIGTTIN and
    /// `appkeep up` hangs. The child has to stay in our group.
    @Test func runsTheChildInOurProcessGroup() throws {
        let log = FileManager.default.temporaryDirectory
            .appendingPathComponent("appkeeper-pgid-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: log) }

        let runner = ProcessCommandRunner(brewPath: "/bin/sh", dotnetPath: "/bin/sh") {}
        let status = try runner.run(MaintenanceStep(tool: .brew, arguments: ["-c", "ps -o pgid= -p $$ > '\(log.path)'"]))

        #expect(status == 0)
        let childGroup = try String(contentsOf: log, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(childGroup == String(getpgrp()))
    }

    @Test func runsTheChildFromTheHomeDirectory() throws {
        let log = FileManager.default.temporaryDirectory
            .appendingPathComponent("appkeeper-cwd-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: log) }

        let runner = ProcessCommandRunner(brewPath: "/bin/sh", dotnetPath: "/bin/sh") {}
        _ = try runner.run(MaintenanceStep(tool: .dotnet, arguments: ["-c", "pwd -P > '\(log.path)'"]))

        let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path
        #expect(try String(contentsOf: log, encoding: .utf8) == home + "\n")
    }

    @Test func throwsWhenTheExecutableCannotStart() {
        let runner = ProcessCommandRunner(brewPath: "/nonexistent/brew", dotnetPath: "/nonexistent/dotnet") {}
        #expect(throws: (any Error).self) {
            try runner.run(MaintenanceStep(tool: .brew, arguments: ["--version"]))
        }
    }

    @Test func returnsTheChildsExitStatus() throws {
        let runner = ProcessCommandRunner(brewPath: "/bin/sh", dotnetPath: "/bin/sh") {}
        #expect(try runner.run(MaintenanceStep(tool: .dotnet, arguments: ["-c", "exit 3"])) == 3)
    }
}

private func appendLine(_ line: String, to url: URL) {
    guard let handle = try? FileHandle(forWritingTo: url) else { return }
    defer { try? handle.close() }
    _ = try? handle.seekToEnd()
    try? handle.write(contentsOf: Data((line + "\n").utf8))
}

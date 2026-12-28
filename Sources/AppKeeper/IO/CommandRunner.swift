import Foundation

protocol CommandRunning: Sendable {
    /// Runs the step to completion and returns its exit status. Throws only
    /// when the executable cannot be started at all.
    func run(_ step: MaintenanceStep) throws -> Int32
}

/// Unlike `ProcessBrewClient.run`, output is not captured: `brew upgrade` and
/// `dotnet tool update` are long and interactive enough that the user has to
/// see their progress, so the child inherits this process's terminal.
struct ProcessCommandRunner: CommandRunning {
    private let brewPath: String
    private let dotnetPath: String
    private let flushOutput: @Sendable () -> Void

    /// Absolute paths, never a PATH lookup, matching `ProcessBrewClient` and
    /// `ProcessDotnetToolLister`.
    /// `flushOutput` defaults to flushing every C output stream: `print`
    /// buffers whenever stdout is not a terminal, and the child writes straight
    /// to the inherited descriptor, so anything not flushed first lands after it.
    init(
        brewPath: String = "/opt/homebrew/bin/brew",
        dotnetPath: String = "/usr/local/share/dotnet/dotnet",
        flushOutput: @escaping @Sendable () -> Void = { fflush(nil) }
    ) {
        self.brewPath = brewPath
        self.dotnetPath = dotnetPath
        self.flushOutput = flushOutput
    }

    func run(_ step: MaintenanceStep) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: step.tool == .brew ? brewPath : dotnetPath)
        process.arguments = step.arguments
        // From the home directory: a stale `global.json` in the working
        // directory makes `dotnet` refuse to start.
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser

        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "")
        process.environment = environment

        flushOutput()
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}

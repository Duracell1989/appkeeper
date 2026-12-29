import Foundation

protocol CommandRunning: Sendable {
    /// Runs the step to completion and returns its exit status. Throws only
    /// when the executable cannot be started at all.
    func run(_ step: MaintenanceStep) throws -> Int32
}

enum CommandRunnerError: Error, Sendable, Equatable {
    case launchFailed(path: String, errno: Int32)
}

extension CommandRunnerError: CustomStringConvertible {
    var description: String {
        switch self {
        case .launchFailed(let path, let code):
            "could not start \(path): \(String(cString: strerror(code)))"
        }
    }
}

/// Unlike `ProcessBrewClient.run`, output is not captured: `brew upgrade` and
/// `dotnet tool update` are long and interactive enough that the user has to
/// see their progress, so the child inherits this process's terminal.
///
/// `posix_spawn`, not `Process`: `Process` puts the child in a new process
/// group, and a process outside the terminal's foreground group is stopped
/// (SIGTTIN) the moment it reads a prompt answer - brew's own [y/n], or the
/// sudo password a cask upgrade can ask for - so `up` hung.
struct ProcessCommandRunner: CommandRunning {
    private let brewPath: String
    private let dotnetPath: String
    private let flushOutput: @Sendable () -> Void

    /// Absolute paths, never a PATH lookup, matching `ProcessBrewClient` and
    /// `ProcessDotnetToolLister`.
    ///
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
        let path = step.tool == .brew ? brewPath : dotnetPath

        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "")

        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        // From the home directory: a stale `global.json` in the working
        // directory makes `dotnet` refuse to start.
        posix_spawn_file_actions_addchdir_np(&fileActions, FileManager.default.homeDirectoryForCurrentUser.path)
        // Only the terminal is passed on; every other descriptor (network
        // sockets, the config file) closes in the child.
        for descriptor in [STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO] {
            posix_spawn_file_actions_addinherit_np(&fileActions, descriptor)
        }

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // Default signal handling and an empty mask, as a shell would give it;
        // no SETPGROUP, so the child stays in the terminal's foreground group.
        var allSignals = sigset_t()
        sigfillset(&allSignals)
        posix_spawnattr_setsigdefault(&attributes, &allSignals)
        var noSignals = sigset_t()
        sigemptyset(&noSignals)
        posix_spawnattr_setsigmask(&attributes, &noSignals)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))

        flushOutput()
        var pid: pid_t = 0
        let spawnResult = withCStringArray([path] + step.arguments) { argv in
            withCStringArray(environment.map { "\($0.key)=\($0.value)" }) { envp in
                posix_spawn(&pid, path, &fileActions, &attributes, argv, envp)
            }
        }
        guard spawnResult == 0 else {
            throw CommandRunnerError.launchFailed(path: path, errno: spawnResult)
        }
        return Self.waitForExit(pid)
    }

    /// The exit code, or 128 + the signal number when the child was killed,
    /// the way a shell reports it.
    private static func waitForExit(_ pid: pid_t) -> Int32 {
        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
        let signal = status & 0x7F
        return signal == 0 ? (status >> 8) & 0xFF : 128 + signal
    }
}

/// A NULL-terminated `char *[]` that lives for the duration of `body`.
private func withCStringArray<Result>(
    _ strings: [String],
    _ body: ([UnsafeMutablePointer<CChar>?]) -> Result
) -> Result {
    let pointers = strings.map { strdup($0) } + [nil]
    defer {
        for pointer in pointers {
            free(pointer)
        }
    }
    return body(pointers)
}

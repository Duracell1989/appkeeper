import ArgumentParser
import Testing

@testable import AppKeeper

@Suite("CommandDispatch")
struct CommandDispatchTests {
    @Test("--help parses to an auxiliary command, not the root — v0.1.0 discarded that result and fell through into a real sync")
    func helpFlagYieldsAuxiliaryCommand() throws {
        let parsed = try AppKeepCommand.parseAsRoot(["--help"])

        guard case .auxiliary = CommandDispatch.dispatch(for: parsed) else {
            Issue.record("expected an auxiliary command")
            return
        }
    }

    @Test("no arguments parses to the root command, so the sync proceeds")
    func noArgumentsYieldsRootCommand() throws {
        let parsed = try AppKeepCommand.parseAsRoot([])

        guard case .root = CommandDispatch.dispatch(for: parsed) else {
            Issue.record("expected the root command")
            return
        }
    }

    @Test("--version throws rather than returning a command, so it can never fall through to the sync")
    func versionFlagThrows() {
        #expect(throws: (any Error).self) {
            _ = try AppKeepCommand.parseAsRoot(["--version"])
        }
    }

    /// The dispatch used to end in `parsed as? AppKeepCommand ?? .init()`,
    /// which would have swallowed a failed cast and run with `--update` off -
    /// syncing against stale Homebrew metadata with no error and no warning.
    @Test("--update survives dispatch rather than being replaced by a default command")
    func updateFlagSurvivesDispatch() throws {
        let parsed = try AppKeepCommand.parseAsRoot(["--update"])

        guard case .root(let root) = CommandDispatch.dispatch(for: parsed) else {
            Issue.record("expected the root command")
            return
        }
        #expect(root.update)
    }

    @Test("--update parses into the flag")
    func updateFlagParses() throws {
        let command = try AppKeepCommand.parse(["--update"])

        #expect(command.update)
    }

    @Test("the flag defaults off — a bare run must never mutate Homebrew state")
    func updateFlagDefaultsOff() throws {
        let command = try AppKeepCommand.parse([])

        #expect(!command.update)
    }

    /// `pins` fetches over the network, which the synchronous auxiliary path
    /// cannot await, so it must come out of dispatch as its own case.
    @Test("pins dispatches to its own case, not the synchronous auxiliary path")
    func pinsYieldsPinsCommand() throws {
        let parsed = try AppKeepCommand.parseAsRoot(["pins"])

        guard case .pins = CommandDispatch.dispatch(for: parsed) else {
            Issue.record("expected the pins command")
            return
        }
    }

    /// Falling through to the root command would run a notes sync instead of
    /// the upgrade the user asked for.
    @Test("up dispatches to its own case with its flags intact")
    func upYieldsUpCommand() throws {
        let parsed = try AppKeepCommand.parseAsRoot(["up", "--yes", "--dry-run"])

        guard case .up(let up) = CommandDispatch.dispatch(for: parsed) else {
            Issue.record("expected the up command")
            return
        }
        #expect(up.yes)
        #expect(up.dryRun)
    }

    @Test("tidy dispatches to its own case with its flags intact")
    func tidyYieldsTidyCommand() throws {
        let parsed = try AppKeepCommand.parseAsRoot(["tidy", "--dry-run"])

        guard case .tidy(let tidy) = CommandDispatch.dispatch(for: parsed) else {
            Issue.record("expected the tidy command")
            return
        }
        #expect(tidy.dryRun)
    }
}

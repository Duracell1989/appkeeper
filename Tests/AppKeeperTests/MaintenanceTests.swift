import Testing

@testable import AppKeeper

@Suite("Maintenance up and tidy")
struct MaintenanceTests {
    private let formula = OutdatedPackageInfo(name: "ffmpeg", installedVersion: "8.0", currentVersion: "8.0.1", kind: .formula)
    private let tool = OutdatedPackageInfo(name: "csharpier", installedVersion: "1.4.0", currentVersion: "1.4.1", kind: .dotnetTool)

    private final class Terminal: @unchecked Sendable {
        var lines: [String] = []
        var answers: [String?] = []
        private(set) var asked = 0

        func read() -> String? {
            asked += 1
            return answers.isEmpty ? nil : answers.removeFirst()
        }
    }

    private func maintenance(_ runner: FakeCommandRunner, _ terminal: Terminal) -> Maintenance {
        Maintenance(runner: runner, output: { terminal.lines.append($0) }, readAnswer: { terminal.read() })
    }

    private func providers() -> [OutdatedProvider] {
        [FakeOutdatedProvider(source: .brew, packages: [formula]), FakeOutdatedProvider(source: .dotnet, packages: [tool])]
    }

    private func upCommand(_ arguments: [String]) throws -> UpCommand {
        try UpCommand.parse(arguments)
    }

    @Test("up asks first, and a yes upgrades the listed packages")
    func upConfirmedRuns() async throws {
        let runner = FakeCommandRunner()
        let terminal = Terminal()
        terminal.answers = ["y"]

        let succeeded = await maintenance(runner, terminal).up(try upCommand([]), providers: providers())

        #expect(succeeded)
        #expect(terminal.asked == 1)
        #expect(terminal.lines.contains("Upgrade these 2 packages? [y/N]"))
        #expect(runner.ran == ["brew upgrade --formula --yes -- ffmpeg", "brew doctor", "dotnet tool update --global csharpier"])
    }

    @Test("up upgrades nothing unless the answer is yes", arguments: [nil, "", "n", "no", "yess"] as [String?])
    func upDeclined(answer: String?) async throws {
        let runner = FakeCommandRunner()
        let terminal = Terminal()
        terminal.answers = [answer]

        let succeeded = await maintenance(runner, terminal).up(try upCommand([]), providers: providers())

        #expect(succeeded)
        #expect(runner.ran.isEmpty)
        #expect(terminal.lines.last == "Nothing upgraded.")
    }

    @Test("--yes upgrades without asking")
    func upYesSkipsPrompt() async throws {
        let runner = FakeCommandRunner()
        let terminal = Terminal()

        _ = await maintenance(runner, terminal).up(try upCommand(["--yes"]), providers: providers())

        #expect(terminal.asked == 0)
        #expect(runner.ran.count == 3)
    }

    @Test("--dry-run prints the commands, asks nothing and runs nothing")
    func upDryRun() async throws {
        let runner = FakeCommandRunner()
        let terminal = Terminal()

        let succeeded = await maintenance(runner, terminal).up(try upCommand(["--dry-run"]), providers: providers())

        #expect(succeeded)
        #expect(terminal.asked == 0)
        #expect(runner.ran.isEmpty)
        #expect(terminal.lines.suffix(3) == ["  brew upgrade --formula --yes -- ffmpeg", "  brew doctor", "  dotnet tool update --global csharpier"])
    }

    @Test("nothing outdated asks nothing")
    func upNothingOutdated() async throws {
        let runner = FakeCommandRunner()
        let terminal = Terminal()

        let succeeded = await maintenance(runner, terminal).up(try upCommand([]), providers: [FakeOutdatedProvider(source: .brew)])

        #expect(succeeded)
        #expect(terminal.asked == 0)
        #expect(terminal.lines == ["Nothing outdated."])
    }

    @Test("one failed source is skipped with a warning; the rest is still offered")
    func upOneSourceFails() async throws {
        let runner = FakeCommandRunner()
        let terminal = Terminal()
        terminal.answers = ["yes"]
        let providers: [OutdatedProvider] = [
            FakeOutdatedProvider(source: .brew, packages: [formula]), FakeOutdatedProvider(source: .dotnet, fails: true),
        ]

        let succeeded = await maintenance(runner, terminal).up(try upCommand([]), providers: providers)

        #expect(succeeded)
        #expect(terminal.lines.contains { $0.hasPrefix("dotnet: could not list what is outdated") })
        #expect(runner.ran == ["brew upgrade --formula --yes -- ffmpeg", "brew doctor"])
    }

    @Test("every source failing fails the run without upgrading anything")
    func upAllSourcesFail() async throws {
        let runner = FakeCommandRunner()
        let terminal = Terminal()

        let succeeded = await maintenance(runner, terminal).up(try upCommand([]), providers: [FakeOutdatedProvider(source: .brew, fails: true)])

        #expect(!succeeded)
        #expect(runner.ran.isEmpty)
    }

    @Test("a failed upgrade fails the run and is reported")
    func upFailureReported() async throws {
        let runner = FakeCommandRunner()
        runner.statuses = ["brew upgrade --formula --yes -- ffmpeg": 1]
        let terminal = Terminal()

        let succeeded = await maintenance(runner, terminal).up(try upCommand(["--yes"]), providers: providers())

        #expect(!succeeded)
        #expect(terminal.lines.last == "Failed: brew upgrade --formula --yes -- ffmpeg")
    }

    @Test("tidy runs autoremove and cleanup without asking")
    func tidyRuns() throws {
        let runner = FakeCommandRunner()
        let terminal = Terminal()

        let succeeded = maintenance(runner, terminal).tidy(try TidyCommand.parse([]), sources: [.brew])

        #expect(succeeded)
        #expect(terminal.asked == 0)
        #expect(runner.ran == ["brew autoremove", "brew cleanup --prune=all -s"])
    }

    @Test("tidy --dry-run says so and passes --dry-run to brew")
    func tidyDryRun() throws {
        let runner = FakeCommandRunner()
        let terminal = Terminal()

        _ = maintenance(runner, terminal).tidy(try TidyCommand.parse(["--dry-run"]), sources: [.brew])

        #expect(terminal.lines.first == "Dry run - nothing is removed.")
        #expect(runner.ran == ["brew autoremove --dry-run", "brew cleanup --prune=all -s --dry-run"])
    }

    @Test("tidy without brew as a source explains why nothing ran")
    func tidyWithoutBrew() throws {
        let runner = FakeCommandRunner()
        let terminal = Terminal()

        let succeeded = maintenance(runner, terminal).tidy(try TidyCommand.parse([]), sources: [.dotnet])

        #expect(succeeded)
        #expect(runner.ran.isEmpty)
        #expect(terminal.lines == ["Nothing to tidy: only brew has a tidy step, and brew is not an enabled source."])
    }

    @Test("one package gets a singular question")
    func singularPrompt() async throws {
        let terminal = Terminal()

        _ = await maintenance(FakeCommandRunner(), terminal).up(try upCommand([]), providers: [FakeOutdatedProvider(source: .brew, packages: [formula])])

        #expect(terminal.lines.contains("Upgrade this package? [y/N]"))
    }
}

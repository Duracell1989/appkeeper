import Testing

@testable import AppKeeper

@Suite("MaintenancePlan")
struct MaintenancePlanTests {
    private let formula = OutdatedPackageInfo(
        name: "appkeeper", installedVersion: "0.24.0", currentVersion: "0.24.1", kind: .formula, fullName: "duracell1989/tap/appkeeper")
    private let coreFormula = OutdatedPackageInfo(name: "ffmpeg", installedVersion: "8.0", currentVersion: "8.0.1", kind: .formula)
    private let cask = OutdatedPackageInfo(name: "firefox", installedVersion: "146.0", currentVersion: "147.0", kind: .cask)
    private let tool = OutdatedPackageInfo(name: "csharpier", installedVersion: "1.4.0", currentVersion: "1.4.1", kind: .dotnetTool)

    @Test("upgrade names exactly the listed packages: formulae tap-qualified, casks greedy, then doctor, then each .NET tool")
    func upgradeStepsForEveryKind() {
        let steps = MaintenancePlan.upgrade([formula, cask, coreFormula, tool]).map(\.commandLine)

        #expect(
            steps == [
                "brew upgrade --formula --yes -- duracell1989/tap/appkeeper ffmpeg",
                "brew upgrade --cask --greedy --yes -- firefox",
                "brew doctor",
                "dotnet tool update --global csharpier",
            ])
    }

    @Test("brew doctor is advisory, an upgrade is not")
    func doctorIsAdvisory() {
        let steps = MaintenancePlan.upgrade([formula])

        #expect(steps.map(\.advisory) == [false, true])
    }

    @Test("no brew packages means no brew steps at all, doctor included")
    func dotnetOnly() {
        #expect(MaintenancePlan.upgrade([tool]).map(\.commandLine) == ["dotnet tool update --global csharpier"])
    }

    @Test("nothing outdated plans nothing")
    func nothingOutdated() {
        #expect(MaintenancePlan.upgrade([]).isEmpty)
    }

    @Test("tidy is autoremove before cleanup")
    func tidySteps() {
        #expect(MaintenancePlan.tidy(sources: [.brew, .dotnet], dryRun: false).map(\.commandLine) == ["brew autoremove", "brew cleanup --prune=all -s"])
    }

    @Test("a tidy dry run uses Homebrew's own --dry-run on both steps")
    func tidyDryRun() {
        #expect(
            MaintenancePlan.tidy(sources: [.brew], dryRun: true).map(\.commandLine) == [
                "brew autoremove --dry-run", "brew cleanup --prune=all -s --dry-run",
            ])
    }

    @Test("tidy has nothing to do when brew is not an enabled source")
    func tidyWithoutBrew() {
        #expect(MaintenancePlan.tidy(sources: [.dotnet], dryRun: false).isEmpty)
    }
}

@Suite("MaintenanceRun")
struct MaintenanceRunTests {
    private let upgrade = MaintenanceStep(tool: .brew, arguments: ["upgrade", "--formula", "--", "ffmpeg"])
    private let doctor = MaintenanceStep(tool: .brew, arguments: ["doctor"], advisory: true)
    private let toolUpdate = MaintenanceStep(tool: .dotnet, arguments: ["tool", "update", "--global", "csharpier"])

    @Test("a failed step does not stop the rest, and fails the run")
    func failureContinues() {
        let runner = FakeCommandRunner()
        runner.statuses = ["brew upgrade --formula -- ffmpeg": 1]

        let outcome = MaintenanceRun.execute([upgrade, doctor, toolUpdate], runner: runner) { _ in }

        #expect(runner.ran.count == 3)
        #expect(outcome.failed == [upgrade])
        #expect(!outcome.succeeded)
    }

    @Test("an advisory step's non-zero exit is a warning, not a failure")
    func advisoryWarns() {
        let runner = FakeCommandRunner()
        runner.statuses = ["brew doctor": 1]

        let outcome = MaintenanceRun.execute([upgrade, doctor], runner: runner) { _ in }

        #expect(outcome.warned == [doctor])
        #expect(outcome.succeeded)
    }

    @Test("a step that cannot start counts as failed")
    func launchFailure() {
        let runner = FakeCommandRunner()
        runner.launchFailures = ["dotnet tool update --global csharpier"]

        let outcome = MaintenanceRun.execute([toolUpdate], runner: runner) { _ in }

        #expect(outcome.failed == [toolUpdate])
    }

    @Test("every step is announced before it runs")
    func announces() {
        var announced: [String] = []

        _ = MaintenanceRun.execute([upgrade, toolUpdate], runner: FakeCommandRunner()) { announced.append($0) }

        #expect(announced == ["brew upgrade --formula -- ffmpeg", "dotnet tool update --global csharpier"])
    }

    @Test("the report lists warnings, then failures")
    func report() {
        let outcome = MaintenanceOutcome(failed: [toolUpdate], warned: [doctor])

        #expect(
            MaintenanceRun.report(outcome) == [
                "brew doctor reported warnings (see above).", "Failed: dotnet tool update --global csharpier",
            ])
    }
}

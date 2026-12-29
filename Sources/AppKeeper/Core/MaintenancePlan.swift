/// One external command `up` or `tidy` runs. Plain data, so what a run would do
/// is testable, and printable for `--dry-run`, without spawning anything.
struct MaintenanceStep: Sendable, Equatable {
    enum Tool: String, Sendable, Equatable {
        case brew
        case dotnet
    }

    let tool: Tool
    let arguments: [String]

    /// A step whose non-zero exit is reported but does not fail the run.
    /// `brew doctor` exits 1 on any warning, including harmless ones.
    var advisory: Bool = false

    var commandLine: String { ([tool.rawValue] + arguments).joined(separator: " ") }
}

enum MaintenancePlan {
    /// Upgrades exactly the packages that were listed and confirmed, not
    /// everything `brew upgrade --greedy` would pick up on its own: what the
    /// user said yes to is what runs. Formulae and casks get separate calls so
    /// a formula and a cask sharing a name cannot be confused. `--yes`: the
    /// user already confirmed the list, and in a terminal Homebrew 7 asks again.
    static func upgrade(_ packages: [OutdatedPackageInfo]) -> [MaintenanceStep] {
        // Tap-qualified, so a tapped formula can't be shadowed by a core one.
        let formulae = packages.filter { $0.kind == .formula }.map(\.fullName)
        let casks = packages.filter { $0.kind == .cask }.map(\.name)
        let tools = packages.filter { $0.kind == .dotnetTool }.map(\.name)

        var steps: [MaintenanceStep] = []
        if !formulae.isEmpty {
            steps.append(MaintenanceStep(tool: .brew, arguments: ["upgrade", "--formula", "--yes", "--"] + formulae))
        }
        if !casks.isEmpty {
            // `--greedy`: the listing came from `brew outdated --greedy`, so
            // auto-updating casks are in it and must not be skipped here.
            steps.append(MaintenanceStep(tool: .brew, arguments: ["upgrade", "--cask", "--greedy", "--yes", "--"] + casks))
        }
        if !formulae.isEmpty || !casks.isEmpty {
            steps.append(MaintenanceStep(tool: .brew, arguments: ["doctor"], advisory: true))
        }
        steps += tools.map { MaintenanceStep(tool: .dotnet, arguments: ["tool", "update", "--global", $0]) }
        return steps
    }

    /// Only brew has anything to tidy: global .NET tools have no cleanup step.
    /// A dry run uses Homebrew's own `--dry-run`, which lists what would be
    /// removed, rather than only echoing the commands.
    static func tidy(sources: [PackageSource], dryRun: Bool) -> [MaintenanceStep] {
        guard sources.contains(.brew) else { return [] }
        let dryRunFlag = dryRun ? ["--dry-run"] : []
        // autoremove first, so cleanup also purges the removed packages' caches.
        return [
            MaintenanceStep(tool: .brew, arguments: ["autoremove"] + dryRunFlag),
            MaintenanceStep(tool: .brew, arguments: ["cleanup", "--prune=all", "-s"] + dryRunFlag),
        ]
    }
}

struct MaintenanceOutcome: Sendable, Equatable {
    var failed: [MaintenanceStep] = []
    var warned: [MaintenanceStep] = []

    var succeeded: Bool { failed.isEmpty }
}

enum MaintenanceRun {
    /// Runs every step even after a failure, as the shell functions this
    /// replaces did: a failed cask upgrade must not leave the .NET tools stale.
    /// A step that cannot even be launched counts as failed.
    static func execute(_ steps: [MaintenanceStep], runner: CommandRunning, announce: (String) -> Void) -> MaintenanceOutcome {
        var outcome = MaintenanceOutcome()
        for step in steps {
            announce(step.commandLine)
            let status = (try? runner.run(step)) ?? -1
            guard status != 0 else { continue }
            if step.advisory {
                outcome.warned.append(step)
            } else {
                outcome.failed.append(step)
            }
        }
        return outcome
    }

    static func report(_ outcome: MaintenanceOutcome) -> [String] {
        outcome.warned.map { "\($0.commandLine) reported warnings (see above)." }
            + outcome.failed.map { "Failed: \($0.commandLine)" }
    }
}

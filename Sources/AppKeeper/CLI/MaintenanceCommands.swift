import ArgumentParser
import Foundation

/// Never runs through `run()`, like `PinsCommand`: listing what is outdated
/// needs the network, so `main.swift` awaits `Maintenance.up` instead.
struct UpCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "up",
        abstract: "Upgrade the outdated packages from the enabled sources.",
        discussion: """
            Lists what is outdated, exactly as a normal run does, and asks before \
            upgrading. Only the listed packages are upgraded: formulae and casks with \
            `brew upgrade`, followed by `brew doctor`, and .NET tools with \
            `dotnet tool update --global`. Release notes are not fetched; run \
            `appkeep` first to read them.

            EXAMPLES:
              appkeep up
              appkeep up --dry-run
              appkeep up --yes
            """
    )

    @Flag(name: .long, help: "Upgrade without asking first.")
    var yes: Bool = false

    @Flag(name: .long, help: "List what would be upgraded and the commands that would run, without running them.")
    var dryRun: Bool = false
}

/// Declared only; `main.swift` runs `Maintenance.tidy`.
struct TidyCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "tidy",
        abstract: "Remove unused Homebrew dependencies and old downloads.",
        discussion: """
            Runs `brew autoremove`, then `brew cleanup --prune=all -s`. Only brew has \
            anything to tidy; nothing runs when brew is not an enabled source.

            EXAMPLES:
              appkeep tidy --dry-run
              appkeep tidy
            """
    )

    @Flag(name: .long, help: "Show what would be removed, without removing anything.")
    var dryRun: Bool = false
}

/// The behaviour behind `up` and `tidy`, with the terminal (`print`,
/// `readLine`) and the process runner injected so tests can drive both.
struct Maintenance {
    let runner: CommandRunning
    let output: (String) -> Void
    let readAnswer: () -> String?

    /// Returns whether the run succeeded, which decides the exit status.
    func up(_ command: UpCommand, providers: [OutdatedProvider]) async -> Bool {
        let packages: [OutdatedPackageInfo]
        do {
            packages = try await Self.outdated(from: providers, output: output)
        } catch {
            output("Could not list what is outdated: \(error)")
            return false
        }

        output(OutdatedListing.render(packages))
        let steps = MaintenancePlan.upgrade(packages)
        guard !steps.isEmpty else { return true }

        if command.dryRun {
            output("")
            output("Would run:")
            for step in steps {
                output("  \(step.commandLine)")
            }
            return true
        }

        if !command.yes {
            output("")
            output("Upgrade \(packages.count == 1 ? "this package" : "these \(packages.count) packages")? [y/N]")
            guard Self.isYes(readAnswer()) else {
                output("Nothing upgraded.")
                return true
            }
        }

        return execute(steps)
    }

    func tidy(_ command: TidyCommand, sources: [PackageSource]) -> Bool {
        let steps = MaintenancePlan.tidy(sources: sources, dryRun: command.dryRun)
        guard !steps.isEmpty else {
            output("Nothing to tidy: only brew has a tidy step, and brew is not an enabled source.")
            return true
        }
        if command.dryRun {
            output("Dry run - nothing is removed.")
        }
        return execute(steps)
    }

    private func execute(_ steps: [MaintenanceStep]) -> Bool {
        let outcome = MaintenanceRun.execute(steps, runner: runner) { commandLine in
            output("")
            output("==> \(commandLine)")
        }
        let report = MaintenanceRun.report(outcome)
        if !report.isEmpty {
            output("")
            for line in report {
                output(line)
            }
        }
        return outcome.succeeded
    }

    /// Same tolerance as `BrewNotesSync.run`: one failed source is a warning
    /// and the others still go ahead; only all of them failing is an error.
    static func outdated(from providers: [OutdatedProvider], output: (String) -> Void) async throws -> [OutdatedPackageInfo] {
        var packages: [OutdatedPackageInfo] = []
        var firstError: Error?
        var failures = 0
        for provider in providers {
            do {
                packages += try await provider.outdated()
            } catch {
                failures += 1
                firstError = firstError ?? error
                output("\(provider.source.rawValue): could not list what is outdated - \(error); skipping it")
            }
        }
        if let firstError, failures == providers.count {
            throw firstError
        }
        return packages
    }

    /// Anything but an explicit yes is a no, including end of input, so a
    /// piped or non-interactive run never upgrades without `--yes`.
    static func isYes(_ answer: String?) -> Bool {
        guard let answer = answer?.trimmingCharacters(in: .whitespaces).lowercased() else { return false }
        return answer == "y" || answer == "yes"
    }
}

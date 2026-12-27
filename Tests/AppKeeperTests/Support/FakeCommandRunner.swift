import Foundation

@testable import AppKeeper

/// Records every step and answers with a scripted exit status per command line
/// (0 when unscripted). A command line in `launchFailures` simulates an
/// executable that cannot start.
final class FakeCommandRunner: CommandRunning, @unchecked Sendable {
    struct LaunchFailure: Error {}

    var statuses: [String: Int32] = [:]
    var launchFailures: Set<String> = []
    private(set) var ran: [String] = []

    func run(_ step: MaintenanceStep) throws -> Int32 {
        ran.append(step.commandLine)
        if launchFailures.contains(step.commandLine) { throw LaunchFailure() }
        return statuses[step.commandLine] ?? 0
    }
}

struct FakeOutdatedProvider: OutdatedProvider {
    struct Failure: Error {}

    let source: PackageSource
    var packages: [OutdatedPackageInfo] = []
    var fails = false

    func outdated() async throws -> [OutdatedPackageInfo] {
        if fails { throw Failure() }
        return packages
    }
}

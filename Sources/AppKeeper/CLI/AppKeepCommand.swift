import ArgumentParser

/// Named `AppKeepCommand`, not `AppKeeper`, so it can't collide with the
/// module name when the test target refers to it.
struct AppKeepCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "appkeep",
        abstract: "Fetch release notes for outdated Homebrew packages and .NET tools, and upgrade them on request.",
        discussion: """
            Run with no subcommand to list what's outdated and archive release notes for \
            anything new. The config file is created on first run; `appkeep config` \
            shows where it lives and what's in it. `appkeep pins` compares the dotnet \
            tools pinned in your repos with the newest on NuGet. `appkeep up` upgrades \
            what is outdated and `appkeep tidy` cleans up after it.
            """,
        version: "0.24.1",
        subcommands: [ConfigCommand.self, PinsCommand.self, UpCommand.self, TidyCommand.self]
    )

    @Flag(
        name: .long,
        help: "Refresh Homebrew's package metadata (`brew update`) before checking what's outdated."
    )
    var update: Bool = false
}

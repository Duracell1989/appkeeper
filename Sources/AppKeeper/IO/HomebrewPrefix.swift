import Foundation

/// Where Homebrew lives: `/opt/homebrew` on Apple silicon, `/usr/local` on
/// Intel. Detected once at startup instead of hardcoding the Apple silicon
/// path, which made every brew call fail on an Intel Mac.
enum HomebrewPrefix {
    /// Apple silicon first: a Mac with both (a Rosetta brew left in
    /// `/usr/local`) should use the native one.
    static let candidates = ["/opt/homebrew", "/usr/local"]

    static func detect(isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> String {
        candidates.first { isExecutable(brewPath(prefix: $0)) } ?? candidates[0]
    }

    static func brewPath(prefix: String) -> String { prefix + "/bin/brew" }

    static func caskroomPath(prefix: String) -> String { prefix + "/Caskroom" }
}

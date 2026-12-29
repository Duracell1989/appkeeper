import Testing

@testable import AppKeeper

@Suite struct HomebrewPrefixTests {
    @Test func prefersAppleSiliconPrefix() {
        let prefix = HomebrewPrefix.detect { _ in true }
        #expect(prefix == "/opt/homebrew")
    }

    @Test func fallsBackToIntelPrefix() {
        let prefix = HomebrewPrefix.detect { $0 == "/usr/local/bin/brew" }
        #expect(prefix == "/usr/local")
    }

    @Test func defaultsToAppleSiliconWhenNoBrewIsFound() {
        let prefix = HomebrewPrefix.detect { _ in false }
        #expect(prefix == "/opt/homebrew")
    }

    @Test func derivesBrewAndCaskroomPaths() {
        #expect(HomebrewPrefix.brewPath(prefix: "/usr/local") == "/usr/local/bin/brew")
        #expect(HomebrewPrefix.caskroomPath(prefix: "/usr/local") == "/usr/local/Caskroom")
    }
}

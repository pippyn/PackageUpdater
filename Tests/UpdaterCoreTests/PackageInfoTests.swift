import Foundation
import Testing
@testable import UpdaterCore

@Test func packageNames() {
    #expect(PackageRef(key: "gem:activesupport-8.1.4.1")?.name == "activesupport")
    #expect(PackageRef(key: "gem:nokogiri-1.18.0-arm64-darwin")?.name == "nokogiri")
    #expect(PackageRef(key: "gem:net-http")?.name == "net-http")
    #expect(PackageRef(key: "npm:@google/gemini-cli")?.name == "@google/gemini-cli")
    #expect(PackageRef(key: "nothing") == nil)
    #expect(PackageRef(manager: "brew", name: "--force") == nil)
    #expect(PackageRef(manager: "unknown", name: "x") == nil)
}

@Test func packagesInOutput() {
    #expect(PackageRef(outputLine: "● alpha 1.0 → 2.0", manager: "brew")?.name == "alpha")
    #expect(PackageRef(outputLine: "● rake (1.0 < 2.0)", manager: "gem")?.name == "rake")
    #expect(PackageRef(outputLine: "● First App", manager: "mas")?.name == "First App")
    #expect(PackageRef(outputLine: "● First App 1.0 → 2.0", manager: "mas")?.name == "First App")
    #expect(PackageRef(outputLine: "● macOS X 27.4", manager: "macos")?.name == "macOS X")
    #expect(PackageRef(outputLine: "→ Held back: alpha", manager: "brew") == nil)
    #expect(PackageRef(outputLine: "● alpha", manager: "") == nil)
}

private func info(_ manager: String, _ name: String, _ output: String) -> PackageInfo? {
    PackageInfo.parse(Data(output.utf8), for: PackageRef(manager: manager, name: name)!)
}

@Test func homebrewInfo() {
    let formula = info("brew", "git", #"""
    {"formulae":[{"name":"git","desc":"Version control","homepage":"https://git-scm.com","license":"GPL-2.0",
    "tap":"homebrew/core","versions":{"stable":"2.5"},"installed":[{"version":"2.4"}]}],"casks":[]}
    """#)
    #expect(formula?.summary == "Version control")
    #expect(formula?.installed == "2.4")
    #expect(formula?.latest == "2.5")
    #expect(formula?.page?.absoluteString == "https://formulae.brew.sh/formula/git")
    let cask = info("brew-apps", "tool", #"""
    {"formulae":[],"casks":[{"token":"tool","desc":"A tool","version":"3","installed":"2","tap":"someone/tap"}]}
    """#)
    #expect(cask?.installed == "2")
    #expect(cask?.page == nil)
    #expect(info("brew", "gone", "Error: No available formula") == nil)
}

@Test func pythonAndRubyInfo() {
    let pip = info("pip", "foo", "Name: foo\nVersion: 1.2\nSummary: Does: things\nHome-page: \nLicense-Expression: MIT\n")
    #expect(pip?.summary == "Does: things")
    #expect(pip?.installed == "1.2")
    #expect(pip?.license == "MIT")
    #expect(pip?.homepage == nil)
    #expect(pip?.page?.absoluteString == "https://pypi.org/project/foo")
    let gem = info("gem", "rake", """

    *** LOCAL GEMS ***

    rake (13.4.2, 13.3.1)
        Authors: Someone
        Homepage: https://github.com/ruby/rake
        License: MIT
        Installed at (13.4.2): /somewhere
                     (13.3.1): /elsewhere

        Rake is a Make-like program
        implemented in Ruby
    """)
    #expect(gem?.installed == "13.4.2, 13.3.1")
    #expect(gem?.summary == "Rake is a Make-like program implemented in Ruby")
    #expect(gem?.homepage?.absoluteString == "https://github.com/ruby/rake")
    #expect(info("gem", "gone", "") == nil)
}

@Test func nodeAndAppStoreInfo() {
    let npm = info("yarn", "left", #"{"description":"Pads","version":"2.0","license":"MIT","homepage":"file:///etc/passwd"}"#)
    #expect(npm?.latest == "2.0")
    #expect(npm?.homepage == nil)
    #expect(npm?.page?.absoluteString == "https://www.npmjs.com/package/left")
    #expect(info("npm", "left", #"[{"description":"Pads"}]"#)?.summary == "Pads")
    let app = info("mas", "First App", #"{"description":"Line one\nLine two","version":"2.1","appStorePageURL":"https://apps.apple.com/app/id1"}"#)
    #expect(app?.summary == "Line one")
    #expect(app?.page?.absoluteString == "https://apps.apple.com/app/id1")
}

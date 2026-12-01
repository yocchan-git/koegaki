import XCTest
@testable import VoiceCore

final class ProfileResolverTests: XCTestCase {
    let config = VoiceConfig.default

    func testGitHubInBrowserByWindowTitle() {
        let ctx = AppContext(appName: "Google Chrome", bundleID: "com.google.Chrome", windowTitle: "Fix login bug by foo · Pull Request #12 · org/repo · GitHub")
        XCTAssertEqual(ProfileResolver.resolve(ctx, config: config).id, "github")
    }

    func testChatworkInBrowserByWindowTitle() {
        let ctx = AppContext(appName: "Google Chrome", bundleID: "com.google.Chrome", windowTitle: "Chatwork - 案件A")
        XCTAssertEqual(ProfileResolver.resolve(ctx, config: config).id, "business_chat")
    }

    func testChatworkDesktopAppByName() {
        let ctx = AppContext(appName: "Chatwork", bundleID: "unknown.bundle", windowTitle: "")
        XCTAssertEqual(ProfileResolver.resolve(ctx, config: config).id, "business_chat")
    }

    func testLineByBundleID() {
        let ctx = AppContext(appName: "LINE", bundleID: "jp.naver.line.mac", windowTitle: "")
        XCTAssertEqual(ProfileResolver.resolve(ctx, config: config).id, "casual")
    }

    func testAppNamedOutlineIsNotTreatedAsLine() {
        let ctx = AppContext(appName: "Outline", bundleID: "com.example.outline", windowTitle: "")
        XCTAssertEqual(ProfileResolver.resolve(ctx, config: config).id, "default")
    }

    func testTerminalIsAIAgent() {
        let ctx = AppContext(appName: "Terminal", bundleID: "com.apple.Terminal", windowTitle: "zsh")
        XCTAssertEqual(ProfileResolver.resolve(ctx, config: config).id, "ai_agent")
    }

    func testUnknownAppFallsBackToDefault() {
        let ctx = AppContext(appName: "メモ", bundleID: "com.apple.Notes", windowTitle: "買い物")
        XCTAssertEqual(ProfileResolver.resolve(ctx, config: config).id, "default")
    }

    func testRuleWithoutConditionsNeverMatches() {
        XCTAssertFalse(ContextRule(profileID: "x").matches(AppContext(appName: "A", bundleID: "b", windowTitle: "c")))
        XCTAssertFalse(ContextRule(profileID: "x", appNameContains: [""]).matches(AppContext(appName: "A")))
    }

    func testAllNonEmptyConditionsMustMatch() {
        let rule = ContextRule(profileID: "x", appNameContains: ["Chrome"], windowTitleContains: ["GitHub"])
        XCTAssertTrue(rule.matches(AppContext(appName: "Google Chrome", windowTitle: "repo · GitHub")))
        XCTAssertFalse(rule.matches(AppContext(appName: "Safari", windowTitle: "repo · GitHub")))
    }

    func testRuleReferencingMissingProfileIsSkipped() {
        var cfg = config
        cfg.rules.insert(ContextRule(profileID: "missing", windowTitleContains: ["GitHub"]), at: 0)
        let ctx = AppContext(appName: "Safari", windowTitle: "GitHub")
        XCTAssertEqual(ProfileResolver.resolve(ctx, config: cfg).id, "github")
    }

    func testConfigRoundTripAndOmittedRuleKeys() throws {
        let data = try config.encodedJSON()
        XCTAssertEqual(try VoiceConfig.decode(from: data), config)

        let handWritten = """
        {"defaultProfileID":"default",
         "profiles":[{"id":"default","name":"標準","instructions":"普通に"}],
         "rules":[{"profileID":"default","windowTitleContains":["Notion"]}],
         "dictionary":[{"written":"Notion"}]}
        """
        let decoded = try VoiceConfig.decode(from: Data(handWritten.utf8))
        XCTAssertEqual(decoded.rules.first?.appNameContains, [])
        XCTAssertEqual(decoded.dictionary.first?.spoken, [])
    }
}

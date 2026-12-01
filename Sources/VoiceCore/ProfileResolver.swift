import Foundation

public enum ProfileResolver {
    /// 入力先アプリに合う文体を選ぶ。どのルールにも当たらなければ defaultProfileID の文体。
    public static func resolve(_ context: AppContext, config: VoiceConfig) -> StyleProfile {
        for rule in config.rules where rule.matches(context) {
            if let profile = config.profiles.first(where: { $0.id == rule.profileID }) {
                return profile
            }
        }
        return config.profiles.first(where: { $0.id == config.defaultProfileID }) ?? .fallback
    }
}

extension ContextRule {
    public func matches(_ context: AppContext) -> Bool {
        let appNames = appNameContains.filter { !$0.isEmpty }
        let bundles = bundleIDs.filter { !$0.isEmpty }
        let titles = windowTitleContains.filter { !$0.isEmpty }
        if appNames.isEmpty && bundles.isEmpty && titles.isEmpty { return false }

        func contains(_ needles: [String], in haystack: String) -> Bool {
            needles.isEmpty || needles.contains { haystack.localizedCaseInsensitiveContains($0) }
        }
        let bundleOK = bundles.isEmpty
            || bundles.contains { $0.caseInsensitiveCompare(context.bundleID) == .orderedSame }

        return contains(appNames, in: context.appName)
            && bundleOK
            && contains(titles, in: context.windowTitle)
    }
}

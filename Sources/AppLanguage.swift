import Foundation

enum AppLanguage: String, CaseIterable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    var name: String {
        switch self {
        case .english: return "English"
        case .simplifiedChinese: return "简体中文"
        }
    }

    private static let chineseBundle = Bundle(for: LanguageBundleToken.self)
        .url(forResource: "zh-Hans", withExtension: "lproj")
        .flatMap { Bundle(url: $0) }

    func text(_ key: String, _ arguments: CVarArg...) -> String {
        let format = self == .simplifiedChinese
            ? Self.chineseBundle?.localizedString(forKey: key, value: key, table: nil) ?? key
            : key
        return arguments.isEmpty ? format : String(format: format, arguments: arguments)
    }
}

private final class LanguageBundleToken: NSObject {}

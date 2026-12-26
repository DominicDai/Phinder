import Foundation

enum Language {
    static let key = "interfaceLanguage"
    static let current = UserDefaults.standard.string(forKey: key) == "zh-Hans" ? "zh-Hans" : "en"
    static let bundle = Bundle.main.url(forResource: current, withExtension: "lproj")
        .flatMap(Bundle.init(url:)) ?? .main

    static func select(_ code: String) {
        let defaults = UserDefaults.standard
        defaults.set(code, forKey: key)
        defaults.set([code], forKey: "AppleLanguages")
    }
}

func L(_ key: String) -> String {
    Language.bundle.localizedString(forKey: key, value: key, table: nil)
}

func LF(_ key: String, _ args: CVarArg...) -> String {
    String(format: L(key), arguments: args)
}

import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments[1])
func strings(_ language: String) throws -> [String: String] {
    let folder = root.appendingPathComponent(language + ".lproj")
    let data = try Data(contentsOf: folder.appendingPathComponent("Localizable.strings"))
    let table = try PropertyListDecoder().decode([String: String].self, from: data)
    let bundle = Bundle(url: folder)!
    for (key, value) in table {
        precondition(!value.isEmpty && bundle.localizedString(forKey: key, value: "?", table: nil) == value, key)
    }
    return table
}
let en = try strings("en")
let zh = try strings("zh-Hans")
precondition(en.keys == zh.keys && zh["Documents"] == "文稿" && en["Language"] == "Language")
for (key, value) in zh {
    func formats(_ s: String) -> [String] {
        s.matches(of: #/%(?:@|d|%|\.0f|\.3g)/#).map { String($0.output) }
    }
    precondition(formats(key) == formats(value), key)
}
print("PASS", en.count, "English and Chinese entries and format placeholders")

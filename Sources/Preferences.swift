import SwiftUI

enum Preference {
    static let counts = "browser.showFilterCounts"
    static let hover = "browser.videoHover"
    static let quality = "export.defaultQuality"
}

enum CompressionQuality: Int, CaseIterable {
    case compact, balanced, high

    var title: String {
        switch self {
        case .compact: "大幅压缩"
        case .balanced: "平衡"
        case .high: "高质量"
        }
    }
}

struct Preferences: View {
    @AppStorage(Preference.counts) private var counts = true
    @AppStorage(Preference.hover) private var hover = true
    @AppStorage(Preference.quality) private var quality = CompressionQuality.balanced

    var body: some View {
        Form {
            Section("浏览") {
                Toggle("在筛选项中显示文件数量", isOn: $counts)
                Toggle("悬停在视频缩略图上时预览", isOn: $hover)
            }
            Section {
                Picker("默认压缩画质", selection: $quality) {
                    ForEach(CompressionQuality.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } header: {
                Text("视频")
            } footer: {
                Text("下次打开视频工作台时生效，仍可为单次任务调整画质。")
            }
            HStack {
                Spacer()
                Button("恢复默认设置") {
                    counts = true
                    hover = true
                    quality = .balanced
                }
                .disabled(counts && hover && quality == .balanced)
            }.listRowBackground(Color.clear)
        }
        .formStyle(.grouped)
        .frame(width: 430)
        .frame(height: 310)
    }
}

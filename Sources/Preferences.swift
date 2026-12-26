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
        case .compact: L("Smallest Size")
        case .balanced: L("Balanced")
        case .high: L("High Quality")
        }
    }
}

struct Preferences: View {
    let canRestart: @MainActor () -> Bool
    @AppStorage(Preference.counts) private var counts = true
    @AppStorage(Preference.hover) private var hover = true
    @AppStorage(Preference.quality) private var quality = CompressionQuality.balanced

    @AppStorage(Language.key) private var language = "en"
    @State private var prompt = false
    @State private var error = ""

    var body: some View {
        Form {
            Section(L("General")) {
                Picker(L("Language"), selection: $language) {
                    Text(verbatim: "English").tag("en")
                    Text(verbatim: "简体中文").tag("zh-Hans")
                }
                if language != Language.current {
                    Button(L("Restart Now")) { prompt = true }
                }
            }
            Section(L("Browsing")) {
                Toggle(L("Show file counts in filters"), isOn: $counts)
                Toggle(L("Preview videos on hover"), isOn: $hover)
            }
            Section {
                Picker(L("Default compression quality"), selection: $quality) {
                    ForEach(CompressionQuality.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } header: {
                Text(L("Videos"))
            } footer: {
                Text(L("Applies when you next open Video Workshop. You can still change quality for each job."))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(L("Restore Defaults")) {
                    language = "en"
                    counts = true
                    hover = true
                    quality = .balanced
                }
                .disabled(language == "en" && counts && hover && quality == .balanced)
            }.listRowBackground(Color.clear)
        }
        .formStyle(.grouped)
        .frame(minWidth: 440, idealWidth: 460, maxWidth: 480, minHeight: 420, idealHeight: 460)
        .onChange(of: language) {
            Language.select(language)
            prompt = language != Language.current
        }
        .alert(L("Restart Phinder to apply the new language."), isPresented: $prompt) {
            Button(L("Later"), role: .cancel) {}
            Button(L("Restart Now")) { restart() }
        }
        .alert(L("Notice"), isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) {
            Button(L("OK")) {}
        } message: { Text(error) }
    }

    private func restart() {
        DispatchQueue.main.async {
            guard canRestart() else {
                error = L("Finish active tasks and close sheets before restarting.")
                return
            }
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { app, failure in
                Task { @MainActor in
                    if app != nil { NSApp.terminate(nil) }
                    else { error = failure?.localizedDescription ?? L("Notice") }
                }
            }
        }
    }
}

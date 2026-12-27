import SwiftUI

enum Preference {
    static let reopen = "browser.reopen"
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
    var saveSession: @MainActor () -> Void = {}
    @AppStorage(Preference.reopen) private var reopen = true
    @AppStorage(Preference.counts) private var counts = true
    @AppStorage(Preference.hover) private var hover = true
    @AppStorage(Preference.quality) private var quality = CompressionQuality.balanced

    @AppStorage(Language.key) private var language = "en"
    @State private var prompt = false
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Language")).font(.headline)
            Picker(L("Language"), selection: $language) {
                Text(verbatim: "English").tag("en")
                Text(verbatim: "简体中文").tag("zh-Hans")
            }.labelsHidden().pickerStyle(.segmented)
            if language != Language.current {
                Button(L("Restart Now")) { prompt = true }
            }
            Divider()
            Text(L("Browsing")).font(.headline)
            Toggle(L("Reopen windows on launch"),isOn:$reopen)
                .help(L("Turn off to clear saved windows and start in Home."))
            Toggle(L("Show file counts in filters"), isOn: $counts)
            Toggle(L("Preview videos on hover"), isOn: $hover)
            Divider()
            Text(L("Default compression quality")).font(.headline)
            Picker(L("Default compression quality"), selection: $quality) {
                ForEach(CompressionQuality.allCases, id: \.self) { Text($0.title).tag($0) }
            }.labelsHidden().frame(maxWidth: .infinity)
            Text(L("Applies when you next open Video Workshop. You can still change quality for each job."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Button(L("Restore Defaults")) {
                language = "en"
                reopen = true
                counts = true
                hover = true
                quality = .balanced
            }
            .disabled(language == "en" && reopen && counts && hover && quality == .balanced)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .toggleStyle(.checkbox)
        .controlSize(.regular)
        .padding(.horizontal,18).padding(.vertical,14)
        .frame(width: 260)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of:reopen) { saveSession() }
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
            saveSession()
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

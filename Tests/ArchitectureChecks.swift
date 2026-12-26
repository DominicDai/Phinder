import Foundation

@main struct ArchitectureChecks {
    static func main() {
        let arm = NSNumber(value: CPU_TYPE_ARM64)
        let intel = NSNumber(value: CPU_TYPE_X86_64)
        precondition(Architecture.package([arm]).contains("arm64"))
        precondition(Architecture.package([intel]).contains("x86_64"))
        precondition(Architecture.package([intel, arm]).contains("Universal 2"))
        precondition(Architecture.package(nil).contains("Unknown"))
        #if arch(arm64)
        precondition(Architecture.running.contains("arm64 native"))
        #elseif arch(x86_64)
        precondition(Architecture.running.contains("x86_64"))
        if CommandLine.arguments.contains("--translated") {
            precondition(Architecture.running.contains("Rosetta"))
        }
        #endif
        if let path = CommandLine.arguments.first(where: { $0.hasSuffix(".app") }) {
            let package = Architecture.package(Bundle(path: path)?.executableArchitectures)
            precondition(package.contains("Universal 2"))
            print(package)
        }
        print("PASS", Architecture.running)
    }
}

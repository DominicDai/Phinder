import Foundation
import Darwin

enum Architecture {
    static func package(_ architectures: [NSNumber]?) -> String {
        let types = Set((architectures ?? []).map(\.int32Value))
        switch (types.contains(CPU_TYPE_ARM64), types.contains(CPU_TYPE_X86_64)) {
        case (true, true): return L("Universal 2 (Apple Silicon and Intel)")
        case (true, false): return L("Apple Silicon (arm64)")
        case (false, true): return L("Intel (x86_64)")
        default: return L("Unknown package architecture")
        }
    }

    static var running: String {
        #if arch(arm64)
        return L("Apple Silicon · arm64 native")
        #elseif arch(x86_64)
        var translated: Int32 = 0
        var size = MemoryLayout.size(ofValue: translated)
        let status = sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0)
        if status == 0 && translated == 1 {
            return L("Intel (x86_64) · Rosetta")
        }
        guard status == 0 || errno == ENOENT else { return L("Intel (x86_64)") }
        return L("Intel · x86_64 native")
        #else
        return L("Unknown runtime architecture")
        #endif
    }
}

import Foundation
import Darwin

enum Architecture {
    static func package(_ architectures: [NSNumber]?) -> String {
        let types = Set((architectures ?? []).map(\.int32Value))
        switch (types.contains(CPU_TYPE_ARM64), types.contains(CPU_TYPE_X86_64)) {
        case (true, true): return "Universal 2 通用版（M 系列与 Intel）"
        case (true, false): return "Apple Silicon 版（arm64）"
        case (false, true): return "Intel 版（x86_64）"
        default: return "未识别安装包架构"
        }
    }

    static var running: String {
        #if arch(arm64)
        return "Apple Silicon（M 系列）· arm64 原生"
        #elseif arch(x86_64)
        var translated: Int32 = 0
        var size = MemoryLayout.size(ofValue: translated)
        let status = sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0)
        if status == 0 && translated == 1 {
            return "Intel（x86_64）· Rosetta 转译"
        }
        guard status == 0 || errno == ENOENT else { return "Intel（x86_64）" }
        return "Intel（英特尔）· x86_64 原生"
        #else
        return "未识别运行架构"
        #endif
    }
}

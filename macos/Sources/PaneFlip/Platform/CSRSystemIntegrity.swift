import Foundation
import PaneFlipCore

/// Reads the configuration word of the System Integrity Protection from the system. The call is found at run time: it is in the system's own library but not in the SDK's headers.
struct CSRSystemIntegrity: SystemIntegrityReading {
    private typealias ActiveConfig = @convention(c) (UnsafeMutablePointer<UInt32>) -> Int32

    func read() -> SystemIntegrity? {
        #if DEBUG
        // For seeing the closed gate on a Mac where the protection is off: `defaults write <bundle id> debugPretendSIPOn -bool YES`, then start again.
        if UserDefaults.standard.bool(forKey: "debugPretendSIPOn") { return SystemIntegrity(config: 0) }
        #endif
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "csr_get_active_config") else { return nil }   // RTLD_DEFAULT
        var config: UInt32 = 0
        guard unsafeBitCast(symbol, to: ActiveConfig.self)(&config) == 0 else { return nil }
        return SystemIntegrity(config: config)
    }

    func bootArguments() -> String? {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "debugPretendSIPOn") { return "" }
        #endif
        var size = 0
        guard sysctlbyname("kern.bootargs", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootargs", &bytes, &size, nil, 0) == 0 else { return nil }
        return String(cString: bytes)
    }
}

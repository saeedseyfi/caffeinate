import Foundation
import IOKit.pwr_mgt
import Darwin

/// Thin wrapper over macOS power assertions (what `caffeinate` itself uses).
/// Assertions are owned by this process, so macOS drops them automatically if the app quits or crashes.
enum Power {
    static func hold(_ type: String) -> IOPMAssertionID? {
        var id = IOPMAssertionID(0)
        let r = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                            "Caffeinate menu bar app" as CFString, &id)
        return r == kIOReturnSuccess ? id : nil
    }

    static func release(_ id: IOPMAssertionID) { IOPMAssertionRelease(id) }

    /// Every process's current assertions — one IPC call, no subprocesses.
    static func snapshot() -> [Int32: [[String: Any]]] {
        var out: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&out) == kIOReturnSuccess,
              let dict = out?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [:] }
        return Dictionary(uniqueKeysWithValues: dict.map { ($0.key.int32Value, $0.value) })
    }

    /// Who a PID is right now. Used to make sure we signal the same process we listed, not a reused PID.
    struct Identity: Equatable {
        let uid: uid_t
        let name: String
        let startSec: UInt64
        let startUsec: UInt64
    }

    static func identity(of pid: Int32) -> Identity? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        let name = withUnsafeBytes(of: info.pbi_comm) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return Identity(uid: info.pbi_uid, name: name, startSec: info.pbi_start_tvsec, startUsec: info.pbi_start_tvusec)
    }
}

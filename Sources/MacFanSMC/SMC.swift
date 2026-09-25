import Foundation
import IOKit

// AppleSMC user-client bridge: read/write 4-char SMC keys.
//
// The request struct must match the kernel driver's layout byte for byte,
// including the padding after keyInfo. A wrong layout makes the driver
// reject calls, sometimes with kIOReturnNotPrivileged even for root,
// which looks like a missing privilege but is really a malformed struct.
public enum SMCError: Error, CustomStringConvertible, Sendable {
    case serviceNotFound
    case openFailed(kern_return_t)
    case ioFailed(kern_return_t)
    case notPrivileged
    case firmware(UInt8)
    case badKey(String)
    case badType(String)
    case badSize(expected: Int, got: Int)

    public var description: String {
        switch self {
        case .serviceNotFound: return "AppleSMC service not found"
        case .openFailed(let r): return "IOServiceOpen failed: 0x\(String(UInt32(bitPattern: r), radix: 16))"
        case .ioFailed(let r): return "IOConnectCallStructMethod failed: 0x\(String(UInt32(bitPattern: r), radix: 16))"
        case .notPrivileged: return "SMC access denied; re-run under sudo"
        case .firmware(0x84): return "SMC error 0x84 (key not found)"
        case .firmware(0x86): return "SMC error 0x86 (key is read-only)"
        case .firmware(let c): return "SMC error 0x\(String(c, radix: 16))"
        case .badKey(let k): return "SMC key must be 4 ASCII chars, got \(k.debugDescription)"
        case .badType(let t): return "unsupported SMC type \(t.debugDescription)"
        case .badSize(let e, let g): return "expected \(e) bytes, got \(g)"
        }
    }
}

private let smcSelector: UInt32 = 2

private enum SMCCommand: UInt8 {
    case readBytes = 5
    case writeBytes = 6
    case readIndex = 8
    case readKeyInfo = 9
}

public struct SMCKeyInfoData {
    public var dataSize: UInt32 = 0
    public var dataType: UInt32 = 0
    public var dataAttributes: UInt8 = 0
    public init() {}
}

public struct SMCParam {
    public var key: UInt32 = 0
    public var versMajor: UInt8 = 0
    public var versMinor: UInt8 = 0
    public var versBuild: UInt8 = 0
    public var versReserved: UInt8 = 0
    public var versRelease: UInt16 = 0
    public var limitVersion: UInt16 = 0
    public var limitLength: UInt16 = 0
    public var limitCPU: UInt32 = 0
    public var limitGPU: UInt32 = 0
    public var limitMemory: UInt32 = 0
    public var keyInfo = SMCKeyInfoData()
    public var padding: UInt16 = 0
    public var result: UInt8 = 0
    public var status: UInt8 = 0
    public var data8: UInt8 = 0
    public var data32: UInt32 = 0
    public var bytes: (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    ) = (
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    )
    public init() {}
}

public func smcFourCC(_ s: String) throws -> UInt32 {
    let b = Array(s.utf8)
    guard b.count == 4 else { throw SMCError.badKey(s) }
    return (UInt32(b[0]) << 24) | (UInt32(b[1]) << 16) | (UInt32(b[2]) << 8) | UInt32(b[3])
}

public func smcFourCCString(_ v: UInt32) -> String {
    let b: [UInt8] = [
        UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF),
        UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF),
    ]
    return String(bytes: b, encoding: .ascii) ?? "????"
}

private let iorNotPrivileged = kern_return_t(bitPattern: 0xE00002C2)

/// Thin synchronous wrapper around the AppleSMC IOService.
public final class SMCConnection: @unchecked Sendable {
    private var conn: io_connect_t = 0

    public init() throws {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard svc != 0 else { throw SMCError.serviceNotFound }
        defer { IOObjectRelease(svc) }
        let rc = IOServiceOpen(svc, mach_task_self_, 0, &conn)
        guard rc == kIOReturnSuccess else { throw SMCError.openFailed(rc) }
    }

    deinit {
        if conn != 0 { IOServiceClose(conn) }
    }

    private func call(_ input: SMCParam) throws -> SMCParam {
        var input = input
        var output = SMCParam()
        var outSize = MemoryLayout<SMCParam>.stride
        let rc = IOConnectCallStructMethod(
            conn, smcSelector,
            &input, MemoryLayout<SMCParam>.stride,
            &output, &outSize
        )
        if rc == iorNotPrivileged { throw SMCError.notPrivileged }
        guard rc == kIOReturnSuccess else { throw SMCError.ioFailed(rc) }
        if output.result != 0 { throw SMCError.firmware(output.result) }
        return output
    }

    /// Raw key lookup; throws firmware(0x84) when the key is absent.
    public func keyInfo(_ key: String) throws -> (size: UInt32, type: UInt32) {
        var p = SMCParam()
        p.key = try smcFourCC(key)
        p.data8 = SMCCommand.readKeyInfo.rawValue
        let r = try call(p)
        return (r.keyInfo.dataSize, r.keyInfo.dataType)
    }

    public func hasKey(_ key: String) -> Bool {
        (try? keyInfo(key)) != nil
    }

    public func read(_ key: String) throws -> (bytes: [UInt8], type: String) {
        let info = try keyInfo(key)
        var p = SMCParam()
        p.key = try smcFourCC(key)
        p.keyInfo.dataSize = info.size
        p.keyInfo.dataType = info.type
        p.data8 = SMCCommand.readBytes.rawValue
        let r = try call(p)
        let n = max(0, min(32, Int(info.size)))
        let bytes = withUnsafeBytes(of: r.bytes) { Array($0.prefix(n)) }
        return (bytes, smcFourCCString(info.type))
    }

    public func write(_ key: String, bytes: [UInt8]) throws {
        let info = try keyInfo(key)
        guard bytes.count == Int(info.size) else {
            throw SMCError.badSize(expected: Int(info.size), got: bytes.count)
        }
        var p = SMCParam()
        p.key = try smcFourCC(key)
        p.keyInfo.dataSize = info.size
        p.keyInfo.dataType = info.type
        p.data8 = SMCCommand.writeBytes.rawValue
        withUnsafeMutableBytes(of: &p.bytes) { dst in
            for (i, b) in bytes.enumerated() where i < 32 { dst[i] = b }
        }
        _ = try call(p)
    }

    public func readUInt8(_ key: String) throws -> UInt8 {
        let (b, _) = try read(key)
        guard b.count >= 1 else { throw SMCError.badSize(expected: 1, got: b.count) }
        return b[0]
    }

    /// Enumerate every key in the SMC table via #KEY count + readIndex.
    public func enumerateKeys() -> [String] {
        guard let (countBytes, _) = try? read("#KEY"), countBytes.count >= 4 else { return [] }
        let total = (UInt32(countBytes[0]) << 24) | (UInt32(countBytes[1]) << 16)
            | (UInt32(countBytes[2]) << 8) | UInt32(countBytes[3])
        guard total > 0, total < 100_000 else { return [] }
        var out: [String] = []
        out.reserveCapacity(Int(total))
        for i in 0..<total {
            var p = SMCParam()
            p.data8 = SMCCommand.readIndex.rawValue
            p.data32 = i
            guard let r = try? call(p) else { continue }
            out.append(smcFourCCString(r.key))
        }
        return out
    }
}

// MARK: - Value codecs

/// sp78: big-endian signed 8.8 fixed point, the usual SMC temperature type.
public func decodeSP78(_ b: [UInt8]) -> Double? {
    guard b.count >= 2 else { return nil }
    let raw = Int16(bitPattern: (UInt16(b[0]) << 8) | UInt16(b[1]))
    return Double(raw) / 256.0
}

/// fpe2: big-endian unsigned 14.2 fixed point (Intel fan RPMs).
public func decodeFPE2(_ b: [UInt8]) -> Double? {
    guard b.count >= 2 else { return nil }
    return Double((UInt16(b[0]) << 8) | UInt16(b[1])) / 4.0
}

public func encodeFPE2(_ v: Double) -> [UInt8] {
    let raw = UInt16(max(0, min(Double(UInt16.max) / 4.0, v)) * 4.0)
    return [UInt8(raw >> 8), UInt8(raw & 0xFF)]
}

/// flt: little-endian IEEE-754 float32 (Apple Silicon fan RPMs).
public func decodeFLT(_ b: [UInt8]) -> Double? {
    guard b.count >= 4 else { return nil }
    let raw = (UInt32(b[3]) << 24) | (UInt32(b[2]) << 16) | (UInt32(b[1]) << 8) | UInt32(b[0])
    return Double(Float(bitPattern: raw))
}

public func encodeFLT(_ v: Double) -> [UInt8] {
    let raw = Float(v).bitPattern
    return [UInt8(raw & 0xFF), UInt8((raw >> 8) & 0xFF), UInt8((raw >> 16) & 0xFF), UInt8((raw >> 24) & 0xFF)]
}

/// Decode an RPM value from raw bytes of a known SMC type.
public func decodeRPM(bytes: [UInt8], type: String) -> Double? {
    switch type {
    case "flt ": return decodeFLT(bytes)
    case "fpe2", "fp2e": return decodeFPE2(bytes)
    default: return nil
    }
}

public func encodeRPM(_ v: Double, type: String) -> [UInt8]? {
    switch type {
    case "flt ": return encodeFLT(v)
    case "fpe2", "fp2e": return encodeFPE2(v)
    default: return nil
    }
}

/// Decode a temperature value from raw bytes of a known SMC type.
public func decodeTemp(bytes: [UInt8], type: String) -> Double? {
    switch type {
    case "sp78": return decodeSP78(bytes)
    case "flt ": return decodeFLT(bytes)
    default: return nil
    }
}

/// Sanity window for a plausible die temperature reading.
public func isPlausibleTemp(_ c: Double) -> Bool { c > 5.0 && c < 125.0 }

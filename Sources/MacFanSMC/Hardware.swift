import Foundation

// Hardware knowledge: per-SoC temperature keys and fan discovery.
// Apple renames SMC temp keys every SoC generation, so the catalog is
// keyed by hw.model prefix and every entry is probed, never assumed.

public struct TempSensor: Sendable {
    public let key: String
    public let label: String
    public init(key: String, label: String) { self.key = key; self.label = label }
}

public enum SensorCatalog {
    public static let m1BaseCPU: [TempSensor] = [
        TempSensor(key: "Te0a", label: "CPU E-core 1"),
        TempSensor(key: "Te3a", label: "CPU E-core 2"),
        TempSensor(key: "Tp2a", label: "CPU P-core 1"),
        TempSensor(key: "Tp3a", label: "CPU P-core 2"),
        TempSensor(key: "Tp4a", label: "CPU P-core 3"),
        TempSensor(key: "Tp5a", label: "CPU P-core 4"),
        TempSensor(key: "Tp7a", label: "CPU P-core 5"),
        TempSensor(key: "Tp8a", label: "CPU P-core 6"),
        TempSensor(key: "Tp9a", label: "CPU P-core 7"),
        TempSensor(key: "Tc0a", label: "CPU Core 1"),
        TempSensor(key: "Tc7a", label: "CPU Core 2"),
        TempSensor(key: "Tc8a", label: "CPU Core 3"),
        TempSensor(key: "Tc9a", label: "CPU Core 4"),
        TempSensor(key: "Tcaa", label: "CPU Core 5"),
    ]
    public static let m1ProMaxCPU: [TempSensor] = [
        TempSensor(key: "Tp09", label: "CPU E-core 1"),
        TempSensor(key: "Tp0T", label: "CPU E-core 2"),
        TempSensor(key: "Tp01", label: "CPU P-core 1"),
        TempSensor(key: "Tp05", label: "CPU P-core 2"),
        TempSensor(key: "Tp0D", label: "CPU P-core 3"),
        TempSensor(key: "Tp0H", label: "CPU P-core 4"),
        TempSensor(key: "Tp0L", label: "CPU P-core 5"),
        TempSensor(key: "Tp0P", label: "CPU P-core 6"),
        TempSensor(key: "Tp0X", label: "CPU P-core 7"),
        TempSensor(key: "Tp0b", label: "CPU P-core 8"),
    ]
    public static let m1CPU: [TempSensor] = m1ProMaxCPU + m1BaseCPU
    public static let m1GPU: [TempSensor] = [
        TempSensor(key: "Tg05", label: "GPU 1"),
        TempSensor(key: "Tg0D", label: "GPU 2"),
        TempSensor(key: "Tg0L", label: "GPU 3"),
        TempSensor(key: "Tg0T", label: "GPU 4"),
        TempSensor(key: "Tg1b", label: "GPU alt 1"),
        TempSensor(key: "Tg4b", label: "GPU alt 2"),
    ]
    public static let m2CPU: [TempSensor] = [
        TempSensor(key: "Tp1h", label: "CPU E-core 1"),
        TempSensor(key: "Tp1t", label: "CPU E-core 2"),
        TempSensor(key: "Tp1p", label: "CPU E-core 3"),
        TempSensor(key: "Tp1l", label: "CPU E-core 4"),
        TempSensor(key: "Tp01", label: "CPU P-core 1"),
        TempSensor(key: "Tp05", label: "CPU P-core 2"),
        TempSensor(key: "Tp09", label: "CPU P-core 3"),
        TempSensor(key: "Tp0D", label: "CPU P-core 4"),
        TempSensor(key: "Tp0X", label: "CPU P-core 5"),
        TempSensor(key: "Tp0b", label: "CPU P-core 6"),
        TempSensor(key: "Tp0f", label: "CPU P-core 7"),
        TempSensor(key: "Tp0j", label: "CPU P-core 8"),
    ]
    public static let m3m4CPU: [TempSensor] = [
        TempSensor(key: "Te05", label: "CPU E-core 1"),
        TempSensor(key: "Te0L", label: "CPU E-core 2"),
        TempSensor(key: "Te0P", label: "CPU E-core 3"),
        TempSensor(key: "Te0S", label: "CPU E-core 4"),
        TempSensor(key: "Tf04", label: "CPU P-core 1"),
        TempSensor(key: "Tf09", label: "CPU P-core 2"),
        TempSensor(key: "Tf0A", label: "CPU P-core 3"),
        TempSensor(key: "Tf0B", label: "CPU P-core 4"),
        TempSensor(key: "Tf0D", label: "CPU P-core 5"),
        TempSensor(key: "Tf0E", label: "CPU P-core 6"),
        TempSensor(key: "Tp01", label: "CPU P-core alt 1"),
        TempSensor(key: "Tp05", label: "CPU P-core alt 2"),
        TempSensor(key: "Tp09", label: "CPU P-core alt 3"),
        TempSensor(key: "Tp0D", label: "CPU P-core alt 4"),
    ]
    public static let m5CPU: [TempSensor] = [
        TempSensor(key: "Tp0O", label: "CPU P-core 1"),
        TempSensor(key: "Tp0R", label: "CPU P-core 2"),
        TempSensor(key: "Tp0U", label: "CPU P-core 3"),
        TempSensor(key: "Tp0X", label: "CPU P-core 4"),
        TempSensor(key: "Tp0a", label: "CPU P-core 5"),
        TempSensor(key: "Tp0d", label: "CPU P-core 6"),
        TempSensor(key: "Tp00", label: "CPU S-core 1"),
        TempSensor(key: "Tp04", label: "CPU S-core 2"),
    ]
    public static let intelCPU: [TempSensor] = [
        TempSensor(key: "TC0D", label: "CPU diode"),
        TempSensor(key: "TC0E", label: "CPU virtual"),
        TempSensor(key: "TC0F", label: "CPU filtered"),
        TempSensor(key: "TC0P", label: "CPU proximity"),
        TempSensor(key: "TCAD", label: "CPU package"),
    ]

    public static func cpuKeys(forModel model: String) -> [TempSensor] {
        if model.hasPrefix("Mac17") { return m5CPU + intelCPU }
        if model.hasPrefix("Mac16") { return m3m4CPU + intelCPU }
        if model.hasPrefix("Mac15") || model.hasPrefix("Mac14") { return m3m4CPU + intelCPU }
        if model.hasPrefix("Mac13") { return m2CPU + intelCPU }
        if model.hasPrefix("Mac12") || model.hasPrefix("MacBookPro18") || model.hasPrefix("MacBookPro17") || model.hasPrefix("MacBookAir10") || model.hasPrefix("Macmini9") || model.hasPrefix("iMac21") {
            return m1CPU + intelCPU
        }
        return m1CPU + m2CPU + m3m4CPU + m5CPU + intelCPU
    }

    public static func gpuKeys(forModel model: String) -> [TempSensor] {
        if model.hasPrefix("MacBookPro18") || model.hasPrefix("MacBookPro17") || model.hasPrefix("Mac12") || model.hasPrefix("MacBookAir10") || model.hasPrefix("Macmini9") || model.hasPrefix("iMac21") {
            return m1GPU
        }
        return m1GPU
    }
}

public func hardwareModel() -> String {
    var size = 0
    sysctlbyname("hw.model", nil, &size, nil, 0)
    var buf = [CChar](repeating: 0, count: size)
    sysctlbyname("hw.model", &buf, &size, nil, 0)
    return String(bytes: buf.prefix { $0 != 0 }.map { UInt8($0) }, encoding: .utf8) ?? ""
}

public struct TempReading: Sendable, Encodable {
    public let key: String
    public let label: String
    public let celsius: Double
    public init(key: String, label: String, celsius: Double) {
        self.key = key; self.label = label; self.celsius = celsius
    }
}

/// Read every CPU temp sensor that exists on this machine.
public func readCPUTemps(_ smc: SMCConnection) throws -> [TempReading] {
    let model = hardwareModel()
    var out: [TempReading] = []
    for s in SensorCatalog.cpuKeys(forModel: model) {
        guard let (bytes, type) = try? smc.read(s.key),
              let c = decodeTemp(bytes: bytes, type: type),
              isPlausibleTemp(c)
        else { continue }
        out.append(TempReading(key: s.key, label: s.label, celsius: c))
    }
    return out
}

public func readGPUTemps(_ smc: SMCConnection) throws -> [TempReading] {
    let model = hardwareModel()
    var out: [TempReading] = []
    for s in SensorCatalog.gpuKeys(forModel: model) {
        guard let (bytes, type) = try? smc.read(s.key),
              let c = decodeTemp(bytes: bytes, type: type),
              isPlausibleTemp(c)
        else { continue }
        out.append(TempReading(key: s.key, label: s.label, celsius: c))
    }
    return out
}

/// The hottest CPU reading, the single input the auto-boost loop uses.
public func hottestCPU(_ readings: [TempReading]) -> TempReading? {
    readings.max(by: { $0.celsius < $1.celsius })
}

// MARK: - Fans

public struct FanStatus: Sendable, Encodable {
    public let index: Int
    public let mode: String // "auto" | "forced" | "unknown"
    public let actualRPM: Int
    public let targetRPM: Int
    public let minRPM: Int
    public let maxRPM: Int
    public let modeKey: String?
    public init(index: Int, mode: String, actualRPM: Int, targetRPM: Int, minRPM: Int, maxRPM: Int, modeKey: String?) {
        self.index = index; self.mode = mode
        self.actualRPM = actualRPM; self.targetRPM = targetRPM
        self.minRPM = minRPM; self.maxRPM = maxRPM; self.modeKey = modeKey
    }

    enum CodingKeys: String, CodingKey {
        case index, mode
        case actualRPM = "actual_rpm"
        case targetRPM = "target_rpm"
        case minRPM = "min_rpm"
        case maxRPM = "max_rpm"
        case modeKey = "mode_key"
    }
}

/// Mode-key spelling differs by generation; Apple Silicon uses lowercase.
public func modeKeyCandidates(_ i: Int) -> [String] { ["F\(i)md", "F\(i)Md"] }

public func resolveModeKey(_ smc: SMCConnection, _ i: Int) -> String? {
    for c in modeKeyCandidates(i) {
        if smc.hasKey(c) { return c }
    }
    return nil
}

public func readFanRPM(_ smc: SMCConnection, _ key: String) -> Double? {
    guard let (bytes, type) = try? smc.read(key) else { return nil }
    return decodeRPM(bytes: bytes, type: type)
}

/// Discover fans by probing F<n>Ac tach keys. FNum is missing on some
/// Apple Silicon machines that do have fans, so a probe loop is used.
public func readFans(_ smc: SMCConnection) -> [FanStatus] {
    var out: [FanStatus] = []
    for i in 0..<8 {
        guard let actual = readFanRPM(smc, "F\(i)Ac") else { break }
        let mn = readFanRPM(smc, "F\(i)Mn") ?? 0
        let mx = readFanRPM(smc, "F\(i)Mx") ?? 0
        let tg = readFanRPM(smc, "F\(i)Tg") ?? actual
        let mk = resolveModeKey(smc, i)
        let md: UInt8? = mk.flatMap { try? smc.readUInt8($0) }
        out.append(FanStatus(
            index: i,
            mode: md == nil ? "unknown" : (md == 1 ? "forced" : "auto"),
            actualRPM: Int(actual.rounded()),
            targetRPM: Int(tg.rounded()),
            minRPM: Int(mn.rounded()),
            maxRPM: Int(mx.rounded()),
            modeKey: mk
        ))
    }
    return out
}

// MARK: - One-shot hardware probe

public struct HardwareProbe: Sendable, Encodable {
    public let model: String
    public let fanCountSMC: Int?
    public let fans: [FanStatus]
    public let ftstPresent: Bool
    public let cpuTemps: [TempReading]
    public let gpuTemps: [TempReading]
    public let hottestCPU: TempReading?
    public let isRoot: Bool

    enum CodingKeys: String, CodingKey {
        case model
        case fanCountSMC = "fan_count_smc"
        case fans
        case ftstPresent = "ftst_present"
        case cpuTemps = "cpu_temps"
        case gpuTemps = "gpu_temps"
        case hottestCPU = "hottest_cpu"
        case isRoot = "is_root"
    }
}

public func probeHardware(_ smc: SMCConnection) -> HardwareProbe {
    let fans = readFans(smc)
    let cpu = (try? readCPUTemps(smc)) ?? []
    let gpu = (try? readGPUTemps(smc)) ?? []
    let fnum: Int? = (try? smc.readUInt8("FNum")).map { Int($0) }
    return HardwareProbe(
        model: hardwareModel(),
        fanCountSMC: fnum,
        fans: fans,
        ftstPresent: smc.hasKey("Ftst"),
        cpuTemps: cpu,
        gpuTemps: gpu,
        hottestCPU: hottestCPU(cpu),
        isRoot: getuid() == 0
    )
}

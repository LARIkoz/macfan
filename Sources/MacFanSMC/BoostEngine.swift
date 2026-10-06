import Foundation

// Pure auto-boost decision logic. No SMC calls here so the whole policy
// is unit-testable: trigger at/above XX, then hold until the temperature
// falls to YY. The N-minute clock is only a sensor-loss cap: a real
// reading still above YY keeps the fans, so a hot CPU is not handed
// back to macOS on a timer.

public struct BoostConfig: Sendable, Encodable {
    public var triggerC: Double
    public var releaseC: Double
    /// How long a boost may continue with no temperature reading.
    /// A live reading above release ignores this clock.
    public var maxBoostSeconds: TimeInterval
    public var pollSeconds: TimeInterval
    /// Boost RPM; nil means each fan's own maximum.
    public var boostRPM: Double?

    public init(triggerC: Double = 70, releaseC: Double = 60, maxBoostSeconds: TimeInterval = 120,
                pollSeconds: TimeInterval = 1, boostRPM: Double? = nil) {
        self.triggerC = triggerC
        self.releaseC = releaseC
        self.maxBoostSeconds = maxBoostSeconds
        self.pollSeconds = pollSeconds
        self.boostRPM = boostRPM
    }

    public enum ValidationError: Error, CustomStringConvertible, Sendable {
        case releaseNotBelowTrigger
        case nonPositiveTimeout
        public var description: String {
            switch self {
            case .releaseNotBelowTrigger: return "release temp must be below trigger temp"
            case .nonPositiveTimeout: return "sensor-loss cap must be positive"
            }
        }
    }

    public func validated() throws -> BoostConfig {
        guard releaseC < triggerC else { throw ValidationError.releaseNotBelowTrigger }
        guard maxBoostSeconds > 0 else { throw ValidationError.nonPositiveTimeout }
        return self
    }
}

public enum BoostPhase: Sendable, Equatable {
    case idle
    case boosting(since: Date)
}

public enum BoostAction: Sendable, Equatable {
    case none
    case startBoost
    case keepBoost
    case stopBoost(reason: String)
}

public struct BoostTick: Sendable {
    public let phase: BoostPhase
    public let action: BoostAction
    public init(phase: BoostPhase, action: BoostAction) {
        self.phase = phase; self.action = action
    }
}

/// One policy step. A nil temp means the sensor read failed; the engine
/// never starts a boost blind and never stops one on a transient gap.
public func boostNext(tempC: Double?, now: Date, phase: BoostPhase, config: BoostConfig) -> BoostTick {
    switch phase {
    case .idle:
        guard let t = tempC, t >= config.triggerC else {
            return BoostTick(phase: .idle, action: .none)
        }
        return BoostTick(phase: .boosting(since: now), action: .startBoost)
    case .boosting(let since):
        if let t = tempC {
            if t <= config.releaseC {
                return BoostTick(phase: .idle, action: .stopBoost(reason: "cooled to \(String(format: "%.1f", t))C"))
            }
            // A known hot reading holds. Stopping here on the clock is what
            // returned the fans to macOS at 65–70°C during real load.
            return BoostTick(phase: .boosting(since: since), action: .keepBoost)
        }
        if now.timeIntervalSince(since) >= config.maxBoostSeconds {
            return BoostTick(phase: .idle, action: .stopBoost(reason: "timeout \(Int(config.maxBoostSeconds))s"))
        }
        return BoostTick(phase: .boosting(since: since), action: .keepBoost)
    }
}

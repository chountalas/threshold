import Foundation

public enum Verdict: String, Codable, Equatable, Sendable {
    case autoApply = "auto_apply"
    case routeToHuman = "route_to_human"
    case autoReject = "auto_reject"
}

public enum RuleForce: String, Codable, Equatable, CaseIterable, Sendable {
    case routeToHuman = "route_to_human"
    case autoReject = "auto_reject"
}

public enum Band: String, Codable, Equatable, Sendable {
    case high
    case review
    case low
}

public enum RiskLevel: String, Codable, Equatable, Sendable {
    case low
    case medium
    case high
    case critical
}

public enum ReasonSource: String, Codable, Equatable, Sendable {
    case band
    case rule
    case safety
}

public struct Signals: Codable, Equatable, Sendable {
    public var score: Double?
    public var scores: [String: Double]
    public var flags: [String]
    public var meta: [String: SignalValue]

    public init(
        score: Double? = nil,
        scores: [String: Double] = [:],
        flags: [String] = [],
        meta: [String: SignalValue] = [:]
    ) {
        self.score = score
        self.scores = scores
        self.flags = flags
        self.meta = meta
    }

    private enum CodingKeys: String, CodingKey {
        case score
        case scores
        case flags
        case meta
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        score = try container.decodeIfPresent(Double.self, forKey: .score)
        scores = try container.decodeIfPresent([String: Double].self, forKey: .scores) ?? [:]
        flags = try container.decodeIfPresent([String].self, forKey: .flags) ?? []
        meta = try container.decodeIfPresent([String: SignalValue].self, forKey: .meta) ?? [:]
    }
}

public struct BandConfig: Codable, Equatable, Sendable {
    public var highMin: Double
    public var reviewMin: Double

    public init(highMin: Double, reviewMin: Double) {
        self.highMin = highMin
        self.reviewMin = reviewMin
    }
}

public struct Rule {
    public var id: String
    public var when: (Signals) -> Bool
    public var force: RuleForce
    public var reason: String

    public init(
        id: String,
        force: RuleForce,
        reason: String,
        when: @escaping (Signals) -> Bool
    ) {
        self.id = id
        self.force = force
        self.reason = reason
        self.when = when
    }
}

public struct Policy {
    public var bands: [String: BandConfig]
    public var combine: (([String: Band]) -> Verdict)?
    public var rules: [Rule]
    public var enableAutoApply: Bool
    public var enableAutoReject: Bool

    public init(
        bands: [String: BandConfig] = [:],
        combine: (([String: Band]) -> Verdict)? = nil,
        rules: [Rule] = [],
        enableAutoApply: Bool = false,
        enableAutoReject: Bool = false
    ) {
        self.bands = bands
        self.combine = combine
        self.rules = rules
        self.enableAutoApply = enableAutoApply
        self.enableAutoReject = enableAutoReject
    }
}

public struct Reason: Codable, Equatable, Sendable {
    public var code: String
    public var message: String
    public var source: ReasonSource

    public init(code: String, message: String, source: ReasonSource) {
        self.code = code
        self.message = message
        self.source = source
    }
}

public struct Decision: Codable, Equatable, Sendable {
    public var verdict: Verdict
    public var reasons: [Reason]
    public var bands: [String: Band]
    public var risk: RiskLevel?

    public init(verdict: Verdict, reasons: [Reason], bands: [String: Band], risk: RiskLevel? = nil) {
        self.verdict = verdict
        self.reasons = reasons
        self.bands = bands
        self.risk = risk
    }
}

public enum ThresholdPolicyError: Error, Equatable, CustomStringConvertible {
    case invalidBandConfig(String)
    case invalidScore(String)

    public var description: String {
        switch self {
        case let .invalidBandConfig(name):
            return "Band \"\(name)\" must use valid 0...1 cut points with highMin >= reviewMin."
        case let .invalidScore(name):
            return "Score \"\(name)\" must be a finite number in the 0...1 range."
        }
    }
}

public func decide(signals: Signals = Signals(), policy: Policy = Policy()) throws -> Decision {
    var reasons: [Reason] = []
    let bands = try bandSignals(signals: signals, configs: policy.bands, reasons: &reasons)
    let firedRules = policy.rules.filter { rule in rule.when(signals) }

    for rule in firedRules {
        reasons.append(
            Reason(
                code: "rule.\(rule.id)",
                message: rule.reason,
                source: .rule
            )
        )
    }

    var candidate = policy.combine?(bands) ?? defaultCombine(bands)

    if firedRules.contains(where: { $0.force == .routeToHuman }) {
        candidate = .routeToHuman
    } else if firedRules.contains(where: { $0.force == .autoReject }) {
        candidate = .autoReject
    }

    var verdict = candidate
    if candidate == .autoApply {
        if !allBandsHigh(bands) {
            verdict = .routeToHuman
            reasons.append(
                Reason(
                    code: "safety.auto_apply_requires_high",
                    message: "Auto-apply requires every configured band to be high.",
                    source: .safety
                )
            )
        } else if !policy.enableAutoApply {
            verdict = .routeToHuman
            reasons.append(
                Reason(
                    code: "safety.auto_apply_disabled",
                    message: "Auto-apply is disabled unless enableAutoApply is true.",
                    source: .safety
                )
            )
        }
    }

    if candidate == .autoReject && !policy.enableAutoReject {
        verdict = .routeToHuman
        reasons.append(
            Reason(
                code: "safety.auto_reject_disabled",
                message: "Auto-reject is disabled unless enableAutoReject is true.",
                source: .safety
            )
        )
    }

    if policy.bands.isEmpty && firedRules.isEmpty {
        verdict = .routeToHuman
        reasons.append(
            Reason(
                code: "safety.default_policy",
                message: "A default or empty policy routes to human review.",
                source: .safety
            )
        )
    }

    return Decision(
        verdict: verdict,
        reasons: reasons,
        bands: bands,
        risk: deriveRisk(signals: signals, firedRules: firedRules, bands: bands)
    )
}

public func defaultCombine(_ bands: [String: Band]) -> Verdict {
    let values = Array(bands.values)
    if values.isEmpty {
        return .routeToHuman
    }
    if values.contains(.low) {
        return .autoReject
    }
    if values.contains(.review) {
        return .routeToHuman
    }
    return .autoApply
}

private func bandSignals(
    signals: Signals,
    configs: [String: BandConfig],
    reasons: inout [Reason]
) throws -> [String: Band] {
    var bands: [String: Band] = [:]
    for name in configs.keys.sorted() {
        guard let config = configs[name] else {
            continue
        }
        try validateBandConfig(name: name, config: config)

        guard let score = readScore(signals: signals, name: name) else {
            bands[name] = .review
            reasons.append(
                Reason(
                    code: "band.\(name).missing",
                    message: "Score \"\(name)\" is missing; routing through review.",
                    source: .band
                )
            )
            continue
        }

        try validateScore(name: name, score: score)
        let band: Band = if score >= config.highMin {
            .high
        } else if score >= config.reviewMin {
            .review
        } else {
            .low
        }
        bands[name] = band
        reasons.append(
            Reason(
                code: "band.\(name).\(band.rawValue)",
                message: "Score \"\(name)\" fell into the \(band.rawValue) band.",
                source: .band
            )
        )
    }
    return bands
}

private func readScore(signals: Signals, name: String) -> Double? {
    if name == "score", let score = signals.score {
        return score
    }
    return signals.scores[name]
}

private func validateBandConfig(name: String, config: BandConfig) throws {
    guard isProbability(config.highMin),
          isProbability(config.reviewMin),
          config.highMin >= config.reviewMin
    else {
        throw ThresholdPolicyError.invalidBandConfig(name)
    }
}

private func validateScore(name: String, score: Double) throws {
    guard isProbability(score) else {
        throw ThresholdPolicyError.invalidScore(name)
    }
}

private func isProbability(_ value: Double) -> Bool {
    value.isFinite && value >= 0 && value <= 1
}

private func allBandsHigh(_ bands: [String: Band]) -> Bool {
    !bands.isEmpty && bands.values.allSatisfy { $0 == .high }
}

private func deriveRisk(signals: Signals, firedRules: [Rule], bands: [String: Band]) -> RiskLevel? {
    var risk = riskFromFlags(signals.flags)

    for rule in firedRules {
        risk = maxRisk(risk, rule.force == .autoReject ? .high : .medium)
    }

    for band in bands.values {
        if band == .low {
            risk = maxRisk(risk, .medium)
        } else if band == .review {
            risk = maxRisk(risk, .low)
        }
    }

    return risk
}

private func riskFromFlags(_ flags: [String]) -> RiskLevel? {
    var risk: RiskLevel?
    for flag in flags {
        let normalized = flag.lowercased()
        if normalized.contains("critical") {
            risk = maxRisk(risk, .critical)
        } else if normalized.contains("high") {
            risk = maxRisk(risk, .high)
        } else if normalized.contains("medium") {
            risk = maxRisk(risk, .medium)
        } else if normalized.contains("low") {
            risk = maxRisk(risk, .low)
        }
    }
    return risk
}

private func maxRisk(_ current: RiskLevel?, _ next: RiskLevel) -> RiskLevel {
    guard let current else {
        return next
    }
    return riskRank(next) > riskRank(current) ? next : current
}

private func riskRank(_ risk: RiskLevel) -> Int {
    switch risk {
    case .low:
        return 0
    case .medium:
        return 1
    case .high:
        return 2
    case .critical:
        return 3
    }
}

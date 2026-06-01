import Foundation
import Threshold
import XCTest

final class VectorRunnerTests: XCTestCase {
    func testGoldenVectors() throws {
        for vector in try loadVectors() {
            let decision = try decide(signals: vector.signals, policy: vector.policy.toPolicy())
            XCTAssertEqual(decision.verdict, vector.expected.verdict, vector.name)
            if let expectedBands = vector.expected.bands {
                XCTAssertEqual(decision.bands, expectedBands, vector.name)
            }
            for code in vector.expected.reasonCodes ?? [] {
                XCTAssertTrue(
                    decision.reasons.contains(where: { $0.code == code }),
                    "\(vector.name) expected reason \(code), got \(decision.reasons.map(\.code))"
                )
            }
        }
    }

    private func loadVectors() throws -> [Vector] {
        let fileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = fileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let vectorDir = repoRoot.appendingPathComponent("vectors")
        let files = try FileManager.default.contentsOfDirectory(
            at: vectorDir,
            includingPropertiesForKeys: nil
        )

        let decoder = JSONDecoder()
        return try files
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .flatMap { file -> [Vector] in
                let data = try Data(contentsOf: file)
                if let vectors = try? decoder.decode([Vector].self, from: data) {
                    return vectors
                }
                return [try decoder.decode(Vector.self, from: data)]
            }
    }
}

private struct Vector: Decodable {
    var name: String
    var signals: Signals
    var policy: VectorPolicy
    var expected: VectorExpected
}

private struct VectorPolicy: Decodable {
    var bands: [String: BandConfig]?
    var rules: [VectorRule]?
    var enableAutoApply: Bool?
    var enableAutoReject: Bool?

    func toPolicy() -> Policy {
        Policy(
            bands: bands ?? [:],
            rules: rules?.map { $0.toRule() } ?? [],
            enableAutoApply: enableAutoApply ?? false,
            enableAutoReject: enableAutoReject ?? false
        )
    }
}

private struct VectorRule: Decodable {
    var id: String
    var when: VectorCondition
    var force: RuleForce
    var reason: String

    func toRule() -> Rule {
        Rule(id: id, force: force, reason: reason, when: when.predicate)
    }
}

private enum VectorCondition: Decodable {
    case flag(String)
    case metaNumberLessThan(key: String, value: Double)
    case scoreBelow(name: String, value: Double)

    var predicate: (Signals) -> Bool {
        switch self {
        case let .flag(flag):
            return { signals in signals.flags.contains(flag) }
        case let .metaNumberLessThan(key, value):
            return { signals in
                guard let number = signals.meta[key]?.numberValue else {
                    return false
                }
                return number < value
            }
        case let .scoreBelow(name, value):
            return { signals in
                let score = name == "score" ? signals.score : signals.scores[name]
                guard let score else {
                    return false
                }
                return score < value
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case flag
        case metaNumberLessThan
        case scoreBelow
    }

    private struct MetaNumberLessThan: Decodable {
        var key: String
        var value: Double
    }

    private struct ScoreBelow: Decodable {
        var name: String
        var value: Double
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let flag = try container.decodeIfPresent(String.self, forKey: .flag) {
            self = .flag(flag)
        } else if let meta = try container.decodeIfPresent(MetaNumberLessThan.self, forKey: .metaNumberLessThan) {
            self = .metaNumberLessThan(key: meta.key, value: meta.value)
        } else if let score = try container.decodeIfPresent(ScoreBelow.self, forKey: .scoreBelow) {
            self = .scoreBelow(name: score.name, value: score.value)
        } else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Unsupported vector condition."
                )
            )
        }
    }
}

private struct VectorExpected: Decodable {
    var verdict: Verdict
    var bands: [String: Band]?
    var reasonCodes: [String]?
}

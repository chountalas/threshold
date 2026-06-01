import Threshold
import XCTest

final class CoreTests: XCTestCase {
    func testRuleForceCannotRepresentAutoApply() {
        XCTAssertEqual(
            Set(RuleForce.allCases.map(\.rawValue)),
            Set(["route_to_human", "auto_reject"])
        )
    }

    func testCustomCombineCannotAutoApplyUnlessAllBandsAreHigh() throws {
        let policy = Policy(
            bands: ["score": BandConfig(highMin: 0.9, reviewMin: 0.5)],
            combine: { _ in .autoApply },
            enableAutoApply: true
        )

        let decision = try decide(signals: Signals(score: 0.7), policy: policy)

        XCTAssertEqual(decision.verdict, .routeToHuman)
        XCTAssertTrue(decision.reasons.contains(where: { $0.code == "safety.auto_apply_requires_high" }))
    }

    func testInvalidBandConfigThrows() {
        let policy = Policy(
            bands: ["score": BandConfig(highMin: 0.2, reviewMin: 0.8)]
        )

        XCTAssertThrowsError(try decide(signals: Signals(score: 0.7), policy: policy)) { error in
            XCTAssertEqual(error as? ThresholdPolicyError, .invalidBandConfig("score"))
        }
    }

    func testDecideIsDeterministic() throws {
        let policy = Policy(
            bands: ["score": BandConfig(highMin: 0.8, reviewMin: 0.4)],
            enableAutoApply: true
        )

        let first = try decide(signals: Signals(score: 0.81), policy: policy)
        let second = try decide(signals: Signals(score: 0.81), policy: policy)

        XCTAssertEqual(first, second)
    }
}

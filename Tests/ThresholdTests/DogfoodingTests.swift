import Threshold
import XCTest

final class DogfoodingTests: XCTestCase {
    func testTallyKnownSubscriptionSliceAutoAppliesAtLowerSourceThreshold() throws {
        let decision = try decide(
            signals: tallySignals(
                score: 0.70,
                linkedCount: 2,
                knownServiceSignal: true,
                looksLikeSubscription: false,
                dominantMerchantUsuallyNonSubscription: false
            ),
            policy: tallyPolicy
        )

        XCTAssertEqual(decision.verdict, .autoApply)
    }

    func testTallyRegularHighConfidenceSliceAutoApplies() throws {
        let decision = try decide(
            signals: tallySignals(
                score: 0.85,
                linkedCount: 2,
                knownServiceSignal: false,
                looksLikeSubscription: true,
                dominantMerchantUsuallyNonSubscription: false
            ),
            policy: tallyPolicy
        )

        XCTAssertEqual(decision.verdict, .autoApply)
    }

    func testTallyLowConfidenceNonSubscriptionSliceAutoRejects() throws {
        let decision = try decide(
            signals: tallySignals(
                score: 0.20,
                linkedCount: 2,
                knownServiceSignal: false,
                looksLikeSubscription: false,
                dominantMerchantUsuallyNonSubscription: true
            ),
            policy: tallyPolicy
        )

        XCTAssertEqual(decision.verdict, .autoReject)
    }

    func testTallyAmbiguousLowConfidenceSliceRoutesToHuman() throws {
        let decision = try decide(
            signals: tallySignals(
                score: 0.20,
                linkedCount: 3,
                knownServiceSignal: false,
                looksLikeSubscription: false,
                dominantMerchantUsuallyNonSubscription: true
            ),
            policy: tallyPolicy
        )

        XCTAssertEqual(decision.verdict, .routeToHuman)
    }

    private var tallyPolicy: Policy {
        Policy(
            bands: ["score": BandConfig(highMin: 0.62, reviewMin: 0.32)],
            rules: [
                Rule(
                    id: "tally_conflict_or_missing_links",
                    force: .routeToHuman,
                    reason: "Merchant conflicts and missing linked transactions require manual review."
                ) { signals in
                    metaBool(signals, "hasMerchantConflict") || metaNumber(signals, "linkedCount") <= 0
                },
                Rule(
                    id: "tally_missing_confirm_evidence",
                    force: .routeToHuman,
                    reason: "Confirmation needs cadence, price, and renewal evidence."
                ) { signals in
                    guard let score = signals.score, score > 0.32 else {
                        return false
                    }
                    return !metaBool(signals, "hasResolvedCadence")
                        || !metaBool(signals, "hasUsablePrice")
                        || !metaBool(signals, "hasRenewalAnchor")
                },
                Rule(
                    id: "tally_mid_confidence_without_known_service",
                    force: .routeToHuman,
                    reason: "The lower confirmation threshold applies only to known subscription services."
                ) { signals in
                    guard let score = signals.score else {
                        return false
                    }
                    return score >= 0.62 && score < 0.82 && !metaBool(signals, "looksLikeKnownSubscriptionService")
                },
                Rule(
                    id: "tally_high_confidence_without_subscription_shape",
                    force: .routeToHuman,
                    reason: "High confidence still needs a subscription-shaped merchant."
                ) { signals in
                    guard let score = signals.score else {
                        return false
                    }
                    return score >= 0.82
                        && !metaBool(signals, "looksLikeSubscription")
                        && !metaBool(signals, "looksLikeKnownSubscriptionService")
                },
                Rule(
                    id: "tally_low_score_not_suppressible",
                    force: .routeToHuman,
                    reason: "Low confidence suppresses only short non-subscription merchant streams."
                ) { signals in
                    guard let score = signals.score, score <= 0.32 else {
                        return false
                    }
                    return metaNumber(signals, "linkedCount") > 2
                        || !metaBool(signals, "dominantMerchantUsuallyNonSubscription")
                },
            ],
            enableAutoApply: true,
            enableAutoReject: true
        )
    }

    private func tallySignals(
        score: Double,
        linkedCount: Double,
        knownServiceSignal: Bool,
        looksLikeSubscription: Bool,
        dominantMerchantUsuallyNonSubscription: Bool
    ) -> Signals {
        Signals(
            score: score,
            meta: [
                "linkedCount": .number(linkedCount),
                "hasMerchantConflict": .bool(false),
                "hasResolvedCadence": .bool(true),
                "hasUsablePrice": .bool(true),
                "hasRenewalAnchor": .bool(true),
                "looksLikeKnownSubscriptionService": .bool(knownServiceSignal),
                "looksLikeSubscription": .bool(looksLikeSubscription),
                "dominantMerchantUsuallyNonSubscription": .bool(dominantMerchantUsuallyNonSubscription),
            ]
        )
    }
}

private func metaBool(_ signals: Signals, _ key: String) -> Bool {
    signals.meta[key]?.boolValue == true
}

private func metaNumber(_ signals: Signals, _ key: String) -> Double {
    signals.meta[key]?.numberValue ?? 0
}

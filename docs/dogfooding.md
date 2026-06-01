# Dogfooding Notes

Threshold exists because the same routing shape appeared in three separate apps. These mappings are sanitized ports of the decision shape, not imported production code. The executable coverage lives in the dogfooding tests for TypeScript and Swift.

## NightShift

NightShift-style routing uses classification confidence plus review/no-reply gates. The source behavior has a deliberate exception: a high-confidence lead may stay ready even when draft confidence is only medium. In Threshold, model that by banding the classification score and making draft confidence a rule gate only when it falls below the source review minimum.

```ts
decide(
  { scores: { classification: 0.96, draft: 0.88 }, meta: { category: "lead" } },
  {
    bands: {
      classification: { highMin: 0.9, reviewMin: 0.75 },
    },
    rules: [
      {
        id: "low_draft_confidence",
        when: (signals) => Number(signals.scores?.draft ?? 1) < 0.82,
        force: "route_to_human",
        reason: "Draft confidence is below the source review minimum.",
      },
      {
        id: "pricing_request",
        when: (signals) => signals.flags?.includes("pricing_request") === true,
        force: "route_to_human",
        reason: "Pricing requests require review.",
      },
      {
        id: "spam_no_reply",
        when: (signals) => signals.flags?.includes("spam_or_solicitation") === true,
        force: "auto_reject",
        reason: "The source routing treats spam as no-reply.",
      },
    ],
    enableAutoApply: true,
    enableAutoReject: true,
  },
);
```

Human `editAndApprove` maps to queue status `edited` plus an `edit_approve` event.

## MAM

MAM-style routing uses a persisted approval queue around generated creative. The important near-miss is that auto approval existed as a status but was not actually written by the app. Threshold keeps that instinct: auto-apply is impossible unless explicitly enabled.

```ts
decide(
  { score: 0.98 },
  {
    bands: { score: { highMin: 0.9, reviewMin: 0.7 } },
  }
);
```

The high score still routes to a human because `enableAutoApply` is not set. In the queue module this becomes `pending_review`, matching the source queue shape.

## Tally

Tally-style subscription review uses one primary confidence score plus evidence gates. The source has a lower confirmation threshold for known subscription services and a low-score suppression path for short non-subscription merchant streams. That maps to a lower high band plus rules that route ambiguous cases back to humans.

```swift
let policy = Policy(
    bands: ["score": BandConfig(highMin: 0.62, reviewMin: 0.32)],
    rules: [
        Rule(
            id: "mid_confidence_without_known_service",
            force: .routeToHuman,
            reason: "The lower confirmation threshold applies only to known subscription services."
        ) { signals in
            guard let score = signals.score else { return false }
            return score >= 0.62
                && score < 0.82
                && signals.meta["looksLikeKnownSubscriptionService"]?.boolValue != true
        }
    ],
    enableAutoApply: true,
    enableAutoReject: true
)
```

Scores below `0.32` can auto-reject only when suppression-specific evidence is present and `enableAutoReject` is true. Otherwise the rules route to manual review.

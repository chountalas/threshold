import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { decide, InMemoryStore, ThresholdQueue, type Policy, type Signals } from "../src/index.js";

describe("dogfooding mappings", () => {
  it("maps the NightShift high-confidence lead slice to auto_apply", () => {
    const decision = decide(
      {
        scores: { classification: 0.96, draft: 0.88 },
        flags: [],
        meta: { category: "lead" },
      },
      nightShiftPolicy(),
    );

    assert.equal(decision.verdict, "auto_apply");
  });

  it("maps NightShift review/no-reply gates to human review or auto rejection", () => {
    const pricing = decide(
      {
        scores: { classification: 0.95, draft: 0.88 },
        flags: ["pricing_request"],
        meta: { category: "lead" },
      },
      nightShiftPolicy(),
    );

    const spam = decide(
      {
        scores: { classification: 0.93 },
        flags: ["spam_or_solicitation"],
        meta: { category: "general" },
      },
      nightShiftPolicy(),
    );

    assert.equal(pricing.verdict, "route_to_human");
    assert.equal(spam.verdict, "auto_reject");
  });

  it("preserves the MAM near-miss: high confidence still stays pending without auto-apply opt-in", () => {
    const policy: Policy = {
      bands: { score: { highMin: 0.9, reviewMin: 0.7 } },
    };
    const queue = new ThresholdQueue({
      store: new InMemoryStore<{ title: string }>(),
      policy,
      options: {
        idGenerator: () => "mam-1",
        clock: () => new Date("2026-06-01T00:00:00.000Z"),
      },
    });

    const item = queue.submit({ title: "Creative draft" }, { score: 0.98 });

    assert.equal(item.decision.verdict, "route_to_human");
    assert.equal(item.status, "pending_review");
  });
});

function nightShiftPolicy(): Policy {
  const softReviewSignals = new Set([
    "pricing_request",
    "quote_request",
    "urgency",
    "emergency_or_safety",
    "attachment_present",
    "mixed_intent",
    "thread_context_needed",
    "out_of_area",
    "aggressive_tone",
    "support_informational",
    "escalation_policy_keyword",
    "escalation_policy_topic",
    "unrecognized_sender_domain",
  ]);
  const hardReviewSignals = new Set([
    "billing_or_refund",
    "payment_dispute",
    "cancellation_or_reschedule",
    "account_or_contract_change",
    "legal_or_liability",
    "insurance_or_proof_request",
    "sensitive_data_exposure",
    "attachment_requires_interpretation",
    "policy_conflict",
    "non_english",
  ]);

  return {
    bands: {
      classification: { highMin: 0.9, reviewMin: 0.75 },
    },
    rules: [
      {
        id: "nightshift_spam_no_reply",
        force: "auto_reject",
        reason: "The source routing treats spam and blocked senders as no-reply.",
        when: (signals) =>
          hasFlag(signals, "spam_or_solicitation") || hasFlag(signals, "blocked_sender_domain"),
      },
      {
        id: "nightshift_low_draft_confidence",
        force: "route_to_human",
        reason: "Draft confidence below the source review minimum must be reviewed.",
        when: (signals) => {
          const draft = signals.scores?.draft;
          return typeof draft === "number" && draft < 0.82;
        },
      },
      {
        id: "nightshift_review_signal",
        force: "route_to_human",
        reason: "A source hard or soft review signal fired.",
        when: (signals) =>
          (signals.flags ?? []).some((flag) => softReviewSignals.has(flag) || hardReviewSignals.has(flag)),
      },
      {
        id: "nightshift_support_default",
        force: "route_to_human",
        reason: "Support items default to review in the source app.",
        when: (signals) => signals.meta?.category === "support",
      },
    ],
    enableAutoApply: true,
    enableAutoReject: true,
  };
}

function hasFlag(signals: Signals, flag: string): boolean {
  return signals.flags?.includes(flag) ?? false;
}

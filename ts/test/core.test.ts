import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { decide, ThresholdPolicyError, type Policy } from "../src/index.js";

describe("decide", () => {
  it("rejects rules that try to force auto_apply", () => {
    assert.throws(
      () =>
        decide(
          { score: 0.99 },
          {
            rules: [
              {
                id: "unsafe",
                force: "auto_apply" as never,
                reason: "Unsafe rule.",
                when: () => true,
              },
            ],
          },
        ),
      ThresholdPolicyError,
    );
  });

  it("blocks custom combine auto_apply unless all configured bands are high", () => {
    const policy: Policy = {
      bands: { score: { highMin: 0.9, reviewMin: 0.5 } },
      combine: () => "auto_apply",
      enableAutoApply: true,
    };

    const decision = decide({ score: 0.7 }, policy);

    assert.equal(decision.verdict, "route_to_human");
    assert.ok(decision.reasons.some((reason) => reason.code === "safety.auto_apply_requires_high"));
  });

  it("is deterministic for the same input", () => {
    const policy: Policy = {
      bands: { score: { highMin: 0.8, reviewMin: 0.4 } },
      enableAutoApply: true,
    };

    assert.deepEqual(decide({ score: 0.81 }, policy), decide({ score: 0.81 }, policy));
  });
});

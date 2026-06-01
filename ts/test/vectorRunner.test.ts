import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import type { Policy, Rule, RuleForce, Signals, Verdict } from "../src/index.js";
import { decide } from "../src/index.js";

interface VectorRule {
  id: string;
  when: VectorCondition;
  force: string;
  reason: string;
}

type VectorCondition =
  | { flag: string }
  | { metaNumberLessThan: { key: string; value: number } }
  | { scoreBelow: { name: string; value: number } };

interface VectorPolicy {
  bands?: Policy["bands"];
  rules?: VectorRule[];
  enableAutoApply?: boolean;
  enableAutoReject?: boolean;
}

interface Vector {
  name: string;
  signals: Signals;
  policy: VectorPolicy;
  expected: {
    verdict: Verdict;
    bands?: Record<string, string>;
    reasonCodes?: string[];
  };
}

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), "../..");

describe("golden vectors", () => {
  for (const vector of loadVectors()) {
    it(vector.name, () => {
      const decision = decide(vector.signals, toPolicy(vector.policy));
      assert.equal(decision.verdict, vector.expected.verdict);
      if (vector.expected.bands) {
        assert.deepEqual(decision.bands, vector.expected.bands);
      }
      for (const code of vector.expected.reasonCodes ?? []) {
        assert.ok(
          decision.reasons.some((reason) => reason.code === code),
          `Expected reason ${code}; got ${decision.reasons.map((reason) => reason.code).join(", ")}`,
        );
      }
    });
  }
});

function loadVectors(): Vector[] {
  const vectorDir = join(repoRoot, "vectors");
  return readdirSync(vectorDir)
    .filter((file) => file.endsWith(".json"))
    .flatMap((file) => {
      const parsed = JSON.parse(readFileSync(join(vectorDir, file), "utf8")) as Vector | Vector[];
      return Array.isArray(parsed) ? parsed : [parsed];
    });
}

function toPolicy(vectorPolicy: VectorPolicy): Policy {
  return {
    bands: vectorPolicy.bands,
    enableAutoApply: vectorPolicy.enableAutoApply,
    enableAutoReject: vectorPolicy.enableAutoReject,
    rules: vectorPolicy.rules?.map(toRule),
  };
}

function toRule(rule: VectorRule): Rule {
  return {
    id: rule.id,
    reason: rule.reason,
    force: rule.force as RuleForce,
    when: conditionToPredicate(rule.when),
  };
}

function conditionToPredicate(condition: VectorCondition): (signals: Signals) => boolean {
  if ("flag" in condition) {
    return (signals) => signals.flags?.includes(condition.flag) ?? false;
  }
  if ("metaNumberLessThan" in condition) {
    return (signals) => {
      const value = signals.meta?.[condition.metaNumberLessThan.key];
      return typeof value === "number" && value < condition.metaNumberLessThan.value;
    };
  }
  return (signals) => {
    const score = condition.scoreBelow.name === "score" ? signals.score : signals.scores?.[condition.scoreBelow.name];
    return typeof score === "number" && score < condition.scoreBelow.value;
  };
}

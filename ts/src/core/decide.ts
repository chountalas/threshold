import type {
  Band,
  BandConfig,
  Decision,
  Policy,
  Reason,
  RiskLevel,
  Rule,
  Signals,
  Verdict,
} from "./types.js";
import { ThresholdPolicyError } from "./types.js";

const riskRank: Record<RiskLevel, number> = {
  low: 0,
  medium: 1,
  high: 2,
  critical: 3,
};

export function decide(signals: Signals = {}, policy: Policy = {}): Decision {
  const reasons: Reason[] = [];
  const bands = bandSignals(signals, policy.bands ?? {}, reasons);
  const firedRules = evaluateRules(signals, policy.rules ?? []);
  for (const rule of firedRules) {
    reasons.push({
      code: `rule.${rule.id}`,
      message: rule.reason,
      source: "rule",
    });
  }

  let candidate = policy.combine ? policy.combine({ ...bands }) : defaultCombine(bands);

  if (firedRules.some((rule) => rule.force === "route_to_human")) {
    candidate = "route_to_human";
  } else if (firedRules.some((rule) => rule.force === "auto_reject")) {
    candidate = "auto_reject";
  }

  let verdict = candidate;
  if (candidate === "auto_apply") {
    if (!allBandsHigh(bands)) {
      verdict = "route_to_human";
      reasons.push({
        code: "safety.auto_apply_requires_high",
        message: "Auto-apply requires every configured band to be high.",
        source: "safety",
      });
    } else if (policy.enableAutoApply !== true) {
      verdict = "route_to_human";
      reasons.push({
        code: "safety.auto_apply_disabled",
        message: "Auto-apply is disabled unless enableAutoApply is true.",
        source: "safety",
      });
    }
  }

  if (candidate === "auto_reject" && policy.enableAutoReject !== true) {
    verdict = "route_to_human";
    reasons.push({
      code: "safety.auto_reject_disabled",
      message: "Auto-reject is disabled unless enableAutoReject is true.",
      source: "safety",
    });
  }

  if (Object.keys(policy.bands ?? {}).length === 0 && firedRules.length === 0) {
    verdict = "route_to_human";
    reasons.push({
      code: "safety.default_policy",
      message: "A default or empty policy routes to human review.",
      source: "safety",
    });
  }

  const risk = deriveRisk(signals, firedRules, bands);
  const decision: Decision = { verdict, reasons, bands };
  if (risk) {
    decision.risk = risk;
  }
  return decision;
}

export function defaultCombine(bands: Record<string, Band>): Verdict {
  const values = Object.values(bands);
  if (values.length === 0) {
    return "route_to_human";
  }
  if (values.includes("low")) {
    return "auto_reject";
  }
  if (values.includes("review")) {
    return "route_to_human";
  }
  return "auto_apply";
}

function bandSignals(
  signals: Signals,
  configs: Record<string, BandConfig>,
  reasons: Reason[],
): Record<string, Band> {
  const bands: Record<string, Band> = {};
  for (const name of Object.keys(configs).sort()) {
    const config = configs[name];
    if (!config) {
      continue;
    }
    validateBandConfig(name, config);
    const score = readScore(signals, name);
    if (score === undefined) {
      bands[name] = "review";
      reasons.push({
        code: `band.${name}.missing`,
        message: `Score "${name}" is missing; routing through review.`,
        source: "band",
      });
      continue;
    }
    validateScore(name, score);
    const band = score >= config.highMin ? "high" : score >= config.reviewMin ? "review" : "low";
    bands[name] = band;
    reasons.push({
      code: `band.${name}.${band}`,
      message: `Score "${name}" fell into the ${band} band.`,
      source: "band",
    });
  }
  return bands;
}

function readScore(signals: Signals, name: string): number | undefined {
  if (name === "score" && signals.score !== undefined) {
    return signals.score;
  }
  return signals.scores?.[name];
}

function validateBandConfig(name: string, config: BandConfig): void {
  if (!isProbability(config.highMin) || !isProbability(config.reviewMin)) {
    throw new ThresholdPolicyError(`Band "${name}" must use cut points in the 0...1 range.`);
  }
  if (config.highMin < config.reviewMin) {
    throw new ThresholdPolicyError(`Band "${name}" highMin must be greater than or equal to reviewMin.`);
  }
}

function validateScore(name: string, score: number): void {
  if (!isProbability(score)) {
    throw new ThresholdPolicyError(`Score "${name}" must be a finite number in the 0...1 range.`);
  }
}

function isProbability(value: number): boolean {
  return Number.isFinite(value) && value >= 0 && value <= 1;
}

function evaluateRules(signals: Signals, rules: Rule[]): Rule[] {
  return rules.filter((rule) => {
    validateRule(rule);
    return rule.when(signals);
  });
}

function validateRule(rule: Rule): void {
  const force = (rule as { force?: string }).force;
  if (force === "auto_apply") {
    throw new ThresholdPolicyError(`Rule "${rule.id}" cannot force auto_apply.`);
  }
  if (force !== "route_to_human" && force !== "auto_reject") {
    throw new ThresholdPolicyError(`Rule "${rule.id}" has an invalid force value.`);
  }
}

function allBandsHigh(bands: Record<string, Band>): boolean {
  const values = Object.values(bands);
  return values.length > 0 && values.every((band) => band === "high");
}

function deriveRisk(signals: Signals, firedRules: Rule[], bands: Record<string, Band>): RiskLevel | undefined {
  let risk = riskFromFlags(signals.flags ?? []);

  for (const rule of firedRules) {
    risk = maxRisk(risk, rule.force === "auto_reject" ? "high" : "medium");
  }

  for (const band of Object.values(bands)) {
    if (band === "low") {
      risk = maxRisk(risk, "medium");
    } else if (band === "review") {
      risk = maxRisk(risk, "low");
    }
  }

  return risk;
}

function riskFromFlags(flags: string[]): RiskLevel | undefined {
  let risk: RiskLevel | undefined;
  for (const flag of flags) {
    const normalized = flag.toLowerCase();
    if (normalized.includes("critical")) {
      risk = maxRisk(risk, "critical");
    } else if (normalized.includes("high")) {
      risk = maxRisk(risk, "high");
    } else if (normalized.includes("medium")) {
      risk = maxRisk(risk, "medium");
    } else if (normalized.includes("low")) {
      risk = maxRisk(risk, "low");
    }
  }
  return risk;
}

function maxRisk(current: RiskLevel | undefined, next: RiskLevel): RiskLevel {
  if (!current) {
    return next;
  }
  return riskRank[next] > riskRank[current] ? next : current;
}

export type Verdict = "auto_apply" | "route_to_human" | "auto_reject";
export type RuleForce = Exclude<Verdict, "auto_apply">;
export type Band = "high" | "review" | "low";
export type RiskLevel = "low" | "medium" | "high" | "critical";
export type ReasonSource = "band" | "rule" | "safety";

export interface Signals {
  score?: number;
  scores?: Record<string, number>;
  flags?: string[];
  meta?: Record<string, unknown>;
}

export interface BandConfig {
  highMin: number;
  reviewMin: number;
}

export interface Rule {
  id: string;
  when: (signals: Signals) => boolean;
  force: RuleForce;
  reason: string;
}

export interface Policy {
  bands?: Record<string, BandConfig>;
  combine?: (bands: Record<string, Band>) => Verdict;
  rules?: Rule[];
  enableAutoApply?: boolean;
  enableAutoReject?: boolean;
}

export interface Reason {
  code: string;
  message: string;
  source: ReasonSource;
}

export interface Decision {
  verdict: Verdict;
  reasons: Reason[];
  bands: Record<string, Band>;
  risk?: RiskLevel;
}

export class ThresholdPolicyError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "ThresholdPolicyError";
  }
}

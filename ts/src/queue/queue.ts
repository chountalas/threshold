import { decide } from "../core/index.js";
import type { Policy, Signals, Verdict } from "../core/index.js";
import type {
  DecisionAction,
  DecisionEvent,
  Item,
  QueueCallbacks,
  QueueConfig,
  QueueOptions,
  Status,
  Store,
} from "./types.js";
import { ThresholdQueueError } from "./types.js";

export class ThresholdQueue<TPayload> {
  private readonly store: Store<TPayload>;
  private readonly policy: Policy;
  private readonly callbacks: QueueCallbacks<TPayload>;
  private readonly idGenerator: () => string;
  private readonly clock: () => Date;
  private readonly autoActor: string;

  constructor(config: QueueConfig<TPayload>) {
    this.store = config.store;
    this.policy = config.policy;
    this.callbacks = config.callbacks ?? {};
    this.idGenerator = config.options?.idGenerator ?? defaultIdGenerator;
    this.clock = config.options?.clock ?? (() => new Date());
    this.autoActor = config.options?.autoActor ?? "threshold";
  }

  submit(payload: TPayload, signals: Signals): Item<TPayload> {
    const decision = decide(signals, this.policy);
    const status = statusForVerdict(decision.verdict);
    const now = this.now();
    const item = this.store.enqueue({
      id: this.idGenerator(),
      payload,
      signals,
      decision,
      status,
      createdAt: now,
      updatedAt: now,
    });

    if (decision.verdict === "auto_apply") {
      this.appendEvent(item, "auto_apply", "pending_review", "auto_applied", this.autoActor);
      this.callbacks.onAutoApply?.(item);
    } else if (decision.verdict === "auto_reject") {
      this.appendEvent(item, "auto_reject", "pending_review", "auto_rejected", this.autoActor);
      this.callbacks.onAutoReject?.(item);
    }

    return item;
  }

  approve(id: string, actor: string, note?: string): Item<TPayload> {
    const item = this.transition(id, "approve", "approved", actor, note);
    this.callbacks.onApprove?.(item);
    return item;
  }

  editAndApprove(id: string, payload: TPayload, actor: string, note?: string): Item<TPayload> {
    const item = this.transition(id, "edit_approve", "edited", actor, note, { payload });
    this.callbacks.onApprove?.(item);
    return item;
  }

  reject(id: string, actor: string, note?: string): Item<TPayload> {
    const item = this.transition(id, "reject", "rejected", actor, note);
    this.callbacks.onReject?.(item);
    return item;
  }

  escalate(id: string, actor: string, note?: string): Item<TPayload> {
    return this.transition(id, "escalate", "pending_review", actor, note);
  }

  pending(): Item<TPayload>[] {
    return this.store.query({ status: ["pending_review"] });
  }

  private transition(
    id: string,
    action: DecisionAction,
    toStatus: Status,
    actor: string,
    note?: string,
    patch: Partial<Item<TPayload>> = {},
  ): Item<TPayload> {
    const current = this.store.get(id);
    if (!current) {
      throw new ThresholdQueueError(`Item "${id}" was not found.`);
    }
    const updated = this.store.update(id, {
      ...patch,
      status: toStatus,
      updatedAt: this.now(),
    });
    this.appendEvent(updated, action, current.status, toStatus, actor, note);
    return updated;
  }

  private appendEvent(
    item: Item<TPayload>,
    action: DecisionAction,
    fromStatus: Status,
    toStatus: Status,
    actor: string,
    note?: string,
  ): void {
    const event: DecisionEvent = {
      itemId: item.id,
      actor,
      action,
      fromStatus,
      toStatus,
      at: this.now(),
    };
    if (note !== undefined) {
      event.note = note;
    }
    this.store.appendEvent(event);
  }

  private now(): string {
    return this.clock().toISOString();
  }
}

function statusForVerdict(verdict: Verdict): Status {
  if (verdict === "auto_apply") {
    return "auto_applied";
  }
  if (verdict === "auto_reject") {
    return "auto_rejected";
  }
  return "pending_review";
}

function defaultIdGenerator(): string {
  return `threshold_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 10)}`;
}

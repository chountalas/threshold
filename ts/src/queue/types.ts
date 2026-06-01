import type { Decision, Policy, Signals } from "../core/index.js";

export type Status =
  | "pending_review"
  | "auto_applied"
  | "auto_rejected"
  | "approved"
  | "rejected"
  | "edited"
  | "superseded";

export type DecisionAction =
  | "auto_apply"
  | "auto_reject"
  | "approve"
  | "edit_approve"
  | "reject"
  | "escalate";

export interface Item<TPayload> {
  id: string;
  payload: TPayload;
  signals: Signals;
  decision: Decision;
  status: Status;
  createdAt: string;
  updatedAt: string;
}

export interface DecisionEvent {
  itemId: string;
  actor: string;
  action: DecisionAction;
  fromStatus: Status;
  toStatus: Status;
  note?: string;
  at: string;
}

export interface Store<TPayload> {
  enqueue(item: Item<TPayload>): Item<TPayload>;
  get(id: string): Item<TPayload> | null;
  query(filter?: { status?: Status[] }): Item<TPayload>[];
  update(id: string, patch: Partial<Item<TPayload>>): Item<TPayload>;
  appendEvent(event: DecisionEvent): void;
  events(itemId: string): DecisionEvent[];
}

export interface QueueCallbacks<TPayload> {
  onAutoApply?: (item: Item<TPayload>) => void;
  onAutoReject?: (item: Item<TPayload>) => void;
  onApprove?: (item: Item<TPayload>) => void;
  onReject?: (item: Item<TPayload>) => void;
}

export interface QueueOptions {
  idGenerator?: () => string;
  clock?: () => Date;
  autoActor?: string;
}

export interface QueueConfig<TPayload> {
  store: Store<TPayload>;
  policy: Policy;
  callbacks?: QueueCallbacks<TPayload>;
  options?: QueueOptions;
}

export class ThresholdQueueError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "ThresholdQueueError";
  }
}

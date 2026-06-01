import type { DecisionEvent, Item, Status, Store } from "./types.js";
import { ThresholdQueueError } from "./types.js";
import type { Signals } from "../core/index.js";

export class InMemoryStore<TPayload> implements Store<TPayload> {
  private readonly items = new Map<string, Item<TPayload>>();
  private readonly eventLog = new Map<string, DecisionEvent[]>();

  enqueue(item: Item<TPayload>): Item<TPayload> {
    if (this.items.has(item.id)) {
      throw new ThresholdQueueError(`Item "${item.id}" already exists.`);
    }
    const copy = copyItem(item);
    this.items.set(item.id, copy);
    return copyItem(copy);
  }

  get(id: string): Item<TPayload> | null {
    const item = this.items.get(id);
    return item ? copyItem(item) : null;
  }

  query(filter: { status?: Status[] } = {}): Item<TPayload>[] {
    const statuses = filter.status ? new Set(filter.status) : null;
    return [...this.items.values()]
      .filter((item) => !statuses || statuses.has(item.status))
      .map((item) => copyItem(item));
  }

  update(id: string, patch: Partial<Item<TPayload>>): Item<TPayload> {
    const existing = this.items.get(id);
    if (!existing) {
      throw new ThresholdQueueError(`Item "${id}" was not found.`);
    }
    const updated = copyItem({ ...existing, ...patch });
    this.items.set(id, updated);
    return copyItem(updated);
  }

  appendEvent(event: DecisionEvent): void {
    const events = this.eventLog.get(event.itemId) ?? [];
    events.push(copyEvent(event));
    this.eventLog.set(event.itemId, events);
  }

  events(itemId: string): DecisionEvent[] {
    return (this.eventLog.get(itemId) ?? []).map((event) => copyEvent(event));
  }
}

function copyItem<TPayload>(item: Item<TPayload>): Item<TPayload> {
  const riskPart = item.decision.risk ? { risk: item.decision.risk } : {};
  const signals: Signals = {};
  if (item.signals.score !== undefined) {
    signals.score = item.signals.score;
  }
  if (item.signals.scores) {
    signals.scores = { ...item.signals.scores };
  }
  if (item.signals.flags) {
    signals.flags = [...item.signals.flags];
  }
  if (item.signals.meta) {
    signals.meta = { ...item.signals.meta };
  }

  return {
    ...item,
    signals,
    decision: {
      verdict: item.decision.verdict,
      reasons: item.decision.reasons.map((reason) => ({ ...reason })),
      bands: { ...item.decision.bands },
      ...riskPart,
    },
  };
}

function copyEvent(event: DecisionEvent): DecisionEvent {
  return { ...event };
}

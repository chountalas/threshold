import { describe, it } from "node:test";
import assert from "node:assert/strict";
import { InMemoryStore, ThresholdQueue, type Policy } from "../src/index.js";

interface Payload {
  title: string;
}

const autoApplyPolicy: Policy = {
  bands: { score: { highMin: 0.8, reviewMin: 0.4 } },
  enableAutoApply: true,
};

const reviewPolicy: Policy = {
  bands: { score: { highMin: 0.8, reviewMin: 0.4 } },
};

describe("ThresholdQueue", () => {
  it("submits pending review items when the decision routes to a human", () => {
    const store = new InMemoryStore<Payload>();
    const queue = new ThresholdQueue({
      store,
      policy: reviewPolicy,
      options: fixedOptions(),
    });

    const item = queue.submit({ title: "Draft" }, { score: 0.99 });

    assert.equal(item.status, "pending_review");
    assert.equal(queue.pending().length, 1);
    assert.equal(store.events(item.id).length, 0);
  });

  it("records auto-apply events and fires callbacks", () => {
    const store = new InMemoryStore<Payload>();
    let callbackItemId: string | null = null;
    const queue = new ThresholdQueue({
      store,
      policy: autoApplyPolicy,
      callbacks: {
        onAutoApply: (item) => {
          callbackItemId = item.id;
        },
      },
      options: fixedOptions(),
    });

    const item = queue.submit({ title: "Ship" }, { score: 0.99 });
    const events = store.events(item.id);

    assert.equal(item.status, "auto_applied");
    assert.equal(callbackItemId, item.id);
    assert.equal(events.length, 1);
    assert.equal(events[0]?.action, "auto_apply");
    assert.equal(events[0]?.fromStatus, "pending_review");
    assert.equal(events[0]?.toStatus, "auto_applied");
  });

  it("supports approve, edit approve, reject, and escalate actions", () => {
    const store = new InMemoryStore<Payload>();
    const queue = new ThresholdQueue({
      store,
      policy: reviewPolicy,
      options: fixedOptions(),
    });

    const approveItem = queue.submit({ title: "Approve" }, { score: 0.5 });
    const editedItem = queue.submit({ title: "Edit" }, { score: 0.5 });
    const rejectItem = queue.submit({ title: "Reject" }, { score: 0.5 });
    const escalateItem = queue.submit({ title: "Escalate" }, { score: 0.5 });

    assert.equal(queue.approve(approveItem.id, "connor").status, "approved");
    assert.equal(queue.editAndApprove(editedItem.id, { title: "Edited" }, "connor").status, "edited");
    assert.equal(queue.reject(rejectItem.id, "connor").status, "rejected");
    assert.equal(queue.escalate(escalateItem.id, "connor", "Needs second read").status, "pending_review");

    assert.equal(store.events(approveItem.id)[0]?.action, "approve");
    assert.equal(store.events(editedItem.id)[0]?.action, "edit_approve");
    assert.equal(store.events(rejectItem.id)[0]?.action, "reject");
    assert.equal(store.events(escalateItem.id)[0]?.action, "escalate");
  });
});

function fixedOptions() {
  let nextId = 0;
  return {
    idGenerator: () => `item-${++nextId}`,
    clock: () => new Date("2026-06-01T00:00:00.000Z"),
  };
}

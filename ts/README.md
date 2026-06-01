# @chountalas/threshold

Confidence-tiered human-in-the-loop routing for TypeScript and Swift.

Threshold takes caller-supplied confidence signals and a policy, then returns one of:

- `auto_apply`
- `route_to_human`
- `auto_reject`

Auto-apply and auto-reject are opt-in. A default policy routes to a human.

## Install

```bash
npm install @chountalas/threshold
```

## Quickstart

```ts
import { decide } from "@chountalas/threshold/core";

const decision = decide(
  { score: 0.91 },
  { bands: { score: { highMin: 0.82, reviewMin: 0.32 } }, enableAutoApply: true },
);
```

The optional queue module is available at `@chountalas/threshold/queue`.

Repository: https://github.com/chountalas/threshold

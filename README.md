# Threshold

Threshold is a tiny confidence-tiered human-in-the-loop routing library. It takes caller-supplied confidence signals and a policy, then returns one of three verdicts:

- `auto_apply`
- `route_to_human`
- `auto_reject`

The core rule is deliberate safety: auto-apply and auto-reject are both opt-in. A default policy routes to a human.

## Status

Threshold is MIT-licensed and structured for public source consumption. Version `0.1.0` is the first release candidate.

## Install

TypeScript:

```bash
npm install @chountalas/threshold
```

SwiftPM:

```swift
.package(url: "https://github.com/chountalas/threshold.git", from: "0.1.0")
```

Local verification:

```bash
cd ts && npm install && npm run verify
cd .. && swift test
```

## TypeScript Quickstart

```ts
import { decide } from "@chountalas/threshold/core";

const decision = decide(
  { score: 0.91 },
  { bands: { score: { highMin: 0.82, reviewMin: 0.32 } }, enableAutoApply: true },
);
```

## Swift Quickstart

```swift
import Threshold

let decision = try decide(
    signals: Signals(score: 0.91),
    policy: Policy(bands: ["score": BandConfig(highMin: 0.82, reviewMin: 0.32)], enableAutoApply: true)
)
```

## Packages

- TypeScript: `ts/`, npm package `@chountalas/threshold`.
- Swift: root SwiftPM package with `Threshold` for the pure core and `ThresholdQueue` for the optional queue target.
- Shared behavior: `vectors/*.json`, loaded by both test suites.

## Queue Module

The pure core has no persistence. The optional queue layer adds item status, append-only decision events, an in-memory store, and an adapter-friendly `Store` protocol/interface. Apps bring their own UI and durable store.

See:

- [Contract](spec/CONTRACT.md)
- [Policy Guide](docs/policy.md)
- [Queue Guide](docs/queue.md)
- [Dogfooding Notes](docs/dogfooding.md)
- [Contributing](CONTRIBUTING.md)
- [Security](SECURITY.md)

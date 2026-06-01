# Policy Guide

Threshold policies are intentionally small. They answer one question: should this item be applied automatically, rejected automatically, or routed to a person?

## Bands

A band config has two inclusive cut points:

```json
{ "highMin": 0.82, "reviewMin": 0.32 }
```

- `score >= highMin` becomes `high`.
- `score >= reviewMin` becomes `review`.
- Anything lower becomes `low`.

Missing configured scores become `review`, not `low`, because missing confidence should not become an automatic rejection when `enableAutoReject` is true.

## Default Combine

The default combine function uses the lowest configured band as the candidate:

- all `high` -> `auto_apply` candidate
- any `review` -> `route_to_human`
- any `low` -> `auto_reject` candidate

The candidate still passes through safety gates.

## Rules

Rules are gates. They can force only:

- `route_to_human`
- `auto_reject`

Rules cannot force `auto_apply`. In Swift this is type-level through `RuleForce`; in TypeScript it is both typed and runtime-checked for JavaScript callers.

If several rules fire, `route_to_human` wins over `auto_reject`.

## Safety Gates

Auto verdicts are off by default:

- `auto_apply` requires every configured band to be `high` and `enableAutoApply: true`.
- `auto_reject` requires `enableAutoReject: true`.
- An empty/default policy returns `route_to_human`.

This makes skipping a human an explicit policy choice.

## Custom Combine

Callers may provide a custom combine function, but it cannot bypass the auto-apply invariant. If custom combine returns `auto_apply` while any configured band is not `high`, Threshold routes to a human and attaches `safety.auto_apply_requires_high`.

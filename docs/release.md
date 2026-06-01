# Release Checklist

Use this checklist before making a public release.

## Local Verification

```bash
cd ts && npm run verify
swift test
swift package dump-package
cd ts && npm pack --dry-run
```

## Safety Gate

- Confirm no `.env` files or credential files are tracked.
- Run a repository secret scan.
- Review `README.md`, `docs/`, and examples for private customer or production data.
- Confirm generated files such as `.build/`, `ts/dist/`, and `ts/node_modules/` are not committed.

## GitHub

- Push `main` to `github.com/chountalas/threshold`.
- Confirm CI passes.
- Create a signed or annotated release tag, such as `v0.1.0`.

## npm

```bash
cd ts
npm publish --access public
```

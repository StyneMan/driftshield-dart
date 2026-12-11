# DriftShield conformance suite

Language-neutral test cases that every DriftShield implementation (TypeScript, Dart, ...) must
pass. The schemas used by the cases are described in
[`reference-schemas.md`](./reference-schemas.md).

## Case format

```jsonc
{
  "name": "drift: email_address (snake_case)",
  "tags": ["nfkc"], // optional, see "Tags" below
  "schema": "User", // User | Order | Settings
  "options": { "mode": "report-only", "reportUnknownKeys": true }, // optional guard config
  "runtimeAliases": { "User.emailAddress": ["contact"] }, // optional, registered first
  "input": { "id": 1, "email_address": "a@b.com" },
  "expected": {
    "ok": true,
    "data": { "id": 1, "emailAddress": "a@b.com", "role": "viewer", "active": true },
    "issueKinds": ["normalized"],
  },
}
```

## How a runner checks a case

1. Create a fresh guard with `options` (mode defaults to `safe` for the suite).
2. Register `runtimeAliases` if present.
3. Call `safeParse(schema, input)`.
4. Compare `ok` exactly.
5. Convert `data` to JSON (dates as ISO-8601 UTC strings with milliseconds, undefined keys
   removed) and compare it structurally with `expected.data`.
6. Compare the issue kinds as a **sorted multiset** with `expected.issueKinds` (order in the
   file is informative only).

## Tags

A case may carry `tags` naming an optional capability it depends on. Implementations that
support the capability must pass the case; one that does not may skip exactly the cases with
that tag, and must document the gap.

| Tag    | Capability                                            | Skipped by            |
| ------ | ----------------------------------------------------- | --------------------- |
| `nfkc` | Unicode NFKC normalisation of keys before comparison. | Dart (no NFKC in SDK) |

The Dart runner is [`driftshield/test/conformance_test.dart`](../driftshield/test/conformance_test.dart).

## Source of truth

`cases.json` and `reference-schemas.md` are copies of the files in
[`conformance/`](https://github.com/StyneMan/DriftShield/tree/main/conformance) in the main
DriftShield repository, where the TypeScript runner lives. Change cases there first, then copy
the two files here. The `Conformance sync` workflow fails when they differ from upstream `main`.

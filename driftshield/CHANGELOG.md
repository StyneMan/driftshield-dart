## 0.1.0

- First release: `Dg` schema builders, typed models via `build`, `DriftShield` guard
  (`safeParse`, `parse`, `serialize`, runtime aliases, `onDrift`), `SafeJson`, `dgRead` /
  `dgReadWith` for json_serializable, and `RemoteAliases` with pluggable `DgStorage`.
- Passes the shared DriftShield conformance suite, except NFKC key normalisation (see README).

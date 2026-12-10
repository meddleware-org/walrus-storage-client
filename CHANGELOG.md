# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.0.37] - 2026-12-10

### Fixed

- The guard that refuses to send the auth token over plain http names the origin only, not the whole request address (it could carry a user name, password or query key).

### Changed

- Peer dependencies `@mysten/sui` `^3.0.0` and `@mysten/walrus` `^2.0.4` (they were `^2.33.2` and `~1.2.32`); developed and tested on sui 3.1.2 and walrus 2.0.5. A breaking change for consumers, who move together (FU-0229, D169); no source change was needed (type-check, 140 tests, build and lint pass).

### Security

- `package-lock.json`: minimatch 11.0.12 (the low advisory GHSA-3924-r96c-gp9w covered 11.0.6 to 11.0.9); `npm audit` reports 0 vulnerabilities.

## [0.0.36] - 2026-11-27

### Changed

- Documentation: every file is annotated line by line and has a header; added `CONTRIBUTING.md`; README Development section; CLAUDE.md Commands, Gotchas and Related; the localnet shell harness and its
  configuration are documented function by function.
- `requireHttpsEndpoint` (the `./http` entry) no longer repeats an invalid URL in its error message: a URL may carry a password, and error texts reach logs. The message is now
  "<what> URL is not valid." (an https check still names the origin, which has no credentials).
- `tsconfig.json` and `tsconfig.build.json` carry comments; the packaging test strips them before parsing.

## [0.0.35] - 2026-11-19

### Added

- `forgetExpiredConsumes(storage, now?)` removes every stored consume record that can no longer resume (older than
  `CONSUME_RESUME_MAX_AGE_MS`, dated in the future, or unreadable); `browserStorage()` runs it once when created, so an abandoned
  upload's record does not stay on the device (PECR: keep only what the person's own upload needs). Pending certifications are not
  swept: they stand for storage already paid for.

## [0.0.34] - 2026-10-31

- Node-only uploadLocalFile moves into the ./node entry so browser bundles no longer reach node:fs.

## [0.0.33] - 2026-10-30

- Point links at the machine zone (ADR-0005); depend on access-gate-gateway-client ^0.0.22. No API change.

## [0.0.32] - 2026-10-24

### Changed

- Access proofs use the `access-gate-gateway:access:v3` message (via `@meddleware/access-gate-gateway-client` 0.0.21; ADR-0004). Docs name the gateway `access-gate-gateway`.

## [0.0.31] - 2026-10-24

### Changed

- Renamed from `walrus-client` to `walrus-storage-client` (workspace naming convention, `docs/architecture/ADR-0003-naming.md`). No code change beyond names, paths, hostnames and dependency names; the history below keeps the old names.

### Fixed (CI and test only)

- Localnet harness (CI and test only; nothing in the published package changed): the nightly "Integration
  (localnet)" run was red on 2026-10-21 and 2026-10-22 with `Insufficient balance of …::wal::WAL … Required: 16,
  Available: 0`. The upstream testbed runs the Sui node from the floating `mysten/sui-tools:mainnet` tag, which moved
  to a node that serves gRPC only (JSON-RPC answers 404); the bootstrap looked up the deploy admin's WAL with
  JSON-RPC `curl` calls whose failures were swallowed, so the test wallet was never funded (only a warning).
  The node image is now pinned by digest (`SUI_TOOLS_IMAGE`, `mainnet-v1.82.3`), the WAL lookups use the Sui CLI
  (gRPC), and the keystore scan no longer mistakes an address alias for an address. Funding is fail-fast: bootstrap
  stops with a clear message if the WAL cannot be found, the transfer fails, or the test address holds less than a
  floor derived from the testbed's storage prices; the suite also checks the wallet against the live storage cost
  before it starts. walrus-relay's integration workflow shares this harness and was passing only because its suite
  needs no WAL.

## [0.0.30] - 2026-10-22

### Changed

- @meddleware/nft-gate-client ^0.0.18 (exact 32-byte digest rule, challenge-expiry check before the wallet prompt); the gated flow now passes the gateway's real challenge expiry to buildAccessProof (it passed a synthetic 0, which 0.0.18 refuses)

## [0.0.29] - 2026-10-19

### Changed

- `DEFAULT_UPLOAD_RELAY_MAX_TIP_MIST` is now `5_000_000` MIST (0.005 SUI), down from 0.05 SUI: about 8× the
  worst-case tip of the operator's re-priced relay (`100_000` MIST + 1 MIST per encoded KiB, 624_288 MIST at a
  100 MiB upload; workspace cost model, decision D57). A relay asking more than 0.005 SUI now needs an explicit
  `uploadRelayMaxTipMist`.

### Fixed

- The localnet bootstrap now exports `ACCESS_GATE_PLATFORM_CONFIG_ID`; walrus-relay's purchase-terms
  integration test read the platform config with an undefined id (red since 2026-10-19).

## [0.0.28] - 2026-10-10

### Added

- Declarations: every entry point (`.`, `./flow`, `./http`, `./node`) now has a `types` condition pointing
  at `dist/*.d.ts`, generated by `npm run build` (declarations only; the package still ships its
  TypeScript source) and rebuilt by `prepublishOnly`, like the sibling SDK packages.
- `OwnedBlob` gains `startEpoch` and `deletable` (the blob's `deletable` flag, strictly parsed: an entry
  without a boolean is skipped, never listed with an invented value).
- `gatewayConflictCodeOf(err)` in `./flow`: the gateway's conflict code (`redeemed` or `leased`) found
  anywhere in an error's `cause` chain.
- `SECURITY.md` is in the published files; `engines.node` is `>=24`.

### Changed (breaking for lenient callers, pre-v0.2)

- `isRedeemedConflict` and `isLeasedConflict` read the gateway's body through `@meddleware/nft-gate-client`
  0.0.17 (`GATEWAY_STATUS`, `parseGatewayError`, `GATEWAY_CONFLICT_CODES`) and no longer match message text:
  a 409 is recognised only by its `code`, which both gateways always send.
- `@meddleware/nft-gate-client` is `^0.0.17`.
- `createWalrusClient` refuses an `uploadRelayHost` that is not https unless it is on localhost (with or
  without an auth token), and `storageNodeUrlScheme: 'http'` unless the network is `localnet`.
- The relay fetch hook keeps a `Request`'s own headers when it adds the token, and refuses redirects on
  authenticated relay calls (`redirect: 'error'`), so the token never follows a redirect.
- Attribute errors are classified by the error `code` only. When a write or read finds no `metadata`
  field, the Blob object is confirmed first: `readBlobAttributes` and `setBlobAttributes` throw
  `no Walrus Blob object <id>` (or `not a Walrus Blob`) for a wrong id instead of returning `null` or
  taking the first-write path.

### Security

- The publish workflow runs lint and a real build, and refuses a tag while the newest localnet run on
  main is red (or no green run is under 72 hours old). A red scheduled localnet run opens a GitHub issue.
- The localnet harness is pinned: the Walrus checkout by commit, the images by digest, `access-gate-sui`
  by commit, `npm ci`; it no longer escalates to `sudo` unless `MW_ALLOW_SUDO=1`.

## [0.0.27] - 2026-10-09

### Changed

- Fixed: `fetchOwnedWalrusBlobs` listed no blobs on a live network since 0.0.23. Its strict parsing capped every integer field at u64's 20 digits, but a blob id is a u256 (up to 78 digits), so every real blob was skipped (the unit tests used one-digit ids). The id now accepts up to 78 digits and nothing above u256::MAX; the daily localnet integration suite, red since 2026-10-02, caught it

## [0.0.26] - 2026-10-08

### Changed (breaking, pre-v0.2)

- **Access proofs are audience-bound** (`@meddleware/nft-gate-client` 0.0.16): `createRelayAccessToken`
  and `createGatedAccess` take the `gateId` and `network` and sign `nft-gate:access:v2` over the
  relay's origin, gate, network, nonce and consume digest. `personalMessageForNonce` is now
  `personalMessage`.
- **A failed upload no longer costs a second registration.** The signed token is minted after
  register, right before each upload attempt, and a failed upload is retried on the same registration
  (up to 3 attempts, a fresh token each time) for a relay 5xx, a network error, a stale challenge or a
  `leased` conflict; `redeemed` still spends a new use. When attempts run out the error carries
  `getUploadRetry(err)`. `GatedAccess` gains `prepare()` and `resumed()`; `token(forceFresh)` is now
  `token({ forceFresh })`.
- **The stored consume is validated.** It is persisted as `{ digest, nftId, savedAt }`; a value that is
  malformed, for another pass, over 4 days old or from the future is dropped, and a resumed consume
  the gateway rejects (403) is consumed anew once. A consume result without a valid base58 digest is
  refused instead of stored.
- `epochs` must be an integer from 1 to the network's `max_epochs_ahead` (read live, 53 fallback) and
  `uploadRelayMaxTipMist` a positive safe integer, both checked before any wallet prompt.
- `./http`: `storeBlobViaPublisher` returns `{ blobId, kind, endEpoch?, blobObjectId? }` (an
  `alreadyCertified` answer creates no Blob object for you); redirects are refused and responses are
  size-capped; the aggregator trust is documented.
- `@mysten/sui` and `@mysten/walrus` are **peer dependencies** (`^2.33.2`, `~1.2.32`), also dev
  dependencies; `legacy-peer-deps` is gone and `npm ls --all` runs in CI.
- `SECURITY.md` states the real tip-cap behaviour and the Walrus data properties.

### Added

- Tests: the real SDK calls the relay `fetch` hook (hermetic), `manage.ts` first-write and
  missing-attribute paths, `uploadImageBytes` / `createBlobUploadFlow`.

## [0.0.25] - 2026-10-03

### Changed

- `@meddleware/nft-gate-client` ^0.0.15 (`sideEffects: false`).

## [0.0.24] - 2026-10-02

### Added

- `browserStorage()` (`./flow`): the page's `localStorage` as a `StorageLike` that never throws; where
  storage is unavailable (blocked site data, private modes, sandboxed frames) values stay in memory for
  the page. Apps pass it to the flow helpers instead of `window.localStorage`, whose mere access can
  throw.

### Changed

- `"sideEffects": false`: no module has import-time effects.

## [0.0.23] - 2026-10-02

### Changed

- `fetchOwnedWalrusBlobs` pages at most `MAX_OWNED_BLOB_PAGES` (100) and throws past it instead of
  looping on a node that always reports another page; objects are re-checked against the exact
  (normalised) Blob type; a blob with a missing or malformed id, size or end epoch is skipped
  instead of listed with an invented value (an end epoch of 0 used to show it as expired).
- `readBlob` caps the bytes it reads (`maxBytes`, default 100 MiB), on the declared length and while
  streaming.
- `storeBlobViaPublisher` requires a well-formed blob id in the publisher's response.
- `loadPendingCertifies` validates each stored entry field by field (the key must equal its
  `blobObjectId`) and drops malformed ones.
- `walrusBlobUrl` encodes the blob id.
- `noUncheckedIndexedAccess` is on; `uploadFile` throws if the SDK returns no write result.

## [0.0.22] - 2026-10-02

### Changed

- `@meddleware/nft-gate-client` 0.0.14: relay challenge requests time out (10 s by default,
  `timeoutMs` on `fetchRelayChallenge`), require an `https:` relay host (loopback `http:` allowed)
  and validate the response. The gated upload flow no longer waits forever on a hung gateway.

## [0.0.21] - 2026-10-01

### Added

- `runBlobUpload({ rpcUrl })`: the Sui endpoint for the Walrus client (default: the public Mysten
  full node), so an app's own RPC setting applies to uploads.

## [0.0.20] - 2026-09-30

### Added

- **`@meddleware/walrus-client/flow`** — the headless upload orchestrator `runBlobUpload`, moved
  from walrus-ui.
  - Relay access: `createGatedAccess` and `GatedAccess`.
  - Error conventions: `attachCertifyRetry` / `getCertifyRetry` and
    `attachDuplicateExisting` / `getDuplicateExisting`.
  - `isRedeemedConflict`, which also matches the message form and wrapped causes.
  - Persistence helpers: `consumeStorageKey`, `pendingCertifyKey`, `savePendingCertify`,
    `loadPendingCertifies`, `clearPendingCertify`.
  - Types: `UploadProgress`, `UploadStepKey`, `BlobUploadResult`, `ExistingCopy`, `StorageLike`.
  - A redeemed consume now retries the upload on the same registration instead of registering
    again.
  - An unlimited pass signs without consuming.
- **`@meddleware/walrus-client/http`** — `storeBlobViaPublisher`, `readBlob` and
  `requireHttpsEndpoint`, moved from seal-ui.

### Changed

- `@meddleware/nft-gate-client` `^0.0.13` (wire protocol only).

## [0.0.13] - 2026-09-17

### Added

- `homepage` in `package.json` — links to the Walrus Storage section of the documentation site.

### Changed

- Pinned `@meddleware/nft-gate-client` dependency to `~0.0.8`.

## [0.0.1] - 2026-08-27

### Added

- Initial release as `@meddleware/walrus-client` (renamed from internal `@meddleware/sui-walrus`)
- `createWalrusClient()` — configurable Walrus client factory with upload relay, WASM, and `rpcUrl` override support
- `uploadBytes` / `uploadLocalFile` — Node.js and browser blob upload (quilt)
- `uploadImageBytes` / `createBlobUploadFlow` — raw-blob variants for wallet/explorer-renderable assets
- `createUploadFlow` — multi-step browser upload flow for wallet-popup-safe signing
- `extendBlobLifetime` / `extendBlobLifetimeTransaction` — extend blob storage before expiry
- `setBlobAttributes` / `setBlobAttributesTransaction` / `readBlobAttributes` — on-chain metadata management
- `fetchOwnedWalrusBlobs` — enumerate all Walrus blobs owned by an address (dynamic type resolution, no hardcoded addresses)
- `createRelayAccessToken` / `buildAccessProofToken` / `fetchRelayChallenge` — NFT-gated relay access helpers
- Exported constants: `DEFAULT_RPC_URLS`, `PUBLIC_UPLOAD_RELAY_HOSTS`, `WALRUS_AGGREGATOR_HOSTS`
- `disableUploadRelay` option to bypass relay and write directly to Walrus storage nodes

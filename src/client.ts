/**
 * @file The Walrus client factory, the per-network defaults and the relay-aware `fetch`.
 *
 * Role: one place that decides how a client reaches Sui, the Walrus storage nodes and an upload relay, and enforces the rules that protect a person's data and tokens:
 * a relay must be https (loopback excepted), a tip is capped, and an access token is sent only to the relay's own origin and never follows a redirect. No package
 * address is hard-coded here (the SDK bundles the testnet and mainnet configs; a localnet's is supplied by the caller).
 *
 * Main exports: `createWalrusClient`, `relayAuthFetch`, `walrusBlobUrl`, the default host tables and `DEFAULT_UPLOAD_RELAY_MAX_TIP_MIST`. Tested in `tests/client.test.ts`.
 */
// The Sui gRPC client the Walrus extension is added to, and the Walrus extension with its bundled per-network package configs.
import { SuiGrpcClient } from '@mysten/sui/grpc'
import { walrus, TESTNET_WALRUS_PACKAGE_CONFIG, MAINNET_WALRUS_PACKAGE_CONFIG } from '@mysten/walrus'
import { assertTipCapMist } from './limits.js'
import type { WalrusPackageConfig } from '@mysten/walrus'

// Re-exported so a consumer can read the bundled ids (for display or a drift check) without a second import.
export { TESTNET_WALRUS_PACKAGE_CONFIG, MAINNET_WALRUS_PACKAGE_CONFIG }
export type { WalrusPackageConfig }

/** Supported Walrus network environments. */
export type WalrusNetwork = 'testnet' | 'mainnet'

/**
 * Network label accepted by {@link createWalrusClient}. `'localnet'` targets a local testbed and
 * REQUIRES a caller-supplied `walrusPackageConfig` + `rpcUrl` (the SDK bundles no localnet config).
 */
export type WalrusClientNetwork = WalrusNetwork | 'localnet'

/** Default Sui full-node RPC URLs, keyed by network. */
export const DEFAULT_RPC_URLS: Record<WalrusNetwork, string> = {
  testnet: 'https://fullnode.testnet.sui.io:443',
  mainnet: 'https://fullnode.mainnet.sui.io:443',
}

/**
 * Public Mysten-operated upload relays. Used as the default when no `uploadRelayHost`
 * is specified. An upload relay is REQUIRED for browser uploads — direct-to-storage-node
 * writes fail from browsers and constrained networks. Operators who run their own relay
 * should pass `uploadRelayHost` to `createWalrusClient` instead.
 */
export const PUBLIC_UPLOAD_RELAY_HOSTS: Record<WalrusNetwork, string> = {
  testnet: 'https://upload-relay.testnet.walrus.space',
  mainnet: 'https://upload-relay.mainnet.walrus.space',
}

/** Public Walrus aggregators (serve raw blob bytes at `/v1/blobs/<blobId>`). */
export const WALRUS_AGGREGATOR_HOSTS: Record<WalrusNetwork, string> = {
  testnet: 'https://aggregator.walrus-testnet.walrus.space',
  mainnet: 'https://aggregator.walrus-mainnet.walrus.space',
}

/**
 * Public URL that serves a RAW blob's bytes (e.g. a token icon). Only meaningful
 * for blobs written with `uploadImageBytes` / `writeBlob` (raw), NOT quilts.
 */
export function walrusBlobUrl(
  network: WalrusNetwork,
  blobId: string,
  aggregatorHost?: string,
): string {
  // A caller who runs their own aggregator passes it; otherwise the public one. The blob id is URL-encoded: it is base64url and may contain `-` and `_` only, but encoding is the safe default.
  const host = aggregatorHost ?? WALRUS_AGGREGATOR_HOSTS[network]
  return `${host}/v1/blobs/${encodeURIComponent(blobId)}`
}

/** Return the Walrus on-chain package config for the given network. */
export function getWalrusPackageConfig(network: WalrusNetwork) {
  // Anything that is not mainnet is the testnet config (the type allows only those two).
  return network === 'mainnet' ? MAINNET_WALRUS_PACKAGE_CONFIG : TESTNET_WALRUS_PACKAGE_CONFIG
}

/** Options accepted by {@link createWalrusClient}. */
export type CreateWalrusClientOptions = {
  /** Target network (default `'testnet'`). Use `'localnet'` with `walrusPackageConfig` + `rpcUrl`. */
  network?: WalrusClientNetwork
  /** Override the Sui JSON-RPC/gRPC fullnode URL. Defaults to the public Mysten endpoint for the network. */
  rpcUrl?: string
  /**
   * Custom Walrus on-chain package config (system object / staking pool / exchange ids). Supply this
   * to target a network the SDK does not bundle — e.g. a localnet testbed whose ids are harvested at
   * deploy time. When set it is passed to the Walrus extension in place of the bundled network config.
   * **Caller-supplied only** — never hardcode addresses here (keeps the "no hardcoded package
   * addresses" invariant intact; the value is discovered at runtime, e.g. from `.env.localnet`).
   */
  walrusPackageConfig?: WalrusPackageConfig
  /**
   * URL scheme used when contacting storage nodes. Defaults to `'https'`. Set `'http'` for a localnet
   * testbed whose storage nodes do not terminate TLS.
   */
  storageNodeUrlScheme?: 'http' | 'https'
  /** Optional WASM bundle URL for the Walrus WASM client. */
  wasmUrl?: string
  /**
   * Upload relay host URL. Defaults to the public Mysten relay for the network.
   * Operators running their own relay (e.g. Meddleware's NFT-gated relay) should
   * pass their relay URL here alongside `uploadRelayAuthToken`.
   */
  uploadRelayHost?: string
  /**
   * Bearer token for the upload relay `Authorization` header. Obtain via
   * `createRelayAccessToken` from the `access` module when the relay is NFT-gated.
   *
   * May be a **provider function** resolved per request instead of a static string. This lets a
   * retained upload flow be resumed with a FRESH token: an interrupted single-use upload keeps its
   * on-chain consume (the `consumeDigest`) but must present a new challenge signature on retry, so
   * the client reads the current token on each relay call rather than baking one in at construction.
   */
  uploadRelayAuthToken?: string | (() => string | undefined)
  /**
   * Maximum tip payment to the upload relay in MIST (default
   * {@link DEFAULT_UPLOAD_RELAY_MAX_TIP_MIST} = 0.005 SUI). The relay may request less; the SDK
   * refuses a relay whose tip exceeds this cap, so it must sit above any legitimate tip.
   */
  uploadRelayMaxTipMist?: number
  /**
   * When true, build a client with NO upload relay (direct-to-storage-node).
   * Overrides `uploadRelayHost` and the default relay fallback. Useful for
   * server-side Node.js scripts where relay infra is unnecessary.
   */
  disableUploadRelay?: boolean
}

/**
 * Create a Walrus client pre-configured for the given network and relay options.
 *
 * @example
 * ```ts
 * const client = createWalrusClient({ network: 'testnet' })
 * ```
 */
export function createWalrusClient({
  network = 'testnet',
  rpcUrl,
  walrusPackageConfig,
  storageNodeUrlScheme,
  wasmUrl,
  uploadRelayHost,
  uploadRelayAuthToken,
  uploadRelayMaxTipMist = DEFAULT_UPLOAD_RELAY_MAX_TIP_MIST,
  disableUploadRelay = false,
}: CreateWalrusClientOptions = {}) {
  // Validate the tip cap first: a zero, negative or fractional cap would make the SDK refuse every relay or accept any tip.
  assertTipCapMist(uploadRelayMaxTipMist)
  // localnet has no bundled RPC/relay default — the caller must supply rpcUrl (and, for uploads,
  // uploadRelayHost). Fall back to the public defaults only for the two bundled networks.
  const bundled = network === 'localnet' ? undefined : network
  const baseUrl = rpcUrl ?? (bundled ? DEFAULT_RPC_URLS[bundled] : undefined)
  if (!baseUrl) throw new Error("createWalrusClient: 'localnet' requires an explicit rpcUrl.")
  // disableUploadRelay wins over both an explicit host and the default fallback.
  const defaultRelay = bundled ? PUBLIC_UPLOAD_RELAY_HOSTS[bundled] : undefined
  const relayHost = disableUploadRelay ? undefined : (uploadRelayHost ?? defaultRelay)
  // The relay receives the blob and the signed tip transaction, so it must be https whether or not a token is configured.
  if (relayHost) assertSecureRelayHost(relayHost)
  // Plain-http storage nodes exist only on a local testbed.
  if (storageNodeUrlScheme === 'http' && network !== 'localnet') {
    throw new Error("createWalrusClient: storageNodeUrlScheme 'http' is accepted only for the 'localnet' network.")
  }
  // The walrus() extension only accepts a Sui client whose network is 'mainnet' | 'testnet' (it throws
  // "Walrus client only supports mainnet and testnet" otherwise). For localnet we label the gRPC
  // client 'testnet' — harmless, since the real contract ids come from walrusPackageConfig and the RPC
  // endpoint from baseUrl; the label is never used for resolution when packageConfig is supplied.
  const suiNetwork: WalrusNetwork = bundled ?? 'testnet'
  // The gRPC client, extended with the Walrus capabilities (`client.walrus`).
  return new SuiGrpcClient({
    network: suiNetwork,
    baseUrl,
  }).$extend(
    walrus({
      // A caller-supplied packageConfig targets a network the SDK doesn't bundle (e.g. localnet);
      // otherwise the Walrus extension reads the network from the gRPC client above.
      ...(walrusPackageConfig ? { packageConfig: walrusPackageConfig } : {}),
      ...(storageNodeUrlScheme ? { storageNodeUrlScheme } : {}),
      ...(wasmUrl ? { wasmUrl } : {}),
      ...(relayHost
        ? {
            uploadRelay: {
              host: relayHost,
              sendTip: { max: uploadRelayMaxTipMist },
              // The @mysten/walrus UploadRelayClient does NOT accept a `headers` option
              // (its options are only { host, fetch, timeout, onError }) — a `headers`
              // key is silently dropped, so an NFT-gated relay would never see the proof
              // and reject with "missing access proof". Inject the Authorization header
              // through the supported `fetch` hook instead (see relayAuthFetch).
              ...(uploadRelayAuthToken
                ? { fetch: relayAuthFetch(relayHost, uploadRelayAuthToken) }
                : {}),
            },
          }
        : {}),
    }),
  )
}

/**
 * Default client ceiling on the relay tip (MIST): 0.005 SUI, ~8× the worst-case tip of the operator's
 * linear `100_000 + 1/KiB` relay at a 100 MiB upload (624_288 MIST). It bounds what a hostile relay
 * can charge while never rejecting a legitimate upload. A relay with a higher tip needs a higher
 * `uploadRelayMaxTipMist`.
 */
export const DEFAULT_UPLOAD_RELAY_MAX_TIP_MIST = 5_000_000

/**
 * Build a `fetch` that adds `Authorization: Bearer <token>` to requests whose origin is the
 * relay's origin — and to nothing else. The token (or provider) is resolved per request so a
 * resumed flow presents a fresh proof. A token is never sent over plain http except to a local
 * development host.
 *
 * @param relayHost - The configured upload relay base URL.
 * @param token - The access-proof token, or a provider returning it.
 */
export function relayAuthFetch(
  relayHost: string,
  token: string | (() => string | undefined),
): (url: RequestInfo | URL, init?: RequestInit) => Promise<Response> {
  // Only requests to this origin get the token.
  const relayOrigin = new URL(relayHost).origin
  return (url, init) => {
    // `fetch` accepts a string, a URL or a Request; normalise to a URL to compare origins, keeping the Request for its headers.
    const request = url instanceof Request ? url : undefined
    const href = typeof url === 'string' ? url : url instanceof URL ? url.href : (url as Request).url
    const target = new URL(href)
    // A provider is read now, per request, so a resumed flow presents a fresh proof.
    const value = typeof token === 'function' ? token() : token
    // No token, or another origin (a storage node, say): pass through untouched. The header is never added to a third party's request.
    if (!value || target.origin !== relayOrigin) return globalThis.fetch(url, init)
    // A token over plain http would cross the network in the clear: refuse (the relay host is checked at creation, this guards a later redirect-like URL).
    if (target.protocol !== 'https:' && !isLoopbackHost(target.hostname)) {
      // The origin only: the full address can carry a user name, a password or a query key (CONF lens: never echo an address).
      throw new Error(`walrus-storage-client: refusing to send auth token over non-https URL (${target.origin})`)
    }
    // A Request keeps its own headers (init.headers, when given, adds to or overrides them), so
    // passing `headers` below never drops what the caller built the Request with.
    const headers = new Headers(request?.headers)
    new Headers(init?.headers).forEach((v, k) => headers.set(k, v))
    headers.set('Authorization', `Bearer ${value}`)
    // The token must never follow a redirect to another origin: fail closed instead.
    return globalThis.fetch(url, { ...init, headers, redirect: 'error' })
  }
}

/** True for a hostname that only this machine can reach (the one place plain http is acceptable). */
function isLoopbackHost(hostname: string): boolean {
  // The three spellings of this machine.
  return hostname === 'localhost' || hostname === '127.0.0.1' || hostname === '[::1]'
}

/**
 * Refuse an upload relay that is not https, unless it is on this machine: the relay receives the
 * blob and the signed tip transaction, which must not cross a network in the clear. Applies whether
 * or not an auth token is configured.
 */
function assertSecureRelayHost(relayHost: string): void {
  let url: URL
  // A string that does not parse is a configuration error; the message does not echo it (it could carry credentials).
  try {
    url = new URL(relayHost)
  } catch {
    throw new Error('createWalrusClient: uploadRelayHost is not a valid URL.')
  }
  if (url.protocol !== 'https:' && !(url.protocol === 'http:' && isLoopbackHost(url.hostname))) {
    throw new Error('createWalrusClient: uploadRelayHost must be https (plain http is accepted only for localhost).')
  }
}

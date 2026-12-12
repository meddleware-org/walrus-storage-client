#!/usr/bin/env bash
# Shared helpers for the Walrus localnet harness. Source this; do not execute directly.
# The variables defined here are consumed by the scripts that source this file.
# shellcheck disable=SC2034
set -euo pipefail

# ── paths ─────────────────────────────────────────────────────────────────────
LN_SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LN_ROOT="$(cd "${LN_SCRIPTS_DIR}/.." && pwd)"          # …/walrus-storage-client/localnet
LN_UPSTREAM="${LN_ROOT}/.walrus-upstream"               # cloned MystenLabs/walrus checkout
LN_GENERATED="${LN_ROOT}/generated"                     # harvested configs (gitignored)
LN_ENV_FILE="${LN_ROOT}/.env.localnet"                  # the contract every suite consumes

# ── tunables (override via env) ───────────────────────────────────────────────
# Upstream Walrus repo + ref providing docker/local-testbed. Pin to a RECENT release that still ships
# docker/local-testbed and is internally self-consistent (its image, deploy script, bundled contracts
# and Sui node all match) — so no downgrade or script patching is needed. `main` has dropped
# local-testbed, so we track the latest release that keeps it. The checkout is pinned by COMMIT SHA
# (a tag can be moved): WALRUS_RELEASE_TAG names the release for humans and for the image tag, and
# the SHA below is that tag's commit (git ls-remote https://github.com/MystenLabs/walrus.git
# refs/tags/<tag>). To move to another release, change the three defaults together (tag, SHA,
# image digest), or override WALRUS_REPO_REF / WALRUS_RELEASE_TAG / WALRUS_IMAGE_NAME for a one-off.
WALRUS_REPO_URL="${WALRUS_REPO_URL:-https://github.com/MystenLabs/walrus.git}"
# The default release (the testnet release the platform runs, 2026-12-12; Sui 1.85 refuses the contracts of testnet-v1.56.0, whose `display::new` now aborts).
WALRUS_DEFAULT_TAG="testnet-v1.61.0"
WALRUS_RELEASE_TAG="${WALRUS_RELEASE_TAG:-${WALRUS_DEFAULT_TAG}}"
WALRUS_RELEASE_SHA="4d3fb2ea77a672eb460f109040b798cc2b925714"          # MystenLabs/walrus @ testnet-v1.61.0
WALRUS_RELEASE_IMAGE_DIGEST="sha256:d6bee62b811483aba64018ca275c489e3a266c0962160dc4d2aa7409103998ea" # mysten/walrus-service:testnet-v1.61.0
# The checkout ref: the pinned SHA while the release tag is the default; a non-default tag is used
# as given (no SHA is known for it).
if [ "${WALRUS_RELEASE_TAG}" = "${WALRUS_DEFAULT_TAG}" ]; then
  WALRUS_REPO_REF="${WALRUS_REPO_REF:-${WALRUS_RELEASE_SHA}}"
  WALRUS_IMAGE_DIGEST_SUFFIX="@${WALRUS_RELEASE_IMAGE_DIGEST}"
else
  WALRUS_REPO_REF="${WALRUS_REPO_REF:-${WALRUS_RELEASE_TAG}}"
  WALRUS_IMAGE_DIGEST_SUFFIX=""
fi

# The upstream compose hardcodes a stale image digest; override to the release image so the binary
# matches the pinned ref. Pinned by digest (tags are mutable: testnet-v1.55.2 was re-pushed with a
# different CLI). Our patched deploy script (MW_PATCH_DEPLOY=1) remains the layer that selects flags
# matching the binary API. Override WALRUS_IMAGE_NAME to test with a different image.
export WALRUS_IMAGE_NAME="${WALRUS_IMAGE_NAME:-mysten/walrus-service:${WALRUS_RELEASE_TAG}${WALRUS_IMAGE_DIGEST_SUFFIX}}"
# The Sui node image (validators + faucet + fullnode). The upstream compose uses the floating
# `mysten/sui-tools:mainnet` tag, which moves with every mainnet release: on 2026-10-21 it moved to a
# build that serves gRPC only (JSON-RPC answers 404), which silently broke the WAL lookup below and
# turned the nightly red. Pinned by digest (tag mainnet-v1.85.2, moved from 1.82.3 on 2026-12-12: the 3.x SDK the harness now uses refuses a node older than the one that sends the list watermark's
# cursor position, "servers that predate cursor positions") so a Sui release can no longer change the testbed under us; move it deliberately (the Sui CLI that CI installs only has to speak gRPC to it).
# testbed.override.yml applies it to the sui-localnet service.
export SUI_TOOLS_IMAGE="${SUI_TOOLS_IMAGE:-mysten/sui-tools:mainnet-v1.85.2@sha256:3809955a2f449d54a6c2351cc8ad534c4b3a293cb7e6f0cc833629e46c417ffb}"
# The upstream compose that stands up Sui (validators + faucet + fullnode) + 4 walrus nodes.
UPSTREAM_COMPOSE="${LN_UPSTREAM}/docker/local-testbed/docker-compose.yaml"
# Our override — publishes the Sui fullnode + faucet ports to the host (upstream exposes none).
# Always applied.
TESTBED_OVERRIDE="${LN_ROOT}/testbed.override.yml"
# Override that remounts our patched deploy script + version-matched contracts. Enabled by default
# (MW_PATCH_DEPLOY=1). The `testnet-v1.56.0` image tag uses `--contract-dir` (matching the
# upstream deploy script), so our patched script auto-detects and uses the same flag. Set
# MW_PATCH_DEPLOY=0 only if you are testing with a verified internally-consistent image+script pair.
MW_PATCH_DEPLOY="${MW_PATCH_DEPLOY:-1}"
DEPLOY_PATCH_OVERRIDE="${LN_ROOT}/deploy-patch.override.yml"
# Our upload-relay compose (layers on top of the testbed network).
RELAY_COMPOSE="${LN_ROOT}/relay.compose.yml"
# Patched deploy script mounted over the upstream one by the deploy patch override (absolute path —
# compose resolves relative bind paths against the upstream compose dir, so this must be absolute).
export MW_DEPLOY_SCRIPT="${LN_ROOT}/files/deploy-walrus.sh"
# The pinned walrus checkout ships the version-matched Move contracts at contracts/. We mount them so
# the deploy builds contracts that match the (same-tag) image's compiler — deterministic, no reliance
# on the image bundling contracts or on walrus-docs latest being compiler-compatible.
export MW_CONTRACTS_DIR="${LN_UPSTREAM}/contracts"
# The walrus-deploy writes object ids into a Docker VOLUME (not a host path): the file
# `/opt/walrus/outputs/deploy` holds space-separated `system_object 0x…` lines (see the upstream
# files/run-walrus.sh, which harvests them the same way). We read it via a throwaway container.
DEPLOY_OUTPUTS_MOUNT="/opt/walrus/outputs"

# Run the testbed compose. Always applies our port-publishing override and the deploy-patch (which
# mounts the pinned contracts + patched deploy script). MW_PATCH_DEPLOY defaults to 1; set to 0
# only for testing a known-good upstream image+script pair.
testbed_compose() {
  local files=(-f "${UPSTREAM_COMPOSE}" -f "${TESTBED_OVERRIDE}")
  [ "${MW_PATCH_DEPLOY}" = "1" ] && files+=(-f "${DEPLOY_PATCH_OVERRIDE}")
  dock compose "${files[@]}" "$@"
}

# Discover the project-namespaced deploy-outputs volume (e.g. local-testbed_walrus-deploy-outputs).
# `|| true` so a no-match doesn't abort a `set -e` caller via pipefail (the caller checks emptiness).
deploy_outputs_volume() { dock volume ls --format '{{.Name}}' | { grep -E 'walrus-deploy-outputs' || true; } | head -1; }

# Storage prices the testbed is deployed with (FROST). files/deploy-walrus.sh reads them (the deploy-patch
# override passes them in), and bootstrap derives the WAL it must deliver from them:
#   cost(blob) = (storage_price * epochs + write_price) * encoded_units      (e.g. 1 unit, 3 epochs: 16)
# LN_WAL_MIN_FROST is a floor with a wide margin (units, epochs and the safety factor below), used to
# fail bootstrap fast when the funding step did not deliver; the suites additionally check the exact
# cost from the live system object (tests/integration/harness.ts).
export LN_STORAGE_PRICE="${LN_STORAGE_PRICE:-5}"
export LN_WRITE_PRICE="${LN_WRITE_PRICE:-1}"
LN_WAL_MAX_UNITS="${LN_WAL_MAX_UNITS:-1024}"    # encoded units of one test blob, generous
LN_WAL_MAX_EPOCHS="${LN_WAL_MAX_EPOCHS:-53}"    # the contract's max epochs ahead
LN_WAL_MARGIN="${LN_WAL_MARGIN:-10}"            # safety factor
LN_WAL_MIN_FROST="$(( (LN_STORAGE_PRICE * LN_WAL_MAX_EPOCHS + LN_WRITE_PRICE) * LN_WAL_MAX_UNITS * LN_WAL_MARGIN ))"

LN_RPC_URL="${LN_RPC_URL:-http://127.0.0.1:9000}"
LN_FAUCET_URL="${LN_FAUCET_URL:-http://127.0.0.1:9123/gas}"
LN_RELAY_HOST="${LN_RELAY_HOST:-http://127.0.0.1:57391}"
LN_AGGREGATOR_HOST="${LN_AGGREGATOR_HOST:-http://127.0.0.1:57392}"

# Fixed localnet deployer keypair (for localnet testing ONLY; never used for production).
# SECURITY: this private key IS committed to the repository, deliberately: it is a PUBLIC, burned
# key that only ever controls funds on an ephemeral local testbed (faucet SUI and deploy-minted
# WAL that vanish with `down.sh --clean`). Anyone can read it, so NEVER fund this address on
# testnet or mainnet and never reuse it for a long-lived service. It exists solely to bootstrap the
# testbed so walrus-deploy and bootstrap scripts can transfer WAL to test addresses (localnet has no
# SUI→WAL exchange). The runtime keystore is generated from it by up.sh (in generated/, ignored).
FIXED_DEPLOYER_ADDR="0x222456ac3f6afb4bb9a10f6eae82fc8d3ac2ae3ea4c27b1516914b1708ba838c"
# Raw Ed25519 private key in base64 (32 bytes — no scheme byte prefix). This is the format
# accepted by `sui keytool import <key> ed25519`. The keystore is generated at runtime by up.sh
# from this key; it is NOT committed to the repository.
FIXED_DEPLOYER_PRIVKEY_B64="/zxu5t+Ezf/vyxzLWalUNt7Itw8gfiMNbQpFMYXXOVU="
# The deployer config (client.yaml + sui.keystore) is mounted into walrus-deploy at runtime.
DEPLOYER_SUI_CFG_DIR="${LN_ROOT}/config/deployer-sui-config"
# Dedicated Sui CLI state for the testbed. bootstrap-localnet.sh exports SUI_CONFIG_DIR to this
# path, so every `sui` call it makes (and the access_gate publish it runs) reads and writes only
# here — never the operator's ~/.sui (active env, active address, keystore).
LN_SUI_CONFIG_DIR="${LN_ROOT}/.sui"
# Absolute path to the RUNTIME copy of the deployer config (in generated/, which is gitignored).
# up.sh copies DEPLOYER_SUI_CFG_DIR here before starting the testbed. Exported so testbed.override.yml
# can reference it — compose resolves relative paths in override files against the FIRST compose
# file's directory (the upstream checkout), not the override's directory, so we must use absolute paths.
export MW_DEPLOYER_RUNTIME_CFG="${LN_GENERATED}/deployer-sui-config"

# Logging helpers. `log` prints progress (cyan), `warn` a problem that does not stop the run (yellow, to stderr), `die` a fatal one (red, to stderr, exit 1).
# Usage: log <message...>
log()  { printf '\033[1;36m[localnet]\033[0m %s\n' "$*"; }
# Usage: warn <message...>
warn() { printf '\033[1;33m[localnet]\033[0m %s\n' "$*" >&2; }
# Usage: die <message...>   (never returns)
die()  { printf '\033[1;31m[localnet]\033[0m %s\n' "$*" >&2; exit 1; }

# Stop unless a tool is installed.   Usage: require <command>
require() { command -v "$1" >/dev/null 2>&1 || die "missing required tool: $1"; }

# Docker invocation. Direct access is the default. The harness never escalates on its own: when the
# current user cannot reach the daemon (no docker group), it stops with guidance, and only runs
# `sudo -E docker` when you opt in explicitly with MW_ALLOW_SUDO=1 (the same switch gates the two
# `sudo rm -rf` clean-ups in bootstrap-localnet.sh and down.sh). That keeps the harness running as
# YOUR user (so `sui` uses your keystore) while docker works via sudo per call, by choice.
# -E preserves the calling environment so Docker Compose can interpolate exported vars like
# MW_DEPLOYER_RUNTIME_CFG, MW_DEPLOY_SCRIPT, MW_CONTRACTS_DIR. We also write those vars to the
# testbed .env file (see write_testbed_env) as a belt-and-suspenders measure, since some sudoers
# configs honour env_reset and may drop even -E-preserved variables.
MW_ALLOW_SUDO="${MW_ALLOW_SUDO:-0}"
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  MW_DOCKER=(docker)
elif [ "${MW_ALLOW_SUDO}" = "1" ]; then
  MW_DOCKER=(sudo -E docker)
else
  die "cannot reach the Docker daemon as this user. Add yourself to the docker group (sudo usermod -aG docker \$USER, then re-login), or opt in to sudo for docker with MW_ALLOW_SUDO=1."
fi
# Run docker the way the check above decided (directly, or through sudo by explicit opt-in).   Usage: dock <docker args...>
dock() { "${MW_DOCKER[@]}" "$@"; }

# Write compose variable overrides to the testbed .env file so Docker Compose can interpolate them
# even when dock() invokes sudo (which strips user-defined env vars by default on many systems).
# Must be called after the upstream checkout exists (i.e. after git checkout in up.sh).
write_testbed_env() {
  local testbed_dir="${LN_UPSTREAM}/docker/local-testbed"
  [ -d "${testbed_dir}" ] || return 0
  printf 'WALRUS_IMAGE_NAME=%s\nMW_DEPLOYER_RUNTIME_CFG=%s\nMW_DEPLOY_SCRIPT=%s\nMW_CONTRACTS_DIR=%s\nSUI_TOOLS_IMAGE=%s\nLN_STORAGE_PRICE=%s\nLN_WRITE_PRICE=%s\n' \
    "${WALRUS_IMAGE_NAME}" "${MW_DEPLOYER_RUNTIME_CFG}" "${MW_DEPLOY_SCRIPT}" "${MW_CONTRACTS_DIR}" \
    "${SUI_TOOLS_IMAGE}" "${LN_STORAGE_PRICE}" "${LN_WRITE_PRICE}" \
    > "${testbed_dir}/.env"
}

# Poll a shell condition until it succeeds or a timeout elapses.
#   wait_until <timeout_secs> <label> <cmd...>
wait_until() {
  local timeout="$1" label="$2"; shift 2
  local start; start="$(date +%s)"
  until "$@" >/dev/null 2>&1; do
    if (( $(date +%s) - start >= timeout )); then die "timed out waiting for: ${label}"; fi
    sleep 2
  done
  log "ready: ${label}"
}

# Extract a scalar from a YAML file without a yaml dependency (simple `key: value` lines).
yaml_scalar() { # yaml_scalar <file> <key>
  sed -n "s/^[[:space:]]*$2:[[:space:]]*\"\{0,1\}\([^\"]*\)\"\{0,1\}[[:space:]]*$/\1/p" "$1" | head -1
}

# WAL lookups go through the Sui CLI (gRPC), NOT the fullnode's JSON-RPC: current Sui nodes no longer
# serve JSON-RPC (it answers 404), and a curl against it fails silently. The CLI must already point at
# the localnet env (bootstrap-localnet.sh exports SUI_CONFIG_DIR and switches to it).
#   wal_balance_json <address>   → the CLI's `balance --with-coins --json` output ('' on error)
#   wal_largest_coin <address>   → "<coinType> <coinObjectId> <balance>" of its largest WAL coin ('' if none)
#   wal_total <address>          → the address's total WAL balance in FROST (0 if none)
# The Sui CLI's JSON balance listing for an address ('' on error, so a caller can test for emptiness).
wal_balance_json() { sui client balance "$1" --with-coins --json 2>/dev/null || true; }
# The address's largest WAL coin as "<coinType> <coinObjectId> <balance>" ('' if none). The embedded Python walks the JSON for any object with a `coins` list,
# because the CLI's nesting differs between versions; a parse error goes to stderr and the result is '' (never a made-up coin).
wal_largest_coin() {
  wal_balance_json "$1" | python3 -c '
import sys, json
def walk(x):
    if isinstance(x, list):
        for i in x: yield from walk(i)
    elif isinstance(x, dict):
        if "coins" in x: yield x
        else:
            for v in x.values(): yield from walk(v)
try:
    best = None
    for e in walk(json.load(sys.stdin)):
        for c in e["coins"]:
            if c["coinType"].endswith("::wal::WAL") and (best is None or int(c["balance"]) > int(best["balance"])):
                best = c
    if best: print(best["coinType"], best["coinObjectId"], best["balance"])
except Exception as err:
    sys.stderr.write("wal_largest_coin: " + str(err) + "\n")
' 2>/dev/null || true
}
# The address's total WAL balance in FROST (0 if none or on error), summed over every WAL coin in the same walk as above.
wal_total() {
  wal_balance_json "$1" | python3 -c '
import sys, json
def walk(x):
    if isinstance(x, list):
        for i in x: yield from walk(i)
    elif isinstance(x, dict):
        if "coins" in x: yield x
        else:
            for v in x.values(): yield from walk(v)
total = 0
try:
    for e in walk(json.load(sys.stdin)):
        for c in e["coins"]:
            if c["coinType"].endswith("::wal::WAL"): total += int(c["balance"])
except Exception: pass
print(total)
' 2>/dev/null || echo 0
}

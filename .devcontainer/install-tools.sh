#!/usr/bin/env bash
# Install the optional analysis engines REA can use but never bundles or
# auto-installs. Each is pinned to a version REA verifies and is exposed to REA
# through the REA_* environment variables set in devcontainer.json.
#
# Everything lands under /opt/rea-tools, which devcontainer.json keeps on a named
# volume, so this script is a slow first run and fast on later container creates:
# each step is skipped when its pinned output already exists. Downloaded assets
# are checksum-verified where upstream publishes a digest.
set -euo pipefail

TOOLS_ROOT=/opt/rea-tools

# Pinned versions (keep in step with the paths in devcontainer.json).
WABT_VERSION=1.0.42
JADX_VERSION=0.8.0
JADX_SHA256=4b9a01c23845c123c217840182d2b5f2c26a7ca20dec3d08810b310fc80a2372
APKTOOL_VERSION=3.0.3
BINWALK_VERSION=3.1.0
UNBLOB_VERSION=26.6.4
PWNTOOLS_VERSION=4.15.0
WAKARU_VERSION=1.14.0

log() { echo "[install-tools] $*"; }

# A fresh named volume is root-owned; hand it to the container user, as
# install-ghidra.sh does for /opt/ghidra. Harmless once already owned.
if [[ ! -w "${TOOLS_ROOT}" ]]; then
  sudo mkdir -p "${TOOLS_ROOT}"
  sudo chown "$(id -u):$(id -g)" "${TOOLS_ROOT}"
fi
mkdir -p "${TOOLS_ROOT}"

# cargo comes from the rust devcontainer feature; make sure it is on PATH even
# in this non-login shell.
if ! command -v cargo >/dev/null 2>&1; then
  export PATH="/usr/local/cargo/bin:${PATH}"
fi

# ---------------------------------------------------------------------------
# System packages
#   util-linux (prlimit) + procps (ps): REA prerequisites for the Linux
#     firmware/pcap/signal providers.
#   tshark (+ capinfos from wireshark-common): recorded packet-capture analysis.
#   libmagic1 + the extractor CLIs: runtime dependencies Unblob shells out to.
# ---------------------------------------------------------------------------
log "Installing system packages (tshark, extractor utilities, prerequisites)"
export DEBIAN_FRONTEND=noninteractive
# REA only reads captures, so TShark does not need setuid capture; answer the
# debconf prompt up front to keep the install non-interactive.
echo "wireshark-common wireshark-common/install-setuid boolean false" | sudo debconf-set-selections
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  util-linux procps libmagic1 \
  tshark \
  p7zip-full unar zstd lz4 lzop lziprecover e2fsprogs \
  android-sdk-libsparse-utils liblzo2-dev zlib1g-dev
# sasquatch (vendor-patched squashfs) is not packaged; add it by hand if a
# target needs non-standard SquashFS extraction.

# ---------------------------------------------------------------------------
# WABT — WebAssembly Binary Toolkit (inspect_wasm_artifact)
# ---------------------------------------------------------------------------
WABT_DIR="${TOOLS_ROOT}/wabt-${WABT_VERSION}"
if [[ ! -x "${WABT_DIR}/bin/wasm2wat" ]]; then
  log "Installing WABT ${WABT_VERSION}"
  tmp="$(mktemp -d)"
  asset="wabt-${WABT_VERSION}-linux-x64.tar.gz"
  curl -fL --retry 3 -o "${tmp}/${asset}" \
    "https://github.com/WebAssembly/wabt/releases/download/${WABT_VERSION}/${asset}"
  tar -xzf "${tmp}/${asset}" -C "${TOOLS_ROOT}"
  rm -rf "${tmp}"
fi

# ---------------------------------------------------------------------------
# jadx-headless-mcp — Android APK/DEX decompilation (inspect_android_*)
# ---------------------------------------------------------------------------
JADX_JAR="${TOOLS_ROOT}/jadx-headless-mcp-${JADX_VERSION}-all.jar"
if [[ ! -f "${JADX_JAR}" ]]; then
  log "Installing jadx-headless-mcp ${JADX_VERSION}"
  curl -fL --retry 3 -o "${JADX_JAR}" \
    "https://github.com/1013503897/jadx-headless-mcp/releases/download/v${JADX_VERSION}/jadx-headless-mcp-${JADX_VERSION}-all.jar"
  echo "${JADX_SHA256}  ${JADX_JAR}" | sha256sum --check --strict
fi

# ---------------------------------------------------------------------------
# apktool — Android resource decoding (decode_android_resources)
# A tiny java -jar wrapper (one of the forms REA accepts) pointed at the jar.
# ---------------------------------------------------------------------------
APKTOOL_DIR="${TOOLS_ROOT}/apktool"
APKTOOL_JAR="${APKTOOL_DIR}/apktool-${APKTOOL_VERSION}.jar"
mkdir -p "${APKTOOL_DIR}"
if [[ ! -f "${APKTOOL_JAR}" ]]; then
  log "Installing apktool ${APKTOOL_VERSION}"
  curl -fL --retry 3 -o "${APKTOOL_JAR}" \
    "https://github.com/iBotPeaches/Apktool/releases/download/v${APKTOOL_VERSION}/apktool_${APKTOOL_VERSION}.jar"
fi
cat > "${APKTOOL_DIR}/apktool" <<EOF
#!/usr/bin/env bash
exec java -jar "${APKTOOL_JAR}" "\$@"
EOF
chmod +x "${APKTOOL_DIR}/apktool"

# ---------------------------------------------------------------------------
# binwalk v3 — firmware signature scanning (inspect_firmware_regions)
# Rust crate with no prebuilt Linux binary; built once into its own --root.
# ---------------------------------------------------------------------------
BINWALK_ROOT="${TOOLS_ROOT}/binwalk"
if ! "${BINWALK_ROOT}/bin/binwalk" --version 2>/dev/null | grep -q "${BINWALK_VERSION}"; then
  log "Building binwalk ${BINWALK_VERSION} with cargo (one-time; slow)"
  cargo install binwalk --version "${BINWALK_VERSION}" --root "${BINWALK_ROOT}" --force
fi

# ---------------------------------------------------------------------------
# Unblob — firmware extraction (extract_firmware). Isolated venv.
# ---------------------------------------------------------------------------
UNBLOB_VENV="${TOOLS_ROOT}/unblob-venv"
if ! "${UNBLOB_VENV}/bin/unblob" --version 2>/dev/null | grep -q "${UNBLOB_VERSION}"; then
  log "Installing Unblob ${UNBLOB_VERSION}"
  rm -rf "${UNBLOB_VENV}"
  python3 -m venv "${UNBLOB_VENV}"
  "${UNBLOB_VENV}/bin/pip" install --upgrade pip
  "${UNBLOB_VENV}/bin/pip" install "unblob==${UNBLOB_VERSION}"
fi

# ---------------------------------------------------------------------------
# pwntools — ELF layout / core-dump diagnostics
# (inspect_binary_layout, inspect_recorded_crash). Isolated venv.
# ---------------------------------------------------------------------------
PWNTOOLS_VENV="${TOOLS_ROOT}/pwntools-venv"
if ! "${PWNTOOLS_VENV}/bin/python" -c "import pwnlib,sys; sys.exit(0 if pwnlib.__version__=='${PWNTOOLS_VERSION}' else 1)" 2>/dev/null; then
  log "Installing pwntools ${PWNTOOLS_VERSION}"
  rm -rf "${PWNTOOLS_VENV}"
  python3 -m venv "${PWNTOOLS_VENV}"
  "${PWNTOOLS_VENV}/bin/pip" install --upgrade pip
  "${PWNTOOLS_VENV}/bin/pip" install "pwntools==${PWNTOOLS_VERSION}"
fi

# ---------------------------------------------------------------------------
# Wakaru — JavaScript source recovery / unminify (recover_javascript_sources)
# Installed to the global npm prefix, where `rea` itself lives.
# ---------------------------------------------------------------------------
WAKARU_BIN="$(npm config get prefix)/bin/wakaru"
if ! "${WAKARU_BIN}" --version 2>/dev/null | grep -q "${WAKARU_VERSION}"; then
  log "Installing Wakaru ${WAKARU_VERSION}"
  npm install -g "wakaru@${WAKARU_VERSION}"
fi

log "Done. REA's optional providers are installed; rea doctor (run next by setup-rea.sh) should report them available."

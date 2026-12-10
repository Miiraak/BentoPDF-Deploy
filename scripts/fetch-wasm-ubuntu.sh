#!/usr/bin/env bash
# =============================================================================
# fetch-wasm.sh — Prepare local WASM/OCR assets for Docker build
#
# Usage:
#   ./scripts/fetch-wasm.sh
#
# Optional environment variables:
#   OCR_LANGS   Comma-separated Tesseract languages
#
# Requirements:
#   bash, node, npm, git, grep, sed, gzip, find
#   wget or curl
# =============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

# -----------------------------------------------------------------------------
# Dependencies
# -----------------------------------------------------------------------------

for cmd in node npm git grep sed gzip find cp mkdir mktemp; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing dependency: $cmd" >&2
        exit 1
    fi
done

if command -v wget >/dev/null 2>&1; then
    DOWNLOAD_CMD="wget"
elif command -v curl >/dev/null 2>&1; then
    DOWNLOAD_CMD="curl"
else
    echo "Missing dependency: wget or curl" >&2
    exit 1
fi

download() {
    if [[ "$DOWNLOAD_CMD" == "wget" ]]; then
        wget -qO- "$1"
    else
        curl -fsSL "$1"
    fi
}

# -----------------------------------------------------------------------------
# BentoPDF version
# -----------------------------------------------------------------------------

_COMPOSE_VERSION=$(
    grep -m1 'BENTOPDF_VERSION' "$ROOT_DIR/docker-compose.yml" || true
)

BENTOPDF_VERSION=$(
    printf '%s\n' "$_COMPOSE_VERSION" | sed -n 's/.*"\([^"]*\)".*/\1/p'
)

if [[ -z "$BENTOPDF_VERSION" ]]; then
    echo "Unable to read BENTOPDF_VERSION from docker-compose.yml." >&2
    exit 1
fi

# -----------------------------------------------------------------------------
# OCR languages
# -----------------------------------------------------------------------------

_COMPOSE_LANGS=$(
    grep -m1 'VITE_TESSERACT_AVAILABLE_LANGUAGES:' \
        "$ROOT_DIR/docker-compose.yml" || true
)

_COMPOSE_LANGS=$(
    printf '%s\n' "$_COMPOSE_LANGS" | sed -n 's/.*"\([^"]*\)".*/\1/p'
)

OCR_LANGS="${OCR_LANGS:-${_COMPOSE_LANGS:-eng,fra}}"

if [[ ! "$OCR_LANGS" =~ ^[a-z_]+(,[a-z_]+)*$ ]]; then
    echo "OCR_LANGS must contain comma-separated language codes without spaces." >&2
    exit 1
fi

IFS=',' read -ra LANG_ARRAY <<< "$OCR_LANGS"

# -----------------------------------------------------------------------------
# Header
# -----------------------------------------------------------------------------

echo "======================================================="
echo " fetch-wasm — BentoPDF ${BENTOPDF_VERSION}"
echo " OCR languages: ${OCR_LANGS}"
echo "======================================================="

# -----------------------------------------------------------------------------
# Read BentoPDF package-lock.json
# -----------------------------------------------------------------------------

echo ""
echo "Reading package versions from BentoPDF ${BENTOPDF_VERSION}..."

RAW_URL="https://raw.githubusercontent.com/alam00000/bentopdf/refs/tags/${BENTOPDF_VERSION}/package-lock.json"

if ! PKGJSON=$(download "$RAW_URL"); then
    echo "Unable to download package-lock.json for ${BENTOPDF_VERSION}." >&2
    exit 1
fi

read_ver() {
    printf '%s' "$PKGJSON" | node -e '
const pkg = JSON.parse(require("fs").readFileSync(0, "utf8"));

const packagePath = "node_modules/" + process.argv[1];
const entry = pkg.packages && pkg.packages[packagePath];
const version = entry && entry.version;

if (!version) {
    console.error("Version missing from lockfile: " + process.argv[1]);
    process.exit(1);
}

console.log(version);
' "$1"
}

LIBREOFFICE_VER=$(read_ver "@matbee/libreoffice-converter")
TESSERACT_VER=$(read_ver "tesseract.js")
TESSERACT_CORE_VER=$(read_ver "tesseract.js-core")

echo "  LibreOffice Converter : ${LIBREOFFICE_VER}"
echo "  Tesseract.js          : ${TESSERACT_VER}"
echo "  Tesseract.js Core     : ${TESSERACT_CORE_VER}"
echo "  PyMuPDF WASM          : latest"
echo "  Ghostscript WASM      : latest"
echo "  CoherentPDF           : latest"

# -----------------------------------------------------------------------------
# Temporary workspace
# -----------------------------------------------------------------------------

WORKDIR=$(mktemp -d)
trap 'rm -rf -- "$WORKDIR"' EXIT

printf '%s\n' '{"name":"fetch-wasm-temp","private":true,"version":"0.0.0"}' \
    > "$WORKDIR/package.json"

cd "$WORKDIR"

# -----------------------------------------------------------------------------
# NPM packages
# -----------------------------------------------------------------------------

NPM_PKGS=(
    "@matbee/libreoffice-converter@${LIBREOFFICE_VER}"
    "tesseract.js@${TESSERACT_VER}"
    "tesseract.js-core@${TESSERACT_CORE_VER}"
    "@bentopdf/pymupdf-wasm"
    "@bentopdf/gs-wasm"
    "coherentpdf"
)

for lang in "${LANG_ARRAY[@]}"; do
    NPM_PKGS+=("@tesseract.js-data/${lang}")
done

echo ""
echo "Installing npm packages..."

npm install --no-save \
    --fetch-retries=3 \
    --fetch-retry-mintimeout=30000 \
    --fetch-timeout=300000 \
    "${NPM_PKGS[@]}"

# -----------------------------------------------------------------------------
# Destination
# -----------------------------------------------------------------------------

DEST="$ROOT_DIR/wasm"

echo ""
echo "Copying assets to ${DEST}/..."

# PyMuPDF WASM
echo "  PyMuPDF..."
mkdir -p "$DEST/wasm/pymupdf"
cp -r "$WORKDIR/node_modules/@bentopdf/pymupdf-wasm/." \
    "$DEST/wasm/pymupdf/"

# Ghostscript WASM
echo "  Ghostscript..."
mkdir -p "$DEST/wasm/ghostscript"
cp -r "$WORKDIR/node_modules/@bentopdf/gs-wasm/assets/." \
    "$DEST/wasm/ghostscript/"

# CoherentPDF WASM
echo "  CoherentPDF..."
mkdir -p "$DEST/wasm/cpdf"
cp -r "$WORKDIR/node_modules/coherentpdf/dist/." \
    "$DEST/wasm/cpdf/"

# LibreOffice WASM
echo "  LibreOffice WASM..."
mkdir -p "$DEST/libreoffice-wasm"

LO_WASM="$WORKDIR/node_modules/@matbee/libreoffice-converter"

cp "$LO_WASM/wasm/soffice.js" "$DEST/libreoffice-wasm/"
cp "$LO_WASM/wasm/soffice.worker.js" "$DEST/libreoffice-wasm/"
cp "$LO_WASM/dist/browser.worker.global.js" "$DEST/libreoffice-wasm/"

gzip -9c "$LO_WASM/wasm/soffice.wasm" \
    > "$DEST/libreoffice-wasm/soffice.wasm.gz"

gzip -9c "$LO_WASM/wasm/soffice.data" \
    > "$DEST/libreoffice-wasm/soffice.data.gz"

# Tesseract
echo "  Tesseract..."
mkdir -p "$DEST/wasm/tesseract/core"
mkdir -p "$DEST/wasm/tesseract/lang-data"

cp "$WORKDIR/node_modules/tesseract.js/dist/worker.min.js" \
    "$DEST/wasm/tesseract/"

cp -r "$WORKDIR/node_modules/tesseract.js-core/." \
    "$DEST/wasm/tesseract/core/"

# OCR language data
echo "  OCR data (${OCR_LANGS})..."

for lang in "${LANG_ARRAY[@]}"; do
    LANG_DIR="$WORKDIR/node_modules/@tesseract.js-data/${lang}"

    if [[ ! -d "$LANG_DIR" ]]; then
        echo "Missing OCR package: ${lang}" >&2
        exit 1
    fi

    LANG_FILE=$(find "$LANG_DIR" -type f -name "*.traineddata.gz" -print -quit)

    if [[ -z "$LANG_FILE" ]]; then
        echo "Missing traineddata for language: ${lang}" >&2
        exit 1
    fi

    cp "$LANG_FILE" "$DEST/wasm/tesseract/lang-data/"
    echo "    ${lang}.traineddata.gz OK"
done

# -----------------------------------------------------------------------------
# Complete
# -----------------------------------------------------------------------------

echo ""
echo "======================================================="
echo " WASM assets successfully prepared!"
echo " Destination: ${DEST}/"
echo "======================================================="
echo ""
echo "You can now run: docker compose build"


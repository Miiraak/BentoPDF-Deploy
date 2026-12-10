#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# show-licenses.sh
# Displays source links (AGPL-3.0 compliance) for BentoPDF and its WASM
# dependencies, as they would be installed by fetch-wasm.sh at execution time.
#
# Usage:
#   chmod +x ./scripts/show-licenses.sh
#   ./scripts/show-licenses.sh
#
# Requirements:
#   bash, grep, sed, git, python3
#   wget or curl
# -----------------------------------------------------------------------------

set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

# -----------------------------------------------------------------------------
# Dependencies
# -----------------------------------------------------------------------------

for cmd in grep sed git python3; do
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

# -----------------------------------------------------------------------------
# Helper functions
# -----------------------------------------------------------------------------

download() {
    local url="$1"

    if [[ "$DOWNLOAD_CMD" == "wget" ]]; then
        wget -qO- "$url"
    else
        curl -fsSL "$url"
    fi
}

read_json_version() {
    local json="$1"
    local package="$2"

    printf '%s' "$json" | python3 -c '
import json
import sys

package = sys.argv[1]
data = json.load(sys.stdin)

version = data.get("packages", {}).get(
    "node_modules/" + package, {}
).get("version")

if not version:
    sys.exit("Version absent du lockfile : " + package)

print(version)
' "$package"
}

resolve_npm_latest() {
    local package="$1"
    local encoded="${package//@/%40}"
    encoded="${encoded//\//%2F}"
    local url="https://registry.npmjs.org/${encoded}/latest"

    download "$url" | python3 -c '
import json
import sys

data = json.load(sys.stdin)
version = data.get("version")

if not version:
    sys.exit("Version npm absente")

print(version)
'
}

# -----------------------------------------------------------------------------
# BentoPDF version
# -----------------------------------------------------------------------------

BENTOPDF_VERSION=$(
    grep -m1 'BENTOPDF_VERSION' "$ROOT_DIR/docker-compose.yml" \
        | sed 's/.*"\(.*\)".*/\1/'
)

if [[ -z "$BENTOPDF_VERSION" ]]; then
    echo "Impossible de lire BENTOPDF_VERSION dans docker-compose.yml." >&2
    exit 1
fi

# -----------------------------------------------------------------------------
# Repository information
# -----------------------------------------------------------------------------

DEPLOY_COMMIT=$(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || echo "unknown")

DEPLOY_REMOTE=$(
    git -C "$ROOT_DIR" remote get-url origin 2>/dev/null \
        | sed 's/\.git$//' \
    || echo "https://github.com/Miiraak/BentoPDF-Deploy"
)

# -----------------------------------------------------------------------------
# BentoPDF package-lock.json
# -----------------------------------------------------------------------------

RAW_URL="https://raw.githubusercontent.com/alam00000/bentopdf/refs/tags/${BENTOPDF_VERSION}/package-lock.json"

if ! _PKGJSON=$(download "$RAW_URL"); then
    echo "Impossible de télécharger package-lock.json pour '${BENTOPDF_VERSION}'." >&2
    exit 1
fi

# -----------------------------------------------------------------------------
# WASM dependencies
# -----------------------------------------------------------------------------

LIBREOFFICE_VER=$(read_json_version "$_PKGJSON" "@matbee/libreoffice-converter")
TESSERACT_VER=$(read_json_version "$_PKGJSON" "tesseract.js")
TESSERACT_CORE_VER=$(read_json_version "$_PKGJSON" "tesseract.js-core")

PYMUPDF_VER=$(resolve_npm_latest "@bentopdf/pymupdf-wasm")
GS_VER=$(resolve_npm_latest "@bentopdf/gs-wasm")
CPDF_VER=$(resolve_npm_latest "coherentpdf")

# -----------------------------------------------------------------------------
# OCR languages
# -----------------------------------------------------------------------------

_COMPOSE_LANGS=$(
    grep -m1 'VITE_TESSERACT_AVAILABLE_LANGUAGES:' "$ROOT_DIR/docker-compose.yml" \
        | sed 's/.*"\([^"]*\)".*/\1/'
)

OCR_LANGS="${OCR_LANGS:-${_COMPOSE_LANGS}}"

if [[ -z "$OCR_LANGS" ]]; then
    echo "Impossible de déterminer les langues OCR." >&2
    exit 1
fi

IFS=',' read -ra LANG_ARRAY <<< "$OCR_LANGS"

# -----------------------------------------------------------------------------
# Output
# -----------------------------------------------------------------------------

echo ""
echo "======================================================================"
echo "        AGPL-3.0 Compliance — Sources & Dependencies"
echo "======================================================================"
echo ""

echo "BentoPDF (main source)"
echo "---------------------------------------------------------------------"
echo "  License  : AGPL-3.0-only"
echo "  Version  : ${BENTOPDF_VERSION}"
echo "  Source   : https://github.com/alam00000/bentopdf/releases/tag/${BENTOPDF_VERSION}"
echo "  Code     : https://github.com/alam00000/bentopdf/tree/${BENTOPDF_VERSION}"
echo ""

echo "BentoPDF-Deploy (deployment configuration)"
echo "---------------------------------------------------------------------"
echo "  Repository : ${DEPLOY_REMOTE}"
echo "  Commit     : ${DEPLOY_COMMIT}"
echo "  Source     : ${DEPLOY_REMOTE}/tree/${DEPLOY_COMMIT}"
echo ""

echo "WASM dependencies (npm)"
echo "---------------------------------------------------------------------"

print_package() {
    local package="$1"
    local version="$2"

    echo ""
    echo "  ${package}@${version}"
    echo "  https://www.npmjs.com/package/${package}/v/${version}"
}

print_package "@matbee/libreoffice-converter" "$LIBREOFFICE_VER"
print_package "tesseract.js" "$TESSERACT_VER"
print_package "tesseract.js-core" "$TESSERACT_CORE_VER (transitive dependency)"
print_package "@bentopdf/pymupdf-wasm" "$PYMUPDF_VER"
print_package "@bentopdf/gs-wasm" "$GS_VER"
print_package "coherentpdf" "$CPDF_VER"

echo ""
echo "Tesseract OCR data (languages: ${OCR_LANGS})"
echo "---------------------------------------------------------------------"

for lang in "${LANG_ARRAY[@]}"; do
    lang="${lang// /}"

    [[ -z "$lang" ]] && continue

    LANG_VER=$(resolve_npm_latest "@tesseract.js-data/${lang}")

    print_package "@tesseract.js-data/${lang}" "$LANG_VER"
done

echo ""
echo "======================================================================"
echo ""
echo " -> Copy these links to your AGPL compliance intranet page."
echo ""

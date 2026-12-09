#!/usr/bin/env bash
# Tests for the download and extract guards in INSTALL_SSF2.sh:
#   - a failed download prints the URL and what to do next
#   - a truncated or tiny download is rejected before extraction
#   - a reinstall moves the old native folder aside instead of extracting over it
# Usage: bash tests/test_download_guards.sh
# Run from any directory - wget is a bash function mock, archives are made locally.

PASS=0
FAIL=0
INSTALL_SCRIPT="$(cd "$(dirname "$0")" && pwd)/../scripts/INSTALL_SSF2.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# --- mock wget: every URL fails ---
wget() {
    echo "[MOCK] wget failed for: ${*: -1}"
    return 8
}
export -f wget

# --- source the functions under test ---
source <(awk '/^function urlReachable/,/^\}/' "$INSTALL_SCRIPT")
source <(awk '/^function downloadWithFallback/,/^\}/' "$INSTALL_SCRIPT")
source <(awk '/^function printDownloadError/,/^\}/' "$INSTALL_SCRIPT")
source <(awk '/^function verifyDownload/,/^\}/' "$INSTALL_SCRIPT")
source <(awk '/^function extractNativeArchive/,/^\}/' "$INSTALL_SCRIPT")
native_dir="SSF2BetaLinux"

# --- helpers ---
assert_true() {
    local label="$1"; shift
    if "$@"; then
        echo "  PASS: $label"
        ((PASS++))
    else
        echo "  FAIL: $label (command failed: $*)"
        ((FAIL++))
    fi
}

assert_contains() {
    local label="$1" needle="$2" haystack="$3"
    if [[ "$haystack" == *"$needle"* ]]; then
        echo "  PASS: $label"
        ((PASS++))
    else
        echo "  FAIL: $label (expected to contain: '$needle')"
        ((FAIL++))
    fi
}

assert_nonzero() {
    local label="$1" actual="$2"
    if [[ "$actual" != "0" ]]; then
        echo "  PASS: $label"
        ((PASS++))
    else
        echo "  FAIL: $label (expected non-zero exit, got 0)"
        ((FAIL++))
    fi
}

assert_zero() {
    local label="$1" actual="$2"
    if [[ "$actual" == "0" ]]; then
        echo "  PASS: $label"
        ((PASS++))
    else
        echo "  FAIL: $label (expected exit 0, got $actual)"
        ((FAIL++))
    fi
}

echo "=== download and extract guard tests ==="
echo ""

# --- T1: both URL forms fail - error names the URL and gives guidance ---
echo "T1: failed download (both URL forms) prints the URL and guidance"
url="https://cdn.supersmashflash.com/ssf2/downloads/fc7d249c/SSF2BetaLinux.v1.4.0.1.tar"
out=$(downloadWithFallback "$url" "$WORK/t1.tar" 2>&1); rc=$?
assert_nonzero "T1 non-zero exit" "$rc"
assert_contains "T1 says download failed" "ERROR: Download failed" "$out"
assert_contains "T1 names the URL" "$url" "$out"
assert_contains "T1 gives the issues link" "github.com/DavoDC/SSF2_Resources/issues" "$out"

# --- T2: URL with no version segment fails - same error, no silent return ---
echo ""
echo "T2: failed download with no version segment still prints the error"
url="https://cdn.supersmashflash.com/ssf2/downloads/fc7d249c/SSF2BetaLinux.tar"
out=$(downloadWithFallback "$url" "$WORK/t2.tar" 2>&1); rc=$?
assert_nonzero "T2 non-zero exit" "$rc"
assert_contains "T2 says download failed" "ERROR: Download failed" "$out"
assert_contains "T2 names the URL" "$url" "$out"

# --- archives for the size and integrity checks ---
mkdir -p "$WORK/src/SSF2BetaLinux"
head -c 3000000 /dev/urandom > "$WORK/src/SSF2BetaLinux/SSF2.bin"
echo "new" > "$WORK/src/SSF2BetaLinux/trust-ssf2.sh"
tar -cf "$WORK/good.tar" -C "$WORK/src" SSF2BetaLinux
head -c 1500000 "$WORK/good.tar" > "$WORK/truncated.tar"
head -c 100 /dev/urandom > "$WORK/tiny.exe"
head -c 2000000 /dev/urandom > "$WORK/big.exe"

# --- T3: tiny download rejected ---
echo ""
echo "T3: a tiny download is rejected with a clear message"
out=$(verifyDownload "$WORK/tiny.exe" 2>&1); rc=$?
assert_nonzero "T3 non-zero exit" "$rc"
assert_contains "T3 says it looks incomplete" "looks incomplete" "$out"
assert_contains "T3 names the file" "tiny.exe" "$out"

# --- T4: missing download rejected ---
echo ""
echo "T4: a missing download is rejected"
out=$(verifyDownload "$WORK/missing.tar" 2>&1); rc=$?
assert_nonzero "T4 non-zero exit" "$rc"
assert_contains "T4 says it looks incomplete" "looks incomplete" "$out"

# --- T5: truncated tar rejected ---
echo ""
echo "T5: a truncated tar archive is rejected with a clear message"
out=$(verifyDownload "$WORK/truncated.tar" 2>&1); rc=$?
assert_nonzero "T5 non-zero exit" "$rc"
assert_contains "T5 says it looks incomplete" "looks incomplete" "$out"

# --- T6: complete downloads accepted ---
echo ""
echo "T6: a complete tar and a large installer are accepted"
verifyDownload "$WORK/good.tar" > /dev/null 2>&1; rc=$?
assert_zero "T6 good tar accepted" "$rc"
verifyDownload "$WORK/big.exe" > /dev/null 2>&1; rc=$?
assert_zero "T6 large installer accepted" "$rc"

# --- T7: reinstall moves the old native folder aside ---
echo ""
echo "T7: extracting over an existing SSF2BetaLinux moves the old folder aside"
mkdir -p "$WORK/install/SSF2BetaLinux"
echo "stale" > "$WORK/install/SSF2BetaLinux/stale.txt"
cp "$WORK/good.tar" "$WORK/install/dl.tar"
out=$(cd "$WORK/install" && extractNativeArchive "dl.tar" 2>&1); rc=$?
assert_zero "T7 extract exit 0" "$rc"
assert_true "T7 stale file gone from the fresh folder" test ! -e "$WORK/install/SSF2BetaLinux/stale.txt"
assert_true "T7 new files extracted" test -e "$WORK/install/SSF2BetaLinux/trust-ssf2.sh"
moved=$(ls -d "$WORK"/install/SSF2BetaLinux.old-* 2>/dev/null | head -1)
assert_true "T7 old folder kept as SSF2BetaLinux.old-*" test -e "$moved/stale.txt"
assert_contains "T7 says where the old folder went" "SSF2BetaLinux.old-" "$out"

# --- T8: the script stops when the download or its check fails ---
echo ""
echo "T8: the main script exits on a failed download or a bad archive"
script_text="$(tr -d '\r' < "$INSTALL_SCRIPT")"
assert_contains "T8 download failure exits" 'downloadWithFallback "$dwlURL" "$dwlFile" || exit 1' "$script_text"
assert_contains "T8 bad archive exits" 'verifyDownload "$dwlFile" || exit 1' "$script_text"

echo ""
echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

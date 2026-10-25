#!/usr/bin/env bash
# Tests for the empty download URL guard in INSTALL_SSF2.sh
# Usage: bash tests/test_empty_url_guard.sh
# Run from any directory - stubs wget and tar, no network calls

PASS=0
FAIL=0
INSTALL_SCRIPT="$(cd "$(dirname "$0")" && pwd)/../scripts/INSTALL_SSF2.sh"
CALLS_FILE="$(mktemp)"

# --- stubs: record any call so the tests can prove none happened ---
wget() { echo "wget $*" >> "$CALLS_FILE"; return 0; }
tar()  { echo "tar $*" >> "$CALLS_FILE"; return 0; }
export -f wget tar

# --- functions under test ---
source <(awk '/^function extractDwlUrl/,/^\}/' "$INSTALL_SCRIPT")
source <(awk '/^function requireDwlUrl/,/^\}/' "$INSTALL_SCRIPT")

offURL="https://www.supersmashflash.com/play/ssf2/downloads/"
offURLfile="dwl.html"

assert() {
    local label="$1" expected="$2" actual="$3"
    if [[ "$actual" == "$expected" ]]; then
        echo "  PASS: $label"
        ((PASS++))
    else
        echo "  FAIL: $label (expected=$expected, got=$actual)"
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

# --- T1: a non-empty URL passes the guard silently ---
echo "T1: non-empty URL passes the guard"
out="$(requireDwlUrl "https://cdn.supersmashflash.com/ssf2/downloads/x.tar" "SSF2BetaLinux.*.tar" 2>&1)"
assert "T1 exit 0" "0" "$?"
assert "T1 no output" "" "$out"

# --- T2: an empty URL exits 1 with a clear message, and runs no wget or tar ---
echo ""
echo "T2: empty URL exits 1 with a message and runs no wget or tar"
: > "$CALLS_FILE"
out="$( (requireDwlUrl "" "SSF2BetaWindows.32bit.*.portable.zip") 2>&1 )"
result=$?
assert "T2 exit 1" "1" "$result"
assert_contains "T2 message names the page" "$offURL" "$out"
assert_contains "T2 message names the pattern" "SSF2BetaWindows.32bit.*.portable.zip" "$out"
assert "T2 no wget or tar calls" "" "$(cat "$CALLS_FILE")"

# --- T3: a page without the CDN link gives an empty URL, which the guard stops ---
echo ""
echo "T3: page with no matching link -> extractDwlUrl is empty -> guard stops the run"
WORK_DIR="$(mktemp -d)"
echo '<html><a href="https://example.com/other.zip">x</a></html>' > "$WORK_DIR/$offURLfile"
: > "$CALLS_FILE"
(
    cd "$WORK_DIR"
    dwlURL="$(extractDwlUrl "SSF2BetaLinux.*.tar")"
    requireDwlUrl "$dwlURL" "SSF2BetaLinux.*.tar"
)
result=$?
rm -rf "$WORK_DIR"
assert "T3 exit 1" "1" "$result"
assert "T3 no wget or tar calls" "" "$(cat "$CALLS_FILE")"

# --- T4: the guard is wired before the real download call ---
echo ""
echo "T4: guard call sits before the real download call in the script"
guard_line=$(grep -n 'requireDwlUrl "\$dwlURL"' "$INSTALL_SCRIPT" | head -1 | cut -d: -f1)
dl_line=$(grep -n 'downloadWithFallback "\$dwlURL"' "$INSTALL_SCRIPT" | head -1 | cut -d: -f1)
if [[ -n "$guard_line" && -n "$dl_line" ]] && (( guard_line < dl_line )); then
    assert "T4 guard before download" "ok" "ok"
else
    assert "T4 guard before download" "ok" "guard=$guard_line download=$dl_line"
fi

rm -f "$CALLS_FILE"

echo ""
echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

#!/usr/bin/env bash
# Tests for TRUST_SSF2_HERE.sh: it only writes the Flash trust config when run
# from a native SSF2 folder (one with a data/ folder next to it).
# Usage: bash tests/test_trust_location.sh
# Run from any directory - HOME is a sandbox, the real Flash config is never touched.

PASS=0
FAIL=0
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TRUST_SCRIPT="$REPO_DIR/scripts/TRUST_SSF2_HERE.sh"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT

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

# Run a copy of the script inside folder $1 with HOME=$2. OSTYPE is forced to
# linux so the Windows guard does not stop it under Git Bash.
run_trust() {
    local dir="$1" home="$2"
    tr -d '\r' < "$TRUST_SCRIPT" > "$dir/TRUST_SSF2_HERE.sh"
    (cd "$dir" && HOME="$home" bash -c 'OSTYPE=linux-gnu; source "$1"' _ "$dir/TRUST_SSF2_HERE.sh" 2>&1)
}

echo "=== TRUST_SSF2_HERE.sh location tests ==="
echo ""

echo "T1: run from a folder with no data/ folder - error, exit 1, nothing written"
wrong="$SANDBOX/Downloads"; home1="$SANDBOX/home1"
mkdir -p "$wrong" "$home1"
out=$(run_trust "$wrong" "$home1"); rc=$?
assert_true "T1 exit status is 1 (got $rc)" test "$rc" -eq 1
assert_contains "T1 error is labelled" "ERROR" "$out"
assert_contains "T1 error names the missing data folder" "data" "$out"
assert_true "T1 no Flash settings folder created" test ! -e "$home1/.macromedia"
[[ "$out" == *"fixed successfully"* ]] && { echo "  FAIL: T1 claims success"; ((FAIL++)); } || { echo "  PASS: T1 does not claim success"; ((PASS++)); }

echo ""
echo "T2: run from a native SSF2 folder - trust config written with its data path"
right="$SANDBOX/SSF2BetaLinux"; home2="$SANDBOX/home2"
mkdir -p "$right/data" "$home2"
touch "$right/SSF2" "$right/data/DAT0.ssf"
out=$(run_trust "$right" "$home2"); rc=$?
cfg="$home2/.macromedia/Flash_Player/#Security/FlashPlayerTrust/SSF2.cfg"
assert_true "T2 exit status is 0 (got $rc)" test "$rc" -eq 0
assert_true "T2 SSF2.cfg written" test -f "$cfg"
assert_contains "T2 SSF2.cfg trusts the data folder" "$(cd "$right" && pwd)/data" "$(cat "$cfg" 2>/dev/null)"
assert_contains "T2 success message" "fixed successfully" "$out"

echo ""
echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

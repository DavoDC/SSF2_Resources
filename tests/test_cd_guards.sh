#!/usr/bin/env bash
# Tests for the cd guards in INSTALL_SSF2.sh
# Usage: bash tests/test_cd_guards.sh
# Run from any directory - no network calls and no real install: the script is
# copied into a sandbox and run with DRY_RUN=true, with curl and wget as PATH
# shims that record every call. The shim log must stay empty.

PASS=0
FAIL=0
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL_SCRIPT="$REPO_DIR/scripts/INSTALL_SSF2.sh"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT

# --- PATH shims for network tools: each call is recorded, nothing is fetched ---
SHIM_DIR="$SANDBOX/shims"
SHIM_CALL_LOG="$SANDBOX/shim-calls.log"
mkdir -p "$SHIM_DIR"
: > "$SHIM_CALL_LOG"
cat > "$SHIM_DIR/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl $*" >> "$SHIM_CALL_LOG"
exit 0
EOF
cat > "$SHIM_DIR/wget" <<'EOF'
#!/usr/bin/env bash
echo "wget $*" >> "$SHIM_CALL_LOG"
exit 0
EOF
chmod +x "$SHIM_DIR/curl" "$SHIM_DIR/wget"
export SHIM_CALL_LOG
export PATH="$SHIM_DIR:$PATH"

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

assert_not_contains() {
    local label="$1" needle="$2" haystack="$3"
    if [[ "$haystack" != *"$needle"* ]]; then
        echo "  PASS: $label"
        ((PASS++))
    else
        echo "  FAIL: $label (expected NOT to contain: '$needle')"
        ((FAIL++))
    fi
}

echo "=== cd guard tests ==="
echo ""

# --- T1: every bare cd command in the script stops the run when it fails ---
echo "T1: every bare cd line has an inline guard that exits"
bare_cds=$(grep -nE '^[[:space:]]*cd ' "$INSTALL_SCRIPT")
cd_count=$(grep -cE '^[[:space:]]*cd ' "$INSTALL_SCRIPT")
assert_true "T1 scope: script has bare cd lines to check ($cd_count found)" test "$cd_count" -gt 0
unguarded=$(grep -vE '\|\|[[:space:]]*\{.*exit' <<< "$bare_cds")
assert_true "T1 no bare cd without '|| { ...; exit ...; }'" test -z "$unguarded"
if [[ -n "$unguarded" ]]; then
    echo "$unguarded" | sed 's/^/    unguarded: /'
fi

# --- T2: cd into a folder that does not exist stops the run with a message ---
echo ""
echo "T2: cd into a missing folder exits non-zero with a message (dry-run copy)"
RUN_DIR="$SANDBOX/run"
mkdir -p "$RUN_DIR/copy" "$RUN_DIR/work"
cp "$INSTALL_SCRIPT" "$RUN_DIR/copy/INSTALL_SSF2.sh"
# A plain file named SSF2 makes mkdir -p fail, so the install folder does not exist
: > "$RUN_DIR/copy/SSF2"
: > "$SHIM_CALL_LOG"
(
    cd "$RUN_DIR/work" && DRY_RUN=true bash "$RUN_DIR/copy/INSTALL_SSF2.sh" <<< "C" > "$RUN_DIR/stdout.txt" 2>&1
)
rc=$?

# The script writes its log through tee, so wait for the error line to land (max 10s)
tries=50
while (( tries-- > 0 )); do
    grep -q "Could not enter" "$RUN_DIR"/work/ssf2-install-*.log 2>/dev/null && break
    sleep 0.2
done
out=$(cat "$RUN_DIR"/work/ssf2-install-*.log 2>/dev/null)

assert_true "T2 exit is non-zero (rc=$rc)" test "$rc" -ne 0
assert_contains "T2 message names the failed cd" "Could not enter" "$out"
assert_not_contains "T2 run stopped before the next step" "Extracting download URLs" "$out"
assert_true "T2 no curl or wget calls reached the network" test ! -s "$SHIM_CALL_LOG"

echo ""
echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

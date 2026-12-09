#!/usr/bin/env bash
# Tests for error paths in INSTALL_SSF2.sh: apt update failures are reported,
# an invalid menu choice exits 1, and an unknown package manager is an error.
# Usage: bash tests/test_error_paths.sh
# Run from any directory - no network calls: curl, wget and sudo are PATH shims.

PASS=0
FAIL=0
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL_SCRIPT="$REPO_DIR/scripts/INSTALL_SSF2.sh"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT

# --- PATH shims: never touch the network or the real system ---
SHIM_DIR="$SANDBOX/shims"
mkdir -p "$SHIM_DIR"
printf '#!/usr/bin/env bash\nexit 0\n' > "$SHIM_DIR/curl"
printf '#!/usr/bin/env bash\nexit 0\n' > "$SHIM_DIR/wget"
# sudo shim: "apt update" fails like a broken mirror, anything else succeeds
cat > "$SHIM_DIR/sudo" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "apt" && "$2" == "update" ]]; then
    echo "Hit:1 http://archive.example.org stable InRelease"
    echo "E: Failed to fetch http://mirror.example.org/dists/stable/InRelease  Could not resolve 'mirror.example.org'" >&2
    exit 100
fi
exit 0
EOF
chmod +x "$SHIM_DIR/curl" "$SHIM_DIR/wget" "$SHIM_DIR/sudo"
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

script_text="$(tr -d '\r' < "$INSTALL_SCRIPT")"

echo "=== error path tests ==="
echo ""

echo "T1: a failed apt update prints a status line and the error, not silence"
fn_src=$(awk '/^function aptUpdate\(\)/,/^\}/' <<< "$script_text")
assert_true "T1 aptUpdate() function exists" test -n "$fn_src"
out=$( (source <(echo "$fn_src"); aptUpdate) 2>&1 ); rc=$?
assert_contains "T1 warning status line" "WARNING" "$out"
assert_contains "T1 apt error text kept" "Could not resolve" "$out"
assert_true "T1 failure is a warning, not fatal (rc=$rc)" test "$rc" -eq 0

echo ""
echo "T2: the wine block calls aptUpdate, and no apt update output goes to /dev/null"
assert_not_contains "T2 no silenced apt update" "apt update > /dev/null" "$script_text"
assert_true "T2 aptUpdate is called" grep -qE '^[[:space:]]+aptUpdate[[:space:]]*$' <<< "$script_text"

echo ""
echo "T3: an invalid menu choice exits with status 1"
dir="$(mktemp -d "$SANDBOX/run.XXXX")"
(cd "$dir" && printf 'Z\n' | DRY_RUN=true bash "$INSTALL_SCRIPT" > "$SANDBOX/t3.out" 2>&1); rc=$?
assert_contains "T3 invalid choice message" "Invalid choice!" "$(tr -d '\r' < "$SANDBOX/t3.out")"
assert_true "T3 exit status is 1 (got $rc)" test "$rc" -eq 1

echo ""
echo "T4: isNotInstalled with an unknown package manager is an error that stops"
fn_src=$(awk '/^function isNotInstalled\(\)/,/^\}/' <<< "$script_text")
out=$( (source <(echo "$fn_src"); PKG_MANAGER=zypper; isNotInstalled wine; echo "AFTER rc=$?") 2>&1 ); rc=$?
assert_contains "T4 error names the manager" "zypper" "$out"
assert_contains "T4 error is labelled" "ERROR" "$out"
assert_not_contains "T4 does not carry on as 'not installed'" "AFTER" "$out"
assert_true "T4 exit status is 1 (got $rc)" test "$rc" -eq 1

echo ""
echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

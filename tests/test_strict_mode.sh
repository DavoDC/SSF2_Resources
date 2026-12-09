#!/usr/bin/env bash
# Tests for strict mode (set -euo pipefail) in INSTALL_SSF2.sh, and that the
# script is shellcheck-clean (checked in CI, skipped locally if shellcheck is absent).
# Usage: bash tests/test_strict_mode.sh
# Run from any directory - no network calls: curl and wget are PATH shims.

PASS=0
FAIL=0
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL_SCRIPT="$REPO_DIR/scripts/INSTALL_SSF2.sh"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT

# --- PATH shims: never touch the network ---
SHIM_DIR="$SANDBOX/shims"
mkdir -p "$SHIM_DIR"
cat > "$SHIM_DIR/curl" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == *"%{http_code}"* ]] && { echo "200"; exit 0; }
prev=""
for arg in "$@"; do
    [[ "$prev" == "-o" ]] && echo "" > "$arg"
    prev="$arg"
done
exit 0
EOF
cat > "$SHIM_DIR/wget" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$SHIM_DIR/curl" "$SHIM_DIR/wget"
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

# Run the whole script in dry-run with the given stdin, print its log
dry_run_log() {
    local input="$1" dir
    dir="$(mktemp -d "$SANDBOX/run.XXXX")"
    (cd "$dir" && printf '%b' "$input" | DRY_RUN=true bash "$INSTALL_SCRIPT" > /dev/null 2>&1)
    local tries=50 log_file
    while (( tries-- > 0 )); do
        log_file=$(ls "$dir"/ssf2-install-*.log 2>/dev/null | head -1)
        grep -q "Enjoy playing SSF2 on Linux" "$log_file" 2>/dev/null && break
        sleep 0.2
    done
    tr -d '\r' < "$log_file" 2>/dev/null
}

script_text="$(tr -d '\r' < "$INSTALL_SCRIPT")"

echo "=== strict mode and shellcheck tests ==="
echo ""

echo "T1: set -euo pipefail is on before the first function"
first_fn=$(grep -n '^function ' <<< "$script_text" | head -1 | cut -d: -f1)
strict=$(grep -n '^set -euo pipefail$' <<< "$script_text" | head -1 | cut -d: -f1)
assert_true "T1 strict line present (line ${strict:-none})" test -n "$strict"
assert_true "T1 strict line before first function (line ${first_fn:-none})" test "${strict:-99999}" -lt "${first_fn:-0}"

echo ""
echo "T2: strict mode does not break a full dry run of each version"
for choice in A B C; do
    out=$(dry_run_log "$choice\n\n\n")
    assert_contains "T2 choice $choice reaches the end" "Enjoy playing SSF2 on Linux" "$out"
done

echo ""
echo "T3: input that ends early (no keypress lines) still reaches the end"
out=$(dry_run_log "C")
assert_contains "T3 EOF at a keypress prompt is not fatal" "Enjoy playing SSF2 on Linux" "$out"

echo ""
echo "T4: an invalid choice exits with a message, not a strict-mode crash"
out=$(dry_run_log "Z\n")
assert_contains "T4 invalid choice message" "Invalid choice!" "$out"

echo ""
echo "T5: shellcheck passes on scripts/*.sh"
SC="${SHELLCHECK:-$(command -v shellcheck)}"
if [[ -z "$SC" ]]; then
    if [[ "${CI:-}" == "true" ]]; then
        echo "  FAIL: T5 shellcheck not installed in CI"
        ((FAIL++))
    else
        echo "  SKIP: T5 shellcheck not installed (set SHELLCHECK=/path/to/shellcheck to run it)"
    fi
else
    mkdir -p "$SANDBOX/lf"
    for f in "$REPO_DIR"/scripts/*.sh; do
        tr -d '\r' < "$f" > "$SANDBOX/lf/$(basename "$f")"
    done
    sc_out=$(cd "$SANDBOX/lf" && "$SC" -f gcc ./*.sh 2>&1); sc_rc=$?
    [[ $sc_rc -ne 0 ]] && echo "$sc_out"
    assert_true "T5 shellcheck exit 0" test "$sc_rc" -eq 0
fi

echo ""
echo "T6: CI runs the tests and shellcheck"
wf=$(cat "$REPO_DIR"/.github/workflows/*.yml 2>/dev/null | tr -d '\r')
assert_contains "T6 workflow installs or runs shellcheck" "shellcheck" "$wf"
assert_contains "T6 workflow runs the test scripts" "tests/test_" "$wf"

echo ""
echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

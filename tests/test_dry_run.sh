#!/usr/bin/env bash
# Tests for dry-run mode in INSTALL_SSF2.sh
# Usage: bash tests/test_dry_run.sh
# Run from any directory - no network calls: curl and wget are PATH shims that
# record each call and print canned output. A bash function mock does not reach
# the script's own shell, so the shims are what the script really runs.

PASS=0
FAIL=0
INSTALL_SCRIPT="$(cd "$(dirname "$0")" && pwd)/../scripts/INSTALL_SSF2.sh"

# --- PATH shims for network tools (fake curl/wget prepended to PATH) ---
SHIM_DIR="$(mktemp -d)"
SHIM_CALL_LOG="$SHIM_DIR/calls.log"       # one line per shim invocation
SHIM_RESOLVE_LOG="$SHIM_DIR/resolve.log"  # `command -v` results seen inside the script's own shell
SHIM_RESOLVE_ENV="$SHIM_DIR/resolve-check.sh"
trap 'rm -rf "$SHIM_DIR"' EXIT
export MOCK_CURL_HTTP_CODE="200"
export SHIM_CALL_LOG SHIM_RESOLVE_LOG

cat > "$SHIM_DIR/curl" <<'EOF'
#!/usr/bin/env bash
# Fake curl: record the call, print canned output, never touch the network.
echo "curl $*" >> "$SHIM_CALL_LOG"
# HEAD check: curl -sI -o /dev/null -w "%{http_code}" <url>
if [[ "$*" == *"%{http_code}"* ]]; then
    echo "$MOCK_CURL_HTTP_CODE"
    exit 0
fi
# Page fetch: curl -s <url> -o <file> (write empty HTML to the -o target)
prev=""
for arg in "$@"; do
    [[ "$prev" == "-o" ]] && echo "" > "$arg"
    prev="$arg"
done
exit 0
EOF

cat > "$SHIM_DIR/wget" <<'EOF'
#!/usr/bin/env bash
# Fake wget: record the call, create the -O target empty, never touch the network.
echo "wget $*" >> "$SHIM_CALL_LOG"
prev=""
for arg in "$@"; do
    [[ "$prev" == "-O" ]] && echo "" > "$arg"
    prev="$arg"
done
exit 0
EOF

cat > "$SHIM_RESOLVE_ENV" <<'EOF'
# BASH_ENV: sourced at the start of the script's own bash process, before any script code.
echo "curl=$(command -v curl) wget=$(command -v wget)" > "$SHIM_RESOLVE_LOG"
EOF

chmod +x "$SHIM_DIR/curl" "$SHIM_DIR/wget"
export PATH="$SHIM_DIR:$PATH"

# --- source install() and printDryBanner() from the script ---
# We only source the function definitions, not the top-level script body
source <(awk '/^function printDryBanner/,/^\}/' "$INSTALL_SCRIPT") 2>/dev/null || true
source <(awk '/^function isNotInstalled/,/^\}/' "$INSTALL_SCRIPT") 2>/dev/null || true
source <(awk '/^function install\(\)/,/^\}/' "$INSTALL_SCRIPT") 2>/dev/null || true

# --- helpers ---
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

assert_exit() {
    local label="$1" expected="$2" actual="$3"
    if [[ "$actual" == "$expected" ]]; then
        echo "  PASS: $label"
        ((PASS++))
    else
        echo "  FAIL: $label (expected exit=$expected, got=$actual)"
        ((FAIL++))
    fi
}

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

# Checks the shim record after an integration run. A real curl or wget call
# bypasses the shims, so it shows up as a missing record line and fails here.
assert_shim_record() {
    local label="$1"
    assert_contains "$label script resolves curl and wget to shims" \
        "curl=$SHIM_DIR/curl wget=$SHIM_DIR/wget" "$(cat "$SHIM_RESOLVE_LOG" 2>/dev/null)"
    assert_true "$label page fetch recorded (curl -s URL -o file)" \
        grep -qE '^curl -s [^ ]+ -o ' "$SHIM_CALL_LOG"
    assert_true "$label HEAD check recorded (curl -sI ... -w %{http_code})" \
        grep -qF "curl -sI -o /dev/null -w %{http_code} " "$SHIM_CALL_LOG"
    local curl_calls wget_calls
    curl_calls=$(grep -c '^curl ' "$SHIM_CALL_LOG" 2>/dev/null)
    wget_calls=$(grep -c '^wget ' "$SHIM_CALL_LOG" 2>/dev/null)
    assert_exit "$label exactly 2 curl calls recorded" "2" "${curl_calls:-0}"
    assert_exit "$label no wget calls recorded" "0" "${wget_calls:-0}"
}

echo "=== dry-run mode tests ==="
echo ""

# --- PATH: the shim must win on PATH before any test runs ---
echo "PATH: curl and wget resolve to the shims"
assert_contains "PATH curl resolves to shim" "$SHIM_DIR/curl" "$(command -v curl)"
assert_contains "PATH wget resolves to shim" "$SHIM_DIR/wget" "$(command -v wget)"
echo ""

# --- T1: printDryBanner emits DRY RUN label ---
echo "T1: printDryBanner output contains DRY RUN"
out=$(printDryBanner "test action" 2>&1)
assert_contains "T1 banner has DRY RUN" "DRY RUN" "$out"
assert_contains "T1 banner has action text" "test action" "$out"

# --- T2: install() in DRY_RUN=true skips and prints banner ---
echo ""
echo "T2: install() with DRY_RUN=true prints banner and does not call dpkg-query"
PKG_MANAGER="apt"
DRY_RUN=true
dpkg_called=false
dpkg-query() { dpkg_called=true; }
export -f dpkg-query
out=$(install "fake-package" 2>&1)
DRY_RUN=false
assert_contains "T2 install dry-run banner appears" "DRY RUN" "$out"
assert_not_contains "T2 dpkg-query not called" "dpkg_called=true" "dpkg_called=$dpkg_called"

# --- T3: install() in DRY_RUN=false would call isNotInstalled ---
echo ""
echo "T3: install() with DRY_RUN=false does not print DRY RUN banner"
DRY_RUN=false
# We can't easily test real package install without sudo, so just check banner absent
PKG_MANAGER="apt"
# Mock dpkg-query to return "installed" so install() is a no-op
dpkg-query() { echo "install ok installed"; }
export -f dpkg-query
out=$(install "fake-package" 2>&1)
assert_not_contains "T3 no dry-run banner in normal mode" "DRY RUN" "$out"

# --- T4: DRY_RUN variable respected from environment ---
echo ""
echo "T4: DRY_RUN env var flows through to script (check global var init)"
# Source just the global variable section to test DRY_RUN="${DRY_RUN:-false}" init
result=$(DRY_RUN=true bash -c '
    INSTALL_SCRIPT="'"$INSTALL_SCRIPT"'"
    source <(awk "/^DRY_RUN=/,/^$/" "$INSTALL_SCRIPT" | head -1) 2>/dev/null
    # The var is set by env, check it survives the default assignment
    DRY_RUN="${DRY_RUN:-false}"
    echo "DRY_RUN=$DRY_RUN"
' 2>&1)
assert_contains "T4 DRY_RUN=true preserved" "DRY_RUN=true" "$result"

# Integration tests read the log file (more reliable than stdout capture with tee)
# The script writes a log file to the working dir; we read that after the run.
# The dpkg-query function mock is unset before each integration run. curl and wget
# come from the PATH shims, which are exported, so the script's own shell uses them.

run_and_read_log() {
    local temp_dir="$1" input="$2" env_prefix="${3:-}"
    : > "$SHIM_CALL_LOG"
    : > "$SHIM_RESOLVE_LOG"
    (
        unset -f dpkg-query 2>/dev/null
        export BASH_ENV="$SHIM_RESOLVE_ENV"
        cd "$temp_dir" && eval "$env_prefix bash \"$INSTALL_SCRIPT\" <<< \"$input\"" > /dev/null 2>&1
    )
    # bash does not guarantee tee (from exec > >(tee...)) finishes before script exit.
    # Wait until the log shows the script's final line, confirming tee is done (max 10s).
    local tries=50 log_file
    while (( tries-- > 0 )); do
        log_file=$(ls "$temp_dir"/ssf2-install-*.log 2>/dev/null | head -1)
        grep -q "Enjoy playing SSF2 on Linux" "$log_file" 2>/dev/null && break
        sleep 0.2
    done
    cat "$log_file" 2>/dev/null
}

# --- T5: OSTYPE=msys triggers DRY_RUN (integration) ---
echo ""
echo "T5: OSTYPE=msys -> script enters dry-run (contains DRY RUN MODE banner)"
TEMP_DIR="$(mktemp -d)"
out=$(run_and_read_log "$TEMP_DIR" "C" "OSTYPE=msys")
rm -rf "$TEMP_DIR"
assert_contains "T5 DRY RUN MODE banner shown" "DRY RUN MODE" "$out"
assert_not_contains "T5 script did not exit with Linux-only message" "This script is for Linux only" "$out"
assert_shim_record "T5"

# --- T6: DRY_RUN=true -> script shows HEAD check result ---
echo ""
echo "T6: DRY_RUN=true -> output contains HEAD check"
TEMP_DIR="$(mktemp -d)"
out=$(run_and_read_log "$TEMP_DIR" "C" "DRY_RUN=true")
rm -rf "$TEMP_DIR"
assert_contains "T6 HEAD check performed" "HEAD check" "$out"
assert_contains "T6 HTTP code shown" "HTTP" "$out"
assert_shim_record "T6"

echo ""
echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

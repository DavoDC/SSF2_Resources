#!/usr/bin/env bash
# Tests that downloadWithFallback() in INSTALL_SSF2.sh checks a URL is reachable
# (a quick wget --spider) before starting the big download, so a bad URL fails fast.
# Usage: bash tests/test_url_precheck.sh
# Run from any directory - tests use a mocked wget that logs every call.

PASS=0
FAIL=0
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT
CALLS="$SANDBOX/wget-calls.txt"

# --- mock wget: URL is the last argument; URLs in DEAD_URLS fail ---
DEAD_URLS=()
wget() {
    local url="${*: -1}" dead
    echo "$*" >> "$CALLS"
    for dead in "${DEAD_URLS[@]}"; do
        [[ "$url" == "$dead" ]] && return 8
    done
    return 0
}

INSTALL_SCRIPT="$(dirname "$0")/../scripts/INSTALL_SSF2.sh"
script_text="$(tr -d '\r' < "$INSTALL_SCRIPT")"
source <(awk '/^function urlReachable\(\)/,/^\}/' <<< "$script_text")
source <(awk '/^function downloadWithFallback\(\)/,/^\}/' <<< "$script_text")
source <(awk '/^function printDownloadError\(\)/,/^\}/' <<< "$script_text")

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

# count_calls <grep -E pattern>: number of logged wget calls matching it
count_calls() { grep -cE -- "$1" "$CALLS" 2>/dev/null || true; }

url_dot="https://cdn.example.org/ssf2/downloads/abc/SSF2BetaLinux.v.1.4.0.1.tar"
url_nodot="https://cdn.example.org/ssf2/downloads/abc/SSF2BetaLinux.v1.4.0.1.tar"

echo "=== URL pre-check tests ==="
echo ""

echo "T1: urlReachable() exists and uses a short, single-try spider check"
fn=$(declare -f urlReachable 2>/dev/null)
assert_true "T1 urlReachable defined" test -n "$fn"
assert_true "T1 uses --spider" grep -q -- "--spider" <<< "$fn"
assert_true "T1 sets a timeout" grep -qE -- "--timeout=[0-9]+" <<< "$fn"
assert_true "T1 tries once" grep -q -- "--tries=1" <<< "$fn"

echo ""
echo "T2: both URLs dead - fails, and no full download is ever started"
: > "$CALLS"; DEAD_URLS=("$url_dot" "$url_nodot")
downloadWithFallback "$url_dot" "$SANDBOX/out.tar" > "$SANDBOX/t2.out" 2>&1; rc=$?
assert_true "T2 exit 1 (got $rc)" test "$rc" -eq 1
assert_true "T2 zero full downloads (got $(count_calls '(^| )-O '))" test "$(count_calls '(^| )-O ')" -eq 0
assert_true "T2 both URLs spider-checked (got $(count_calls '--spider'))" test "$(count_calls '--spider')" -eq 2
assert_true "T2 error still printed" grep -q "ERROR" "$SANDBOX/t2.out"

echo ""
echo "T3: first URL dead, alternate alive - only the alternate is downloaded"
: > "$CALLS"; DEAD_URLS=("$url_dot")
downloadWithFallback "$url_dot" "$SANDBOX/out.tar" > /dev/null 2>&1; rc=$?
assert_true "T3 exit 0 (got $rc)" test "$rc" -eq 0
assert_true "T3 one full download" test "$(count_calls '(^| )-O ')" -eq 1
assert_true "T3 full download is the alternate URL" grep -qF -- "-O $SANDBOX/out.tar $url_nodot" "$CALLS"

echo ""
echo "T4: first URL alive - checked, then downloaded once, no fallback"
: > "$CALLS"; DEAD_URLS=()
downloadWithFallback "$url_nodot" "$SANDBOX/out.tar" > /dev/null 2>&1; rc=$?
assert_true "T4 exit 0 (got $rc)" test "$rc" -eq 0
assert_true "T4 one spider check" test "$(count_calls '--spider')" -eq 1
assert_true "T4 one full download" test "$(count_calls '(^| )-O ')" -eq 1

echo ""
echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

#!/usr/bin/env bash
# Tests that INSTALL_SSF2.sh points at this repo (DavoDC/SSF2_Resources), not the old LinuxFiles repo
# Usage: bash tests/test_repo_refs.sh
# Run from any directory - reads files and git config only, no network calls

PASS=0
FAIL=0
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL_SCRIPT="$REPO_DIR/scripts/INSTALL_SSF2.sh"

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

echo "=== repo reference tests ==="
echo ""

# --- T1: the origin remote is this repo, the name the script must use ---
echo "T1: origin remote is DavoDC/SSF2_Resources"
origin_url=$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null)
assert_true "T1 origin is DavoDC/SSF2_Resources ($origin_url)" \
    bash -c '[[ "$1" == *"DavoDC/SSF2_Resources"* ]]' _ "$origin_url"
echo ""

# --- T2: no reference to the old LinuxFiles repo ---
echo "T2: script has no LinuxFiles reference"
stale=$(grep -n "LinuxFiles" "$INSTALL_SCRIPT")
assert_true "T2 no LinuxFiles in script" test -z "$stale"
echo ""

# --- T3: every GitHub link in the script names SSF2_Resources ---
echo "T3: every github.com/DavoDC link in the script names SSF2_Resources"
repos=$(grep -oE 'github\.com/DavoDC/[A-Za-z0-9_.-]+' "$INSTALL_SCRIPT" | sort -u)
echo "  links found: $(wc -l <<< "$repos" | tr -d ' ') distinct repo name(s)"
assert_true "T3 scope: script has at least one DavoDC link" test -n "$repos"
assert_true "T3 only SSF2_Resources is linked" test "$repos" = "github.com/DavoDC/SSF2_Resources"
echo ""

# --- T4: the usage download path is a real file in this repo ---
echo "T4: usage wget URL points at a file that exists in the repo"
usage_path=$(grep -oE 'github\.com/DavoDC/SSF2_Resources/raw/main/[^" ]+' "$INSTALL_SCRIPT" | head -1 | sed 's#.*/raw/main/##')
assert_true "T4 usage URL names a path ($usage_path)" test -n "$usage_path"
assert_true "T4 usage path exists: $usage_path" test -f "$REPO_DIR/$usage_path"
echo ""

echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

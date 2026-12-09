#!/usr/bin/env bash
# Tests that the download is saved under a fixed local name and extracted by that name
# Usage: bash tests/test_download_name.sh
# Run from any directory - no network calls: wget is a PATH shim that records each
# call and copies a prebuilt archive to the -O name the script passes. The server-side
# name of that archive matches neither old extract glob, so the test fails if the
# script extracts by pattern instead of by the name it downloaded to.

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
export SHIM_CALL_LOG
cat > "$SHIM_DIR/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl $*" >> "$SHIM_CALL_LOG"
exit 0
EOF
cat > "$SHIM_DIR/wget" <<'EOF'
#!/usr/bin/env bash
# Fake wget: record the call, then write the prebuilt archive to the -O target
echo "wget $*" >> "$SHIM_CALL_LOG"
# A --spider reachability check fetches nothing: report the URL as reachable
[[ " $* " == *" --spider "* ]] && exit 0
out=""
prev=""
for arg in "$@"; do
    [[ "$prev" == "-O" ]] && out="$arg"
    prev="$arg"
done
[[ -n "$out" ]] || exit 2
cp "$MOCK_WGET_SRC" "$out"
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

# --- build the prebuilt archives (tar and zip) in the sandbox ---
# Archive contents match the real layout: native files sit at the top level
# (tar --one-top-level wraps them), the portable zip holds one folder.
SRC="$SANDBOX/src"
FIX="$SANDBOX/fixtures"
mkdir -p "$SRC/native" "$SRC/portable/SSF2BetaWindows.32bit.v.1.4.0.1.portable" "$FIX"
printf '#!/usr/bin/env bash\necho fixed\n' > "$SRC/native/trust-ssf2.sh"
echo "placeholder" > "$SRC/portable/SSF2BetaWindows.32bit.v.1.4.0.1.portable/SSF2.exe"
tar -cf "$FIX/build-7f3a.tar" -C "$SRC/native" .

# zip is not installed everywhere; fall back to PowerShell's Compress-Archive
if command -v zip >/dev/null 2>&1; then
    (cd "$SRC/portable" && zip -qr "$FIX/build-7f3a.zip" .)
else
    powershell.exe -NoProfile -Command "Compress-Archive -Path '$(cygpath -w "$SRC/portable")\\*' -DestinationPath '$(cygpath -w "$FIX")\\build-7f3a.zip' -Force"
fi

# --- load the names and functions under test from the script ---
eval "$(grep -E '^(native_dir|dwl_native_file|dwl_wine_port_file|patt_native)=' "$INSTALL_SCRIPT")"
source <(awk '/^function urlReachable/,/^\}/' "$INSTALL_SCRIPT")
source <(awk '/^function downloadWithFallback/,/^\}/' "$INSTALL_SCRIPT")
source <(awk '/^function extractNativeArchive/,/^\}/' "$INSTALL_SCRIPT")
source <(awk '/^function extractWinPortableArchive/,/^\}/' "$INSTALL_SCRIPT")

echo "=== download name tests ==="
echo ""

# --- T1: the server-side name is outside the old native glob ---
echo "T1: the test archive name does not match the old native extract glob"
assert_true "T1 server name is not matched by SSF2BetaLinux.*.tar" \
    bash -c '! [[ "$1" == $2 ]]' _ "build-7f3a.tar" "$patt_native"
echo ""

# --- T2: native download saved as the fixed name extracts through that name ---
echo "T2: native archive downloaded under a different server name still extracts"
WORK="$SANDBOX/t2"
mkdir -p "$WORK"
: > "$SHIM_CALL_LOG"
export MOCK_WGET_SRC="$FIX/build-7f3a.tar"
out=$(
    cd "$WORK" && downloadWithFallback "https://cdn.supersmashflash.com/ssf2/downloads/x/build-7f3a.tar" "$dwl_native_file" \
        && extractNativeArchive "$dwl_native_file" \
        && echo "CWD=$(pwd)" && { test -f trust-ssf2.sh && echo "FOUND"; } 2>&1
)
rc=$?
assert_true "T2 download and extract exit 0 (rc=$rc)" test "$rc" -eq 0
assert_contains "T2 script file extracted into the fixed folder" "FOUND" "$out"
assert_contains "T2 ran inside the fixed folder" "CWD=" "$out"
assert_contains "T2 folder is the known native name" "/SSF2BetaLinux" "$out"
assert_true "T2 archive saved under the fixed name" test -f "$WORK/$dwl_native_file"
echo ""

# --- T3: wget saved the archive with -O to the fixed name ---
echo "T3: wget was called with -O and the fixed name"
calls=$(cat "$SHIM_CALL_LOG")
assert_contains "T3 wget -O fixed name" "wget -O $dwl_native_file https://" "$calls"
echo ""

# --- T4: portable zip downloaded under a different server name still extracts ---
echo "T4: portable zip downloaded under a different server name still extracts"
WORK="$SANDBOX/t4"
mkdir -p "$WORK"
: > "$SHIM_CALL_LOG"
export MOCK_WGET_SRC="$FIX/build-7f3a.zip"
out=$(
    cd "$WORK" && downloadWithFallback "https://cdn.supersmashflash.com/ssf2/downloads/x/build-7f3a.zip" "$dwl_wine_port_file" \
        && extractWinPortableArchive "$dwl_wine_port_file" \
        && { test -f SSF2.exe && echo "FOUND"; } 2>&1
)
rc=$?
assert_true "T4 download and extract exit 0 (rc=$rc)" test "$rc" -eq 0
assert_contains "T4 exe extracted and entered" "FOUND" "$out"
assert_true "T4 archive saved under the fixed name" test -f "$WORK/$dwl_wine_port_file"
echo ""

# --- T5: only the shim was called, nothing reached the network ---
echo "T5: the run used only the wget shim"
assert_true "T5 wget resolves to the shim" test "$(command -v wget)" = "$SHIM_DIR/wget"
assert_true "T5 every recorded call is wget" bash -c '! grep -qvE "^wget " "$1"' _ "$SHIM_CALL_LOG"
echo ""

echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

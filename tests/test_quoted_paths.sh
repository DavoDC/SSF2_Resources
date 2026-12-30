#!/usr/bin/env bash
# Tests that INSTALL_SSF2.sh quotes its path and name arguments, so an install
# folder with a space (e.g. "My Games") works.
# Usage: bash tests/test_quoted_paths.sh
# Run from any directory - dry-run with a stubbed curl on PATH, no network calls

PASS=0
FAIL=0
INSTALL_SCRIPT="$(cd "$(dirname "$0")" && pwd)/../scripts/INSTALL_SSF2.sh"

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

# --- T1: no unquoted path or name arguments in executed commands ---
# Glob patterns (tar -xf $patt_native, unzip, wine) stay unquoted on purpose,
# so they are not in this list. Lines that only print text are skipped.
echo "T1: no unquoted path or name arguments in executed commands"
lint_hits=$(grep -nE 'mkdir -p \$|cd \$|rm \$|cat \$|install \$|isNotInstalled \$|extractDwlUrl \$|wget -q \$|-O \$|-o \$|dpkg-query .* \$1|grep \$1' "$INSTALL_SCRIPT" \
    | grep -vE 'echo|printf|printDryBanner|printYellow|^[0-9]+:[[:space:]]*#' || true)
assert "T1 no unquoted path or name arguments" "" "$lint_hits"
if [[ -n "$lint_hits" ]]; then
    echo "$lint_hits"
fi

# --- T2: dry-run with the script inside a folder with a space creates the install folder ---
echo ""
echo "T2: dry-run from a folder with a space creates and enters the install folder"
WORK_DIR="$(mktemp -d)"
STUB_DIR="$WORK_DIR/stubs"
SPACED_DIR="$WORK_DIR/My Games"
mkdir -p "$STUB_DIR" "$SPACED_DIR"
cp "$INSTALL_SCRIPT" "$SPACED_DIR/INSTALL_SSF2.sh"

# Stub curl: returns HTTP 200 for HEAD checks and writes an empty page for fetches
cat > "$STUB_DIR/curl" <<'STUB'
#!/usr/bin/env bash
for arg in "$@"; do
    if [[ "$arg" == "%{http_code}" ]]; then echo "200"; exit 0; fi
done
out=""
prev=""
for arg in "$@"; do
    [[ "$prev" == "-o" ]] && out="$arg"
    prev="$arg"
done
[[ -n "$out" ]] && : > "$out"
exit 0
STUB
chmod +x "$STUB_DIR/curl"

run_out=$(cd "$WORK_DIR" && PATH="$STUB_DIR:$PATH" DRY_RUN=true bash "$SPACED_DIR/INSTALL_SSF2.sh" <<< "C" 2>&1)
result=$?
[[ -d "$SPACED_DIR/SSF2" ]] && install_dir_ok="yes" || install_dir_ok="no"
assert "T2 install folder created inside the spaced folder" "yes" "$install_dir_ok"
assert "T2 script finished with exit 0" "0" "$result"
path_err="none"
if [[ "$run_out" == *"No such file or directory"* || "$run_out" == *"too many arguments"* ]]; then
    path_err="error"
fi
assert "T2 no path errors in output" "none" "$path_err"
rm -rf "$WORK_DIR"

echo ""
echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

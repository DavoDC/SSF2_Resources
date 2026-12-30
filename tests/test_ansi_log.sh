#!/usr/bin/env bash
# Tests that INSTALL_SSF2.sh writes no raw ANSI escape codes to the log file
# or to piped stdout.
# Usage: bash tests/test_ansi_log.sh
# Run from any directory - runs the script in dry-run mode, no network calls

PASS=0
FAIL=0
INSTALL_SCRIPT="$(cd "$(dirname "$0")" && pwd)/../scripts/INSTALL_SSF2.sh"
ESC=$'\x1b'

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

# --- T1: stripAnsi removes colour and clear-screen codes, keeps text ---
echo "T1: stripAnsi removes SGR colour and clear-screen codes"
source <(awk '/^function stripAnsi/,/^\}/' "$INSTALL_SCRIPT")
sample=$'\033[0;33mYellow text\033[0m\n\033[H\033[2JPlain line'
out="$(printf '%s' "$sample" | stripAnsi)"
assert "T1 codes removed, text kept" "$(printf 'Yellow text\nPlain line')" "$out"

# --- T2: dry-run piped through tee leaves no escape codes in stdout or log ---
echo ""
echo "T2: piped dry-run run writes no escape codes to stdout or the log file"
TEMP_DIR="$(mktemp -d)"
(
    cd "$TEMP_DIR" && DRY_RUN=true bash "$INSTALL_SCRIPT" <<< "C" 2>&1 | tee "$TEMP_DIR/stdout.txt" > /dev/null
)
# The log is written by a tee/sed pair that may finish after the script exits.
tries=50
while (( tries-- > 0 )); do
    log_file=$(ls "$TEMP_DIR"/ssf2-install-*.log 2>/dev/null | head -1)
    grep -q "Enjoy playing SSF2 on Linux" "$log_file" 2>/dev/null && break
    sleep 0.2
done
stdout_esc=$(grep -c "$ESC" "$TEMP_DIR/stdout.txt" 2>/dev/null)
log_esc=$(grep -c "$ESC" "$log_file" 2>/dev/null)
log_done=$(grep -c "Enjoy playing SSF2 on Linux" "$log_file" 2>/dev/null)
rm -rf "$TEMP_DIR"
assert "T2 log file was written to completion" "1" "${log_done:-0}"
assert "T2 stdout has 0 escape lines" "0" "${stdout_esc:-0}"
assert "T2 log has 0 escape lines" "0" "${log_esc:-0}"

echo ""
echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

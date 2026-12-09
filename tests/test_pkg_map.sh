#!/usr/bin/env bash
# Tests for distro package-name mapping in INSTALL_SSF2.sh
# Debian names are mapped to their dnf (Fedora) and pacman (Arch) equivalents.
# Usage: bash tests/test_pkg_map.sh
# Run from any directory - no network calls: curl and wget are PATH shims.

PASS=0
FAIL=0
INSTALL_SCRIPT="$(cd "$(dirname "$0")" && pwd)/../scripts/INSTALL_SSF2.sh"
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

source <(awk '/^function pkgName/,/^\}/' "$INSTALL_SCRIPT")

assert_eq() {
    local label="$1" expected="$2" actual="$3"
    if [[ "$actual" == "$expected" ]]; then
        echo "  PASS: $label"
        ((PASS++))
    else
        echo "  FAIL: $label (expected='$expected', got='$actual')"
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

# Run the whole script in dry-run with a simulated package manager, print its log
dry_run_log() {
    local pm="$1" choice="$2" dir
    dir="$(mktemp -d "$SANDBOX/run.XXXX")"
    (cd "$dir" && DRY_RUN=true DRY_RUN_PKG_MANAGER="$pm" bash "$INSTALL_SCRIPT" <<< "$choice" > /dev/null 2>&1)
    local tries=50 log_file
    while (( tries-- > 0 )); do
        log_file=$(ls "$dir"/ssf2-install-*.log 2>/dev/null | head -1)
        grep -q "Enjoy playing SSF2 on Linux" "$log_file" 2>/dev/null && break
        sleep 0.2
    done
    tr -d '\r' < "$log_file" 2>/dev/null
}

echo "=== package-name mapping tests ==="
echo ""

echo "T1: pkgName on apt keeps Debian names"
PKG_MANAGER=apt
assert_eq "T1 libcanberra-gtk-module" "libcanberra-gtk-module" "$(pkgName libcanberra-gtk-module)"
assert_eq "T1 libnss3" "libnss3" "$(pkgName libnss3)"
assert_eq "T1 winbind" "winbind" "$(pkgName winbind)"
assert_eq "T1 unmapped name passes through" "wget" "$(pkgName wget)"

echo ""
echo "T2: pkgName on dnf maps to Fedora names"
PKG_MANAGER=dnf
assert_eq "T2 libcanberra-gtk-module" "libcanberra-gtk3" "$(pkgName libcanberra-gtk-module)"
assert_eq "T2 libnss3" "nss" "$(pkgName libnss3)"
assert_eq "T2 winbind" "samba-winbind" "$(pkgName winbind)"
assert_eq "T2 unmapped name passes through" "unzip" "$(pkgName unzip)"

echo ""
echo "T3: pkgName on pacman maps to Arch names"
PKG_MANAGER=pacman
assert_eq "T3 libcanberra-gtk-module" "libcanberra" "$(pkgName libcanberra-gtk-module)"
assert_eq "T3 libnss3" "nss" "$(pkgName libnss3)"
assert_eq "T3 winbind" "samba" "$(pkgName winbind)"
assert_eq "T3 unmapped name passes through" "tar" "$(pkgName tar)"

echo ""
echo "T4: dry run on dnf (Wine Installer) shows the mapped names"
out=$(dry_run_log dnf "B")
assert_contains "T4 simulating dnf" "simulating" "$out"
assert_contains "T4 canberra mapped" "install libcanberra-gtk3" "$out"
assert_contains "T4 nss mapped" "install nss" "$out"
assert_contains "T4 winbind mapped" "install samba-winbind" "$out"
assert_not_contains "T4 no Debian canberra name" "install libcanberra-gtk-module" "$out"
assert_not_contains "T4 no wine32 on dnf" "install wine32" "$out"

echo ""
echo "T5: dry run on pacman (Wine Installer) shows the mapped names"
out=$(dry_run_log pacman "B")
assert_contains "T5 canberra mapped" "install libcanberra" "$out"
assert_not_contains "T5 no Debian canberra name" "install libcanberra-gtk-module" "$out"
assert_contains "T5 nss mapped" "install nss" "$out"
assert_contains "T5 winbind mapped" "install samba" "$out"
assert_not_contains "T5 no wine32 on pacman" "install wine32" "$out"

echo ""
echo "T6: dry run default stays apt with Debian names"
out=$(dry_run_log "" "B")
assert_contains "T6 simulating apt" "simulating Debian/Ubuntu with apt" "$out"
assert_contains "T6 Debian canberra name" "install libcanberra-gtk-module" "$out"
assert_contains "T6 wine32 on apt" "install wine32" "$out"

echo ""
echo "==================================="
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1

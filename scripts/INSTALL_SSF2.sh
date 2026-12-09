#!/usr/bin/env bash

### SCRIPT FOR INSTALLING SSF2 ON LINUX ###
###
### Brief Description: Install a Linux SSF2 version of the user's choosing
###
### Author: davo#1776
###
### First Created: 27/06/22
###
### Tested On: Ubuntu 22.04 LTS (Jammy Jellyfish)
###
### Distro Support:
###   Fully supported (Debian/Ubuntu family - uses apt):
###     Ubuntu, Debian, Linux Mint, Pop!_OS, Elementary OS, Zorin OS, KDE Neon,
###     and any distro whose /etc/os-release ID_LIKE contains 'ubuntu' or 'debian'.
###
###   Basic support (not tested - package names may differ):
###     Fedora, RHEL, CentOS Stream (uses dnf)
###     Arch Linux, Manjaro, EndeavourOS (uses pacman)
###     Note: package names are mapped to the Fedora/Arch equivalents (see pkgName).
###     Note: Wine is installed as a single package on Fedora/Arch (32-bit included).
###
###   Unsupported: script prints a message and exits cleanly.
###
### Usage:
### 1. Open the folder where you want SSF2 to be installed with your File Manager GUI.
####  - Note: A folder named 'SSF2' will be created here
### 2. Right click in it and select "Open in Terminal".
### 3. Paste in this command to get the script: "wget https://github.com/DavoDC/SSF2_Resources/raw/main/scripts/INSTALL_SSF2.sh"
### 4. Enable the script using: "chmod u+x INSTALL_SSF2.sh"
### 5. Run the script using: "./INSTALL_SSF2.sh" and follow the prompts
###
### This is a 'scriptified' version of the steps from the Player Guide.
### https://docs.google.com/document/d/1l5VrAaWmLozu9qnwdjz6MGA9GyurlkgNF8t72eZ4-54/edit#heading=h.cmlrz1iib8bd
### Also automates the video process
### https://www.youtube.com/watch?v=vHMe8zDKM9A
### 
###





# Stop on any failed command, unset variable or failed pipe stage
set -euo pipefail


########## GLOBAL VARIABLES

# Version booleans - True if that version has been chosen
native=false     
wine_inst=false
wine_port=false

# Version string/description
version_desc=""

# Official download URL
offURL="https://www.supersmashflash.com/play/ssf2/downloads/"

# Download page file name
offURLfile="dwl.html"

# Regex patterns for version downloads
patt_native="SSF2BetaLinux.*.tar"
patt_wine_inst="SSF2BetaSetup.32bit.*.exe" 
patt_wine_port="SSF2BetaWindows.32bit.*.portable.zip"

# Fixed local names for the downloads: wget -O saves each file under its name here,
# and extraction uses the same name, so a different server-side file name cannot
# make extraction silently find nothing
dwl_native_file="SSF2-native-download.tar"
dwl_wine_inst_file="SSF2-wine-installer-download.exe"
dwl_wine_port_file="SSF2-wine-portable-download.zip"
native_dir="SSF2BetaLinux"

# For coloured printing - only when stdout is a terminal, so piped output has no raw codes
if [ -t 1 ]; then
	yellow='\033[0;33m'
	nc='\033[0m'
else
	yellow=''
	nc=''
fi

# Dry run mode - show steps but skip execution (set via env var or auto on Windows)
DRY_RUN="${DRY_RUN:-false}"





########## HELPER FUNCTIONS

### Helper Function: isNotInstalled()
# Given a package name, return true if NOT installed and false otherwise.
# Argument 1: Package Name
function isNotInstalled() {

	case "$PKG_MANAGER" in
		apt)
			# Original Debian/Ubuntu check - unchanged
			check=$(dpkg-query -W --showformat='${Status}\n' "$1"|grep "install ok installed")
			if [ "" = "$check" ]; then
				return 0;
			else
				return 1;
			fi
			;;
		dnf)
			rpm -q "$1" &>/dev/null && return 1 || return 0
			;;
		pacman)
			pacman -Q "$1" &>/dev/null && return 1 || return 0
			;;
		*)
			echo "ERROR: Unsupported package manager '$PKG_MANAGER'. Stopping." >&2
			exit 1
			;;
	esac
}


### Helper Function: aptUpdate()
# Refresh apt package lists. On failure print a status line and the last
# error lines instead of hiding them, then carry on (installs may still work).
function aptUpdate() {
	local out
	if out=$(sudo apt update 2>&1); then
		echo "Package lists updated."
	else
		echo "WARNING: 'sudo apt update' failed, so Wine may not install. Last lines:"
		printf '%s\n' "$out" | tail -n 5
	fi
}


### Helper Function: pkgName()
# Map a Debian package name to the name used by the current package manager
# Argument 1: Debian Package Name
function pkgName() {
	case "$PKG_MANAGER:$1" in
		dnf:libcanberra-gtk-module)    echo "libcanberra-gtk3" ;;
		dnf:libnss3)                   echo "nss" ;;
		dnf:winbind)                   echo "samba-winbind" ;;
		pacman:libcanberra-gtk-module) echo "libcanberra" ;;
		pacman:libnss3)                echo "nss" ;;
		pacman:winbind)                echo "samba" ;;
		*)                             echo "$1" ;;
	esac
}


### Helper Function: install()
# Given a package name, install if it isn't installed
# Argument 1: Package Name
function install() {

	local pkg
	pkg="$(pkgName "$1")"

	if [[ "$DRY_RUN" == "true" ]]; then
		printDryBanner "sudo install $pkg"
		return 0
	fi

	# If not installed
	if isNotInstalled "$pkg"; then

		# Install it unattended
		case "$PKG_MANAGER" in
			apt)    sudo apt install "$pkg" -y ;;
			dnf)    sudo dnf install "$pkg" -y ;;
			pacman) sudo pacman -S --noconfirm "$pkg" ;;
		esac
	fi
}


### Helper Function: extractDwlUrl()
# Extract the download URL of the chosen version
# Argument 1: Regex Pattern for Version
function extractDwlUrl() {
	
	url="$(cat "$offURLfile" | grep -Eo '(http|https)://[a-zA-Z0-9./?=_%:-]*' | \
	sort -u | grep 'https://cdn.supersmashflash.com/ssf2/downloads' | grep "$1" || true )"

	echo "$url"
}



### Helper Function: requireDwlUrl()
# Stop with a clear message if no download URL was found on the official page
# Argument 1: Extracted download URL (may be empty)
# Argument 2: Regex pattern used to find it
function requireDwlUrl() {
	if [[ -n "$1" ]]; then
		return 0
	fi

	echo ""
	echo "ERROR: Could not find a download link on the official download page."
	echo "Page checked: $offURL"
	echo "Pattern used: $2"
	echo "The page layout may have changed. Please check the page for the download link,"
	echo "or report this at: https://github.com/DavoDC/SSF2_Resources/issues"
	exit 1
}


### Helper Function: downloadWithFallback()
# Download a file, with a dot-form fallback for SSF2 CDN version URL mismatches
# The CDN sometimes links v1.x.x when the file lives at v.1.x.x or vice versa
# Tries the original URL first; if wget fails, retries with the alternate dot form
# Argument 1: Download URL
### Helper Function: urlReachable()
# Quick check (no download) that a URL answers, so a bad URL fails in seconds
# instead of after a long download timeout.
# Argument 1: URL
function urlReachable() {
	wget --spider -q --timeout=10 --tries=1 "$1"
}


function downloadWithFallback() {
	local url="$1"
	local out_file="$2"
	local alt_url

	echo "Downloading: $url"
	if urlReachable "$url" && wget -O "$out_file" "$url"; then
		return 0
	fi

	# Toggle dot after 'v' in version segment and retry
	if [[ "$url" =~ v\.[0-9] ]]; then
		# shellcheck disable=SC2001 # capture group needs sed
		alt_url=$(sed 's/v\.\([0-9]\)/v\1/' <<< "$url")
	elif [[ "$url" =~ v[0-9] ]]; then
		# shellcheck disable=SC2001 # capture group needs sed
		alt_url=$(sed 's/v\([0-9]\)/v.\1/' <<< "$url")
	else
		printDownloadError "$url"
		return 1
	fi

	echo ""
	echo "Download failed. SSF2 CDN has a known dot mismatch in version URLs."
	echo "Retrying with alternate URL: $alt_url"
	if urlReachable "$alt_url" && wget -O "$out_file" "$alt_url"; then
		return 0
	fi
	printDownloadError "$url" "$alt_url"
	return 1
}


### Helper Function: printDownloadError()
# Explain a failed download: every URL tried, and what the user can do next
# Arguments: every URL tried
function printDownloadError() {
	echo ""
	echo "ERROR: Download failed."
	for tried_url in "$@"; do
		echo "URL tried: $tried_url"
	done
	echo "Check your internet connection and try again."
	echo "Open the URL in a browser to see if the file exists, or report this at: https://github.com/DavoDC/SSF2_Resources/issues"
}


### Helper Function: verifyDownload()
# Reject a download that is missing, tiny, or a truncated tar archive, before extraction
# Argument 1: Downloaded file name
function verifyDownload() {
	local file="$1"
	local min_bytes=1048576
	local size=0

	if [ -f "$file" ]; then
		size=$(wc -c < "$file")
	fi

	if [ "$size" -lt "$min_bytes" ] || { [[ "$file" == *.tar ]] && ! tar -tf "$file" > /dev/null 2>&1; }; then
		echo ""
		echo "ERROR: The downloaded file '$file' looks incomplete ($size bytes)."
		echo "The download was probably cut off. Delete it and run the script again."
		echo "If this keeps happening, report it at: https://github.com/DavoDC/SSF2_Resources/issues"
		return 1
	fi

	return 0
}


### Helper Function: extractNativeArchive()
# Unpack the native download into the fixed folder, then go into it
# Extracts by the name wget saved the file under, never by a glob over the download folder
# Argument 1: Downloaded archive file name
function extractNativeArchive() {
	# Move any previous install aside instead of extracting over it
	if [ -e "$native_dir" ]; then
		local old_dir
		old_dir="$native_dir.old-$(date +%Y%m%d-%H%M%S)"
		mv "$native_dir" "$old_dir" || { echo "ERROR: Could not move the old $native_dir folder aside. Stopping."; exit 1; }
		echo "Moved the previous install to '$old_dir' (delete it once the new version works)."
	fi

	tar -xf "$1" --one-top-level="$native_dir"

	# Go into created folder
	cd "$native_dir" || { echo "ERROR: Could not enter the SSF2BetaLinux folder. The download may have failed to extract. Stopping."; exit 1; }
}


### Helper Function: extractWinPortableArchive()
# Unpack the Wine portable download, then go into the folder it contains
# Extracts by the name wget saved the file under, never by a glob over the download folder
# Argument 1: Downloaded zip file name
function extractWinPortableArchive() {
	unzip -qq "$1"

	# Go into the folder inside the zip
	cd SSF2BetaWindows.32bit.*.portable || { echo "ERROR: Could not enter the SSF2BetaWindows folder. The download may have failed to extract. Stopping."; exit 1; }
}


### Helper Function: stripAnsi()
# Filter stdin to stdout with terminal escape codes (colour, clear-screen) removed
# Used for the log file so it stays plain text even when run from a terminal
function stripAnsi() {
	sed -u 's/\x1b\[[0-9;?]*[A-Za-z]//g'
}


### Helper Function: printYellow()
# Prints a string in yellow
# Argument 1: String
function printYellow() {
	printf '%b' "${yellow}$1${nc}"
}


### Helper Function: giveBashrcAdvice()
# Print advice regarding bashrc functions
# Argument 1: Run Command
# Argument 2: Function Name
function giveBashrcAdvice() {
	echo ""
	echo "Advice on running the game ($version_desc):"
	echo "You have to open a terminal in the"
	echo "'$(pwd)' folder/directory,"
	echo "and type '$1'."
	echo ""
	echo "To make starting it easier, you can add a function to your '~/.bashrc' file."
	echo "If you add this to your '~/.bashrc' file, you can start SSF2 from anywhere."
	printYellow " function $2 {"
    printYellow "\n    cd \"$(pwd)\""
    printYellow "\n    $1"
	printYellow "\n }"
	echo ""
	echo "To open your '~/.bashrc' file in your default editor, use the command:"
	printYellow "xdg-open ~/.bashrc"
	echo ""
	echo "Once this is set up, type '$2' to start the game from any terminal."
	echo ""
}


### Helper Function: giveRemoveAdvice()
# Print advice regarding removing downloaded files
# Argument 1: Regex Pattern for Version
function giveRemoveAdvice() {
	printYellow "rm $1 && echo 'Removed $version_desc archive'"
}


### Helper Function: printDryBanner()
# Print a prominent DRY RUN notice before a skipped step
# Argument 1: Action description
function printDryBanner() {
	echo ""
	echo "=========================================="
	echo "  *** DRY RUN *** Skipping: $1"
	echo "=========================================="
	echo ""
}








########## ACTUAL SCRIPT


### Starting message
if [ -t 1 ]; then
	clear
fi
echo "#### INSTALL SSF2 ON LINUX #### - by davo#1776"
echo ""

### Start logging to file (terminal keeps colours, the log file gets plain text)
LOG_FILE="./ssf2-install-$(date +%Y%m%d-%H%M%S).log"
exec > >(tee -a >(stripAnsi >> "$LOG_FILE")) 2>&1
echo "Log file: $LOG_FILE"
echo ""

### Detect Windows and enable dry-run instead of exiting
if [[ "$OSTYPE" == "msys" || "$OSTYPE" == "cygwin" ]]; then
    DRY_RUN=true
fi

if [[ "$DRY_RUN" == "true" ]]; then
    echo ""
    echo "=========================================="
    echo "  *** DRY RUN MODE ***"
    echo "  This script is Linux-only."
    echo "  Running in dry-run: steps are shown"
    echo "  but NOT executed on your system."
    echo "=========================================="
    echo ""
fi


### Detect distro and set package manager
if [[ "$DRY_RUN" == "true" ]]; then
    PKG_MANAGER="${DRY_RUN_PKG_MANAGER:-apt}"
    if [[ "$PKG_MANAGER" == "apt" ]]; then
        echo "(Dry run: simulating Debian/Ubuntu with apt)"
    else
        echo "(Dry run: simulating package manager $PKG_MANAGER)"
    fi
    echo ""
else
    if [ ! -f /etc/os-release ]; then
        echo "Cannot detect Linux distro (/etc/os-release not found). Exiting."
        exit 1
    fi

    # shellcheck source=/dev/null
    . /etc/os-release
    case "${ID:-} ${ID_LIKE:-}" in
        *debian*|*ubuntu*) PKG_MANAGER="apt"    ;;
        *fedora*|*rhel*|*centos*) PKG_MANAGER="dnf" ;;
        *arch*)            PKG_MANAGER="pacman"  ;;
        *)
            echo "Unsupported distro: ${PRETTY_NAME:-unknown}"
            echo "Supported distros: Debian, Ubuntu, Linux Mint, Pop!_OS (and other Ubuntu/Debian derivatives), Fedora, Arch Linux."
            echo "To request support for your distro, open an issue at:"
            echo "https://github.com/DavoDC/SSF2_Resources/issues"
            exit 1
            ;;
    esac

    echo "Detected distro: ${PRETTY_NAME:-${ID:-unknown}} (package manager: $PKG_MANAGER)"
    echo ""
fi

### Get desired version
echo "Which version would you like to install?"
echo " A) Native"
echo " B) Wine Installer"
echo " C) Wine Portable"
echo ""
echo "To help you decide, check the comparison table in the Player Guide:"
printYellow "https://docs.google.com/document/d/1l5VrAaWmLozu9qnwdjz6MGA9GyurlkgNF8t72eZ4-54/edit#heading=h.cmlrz1iib8bd"
echo ""
echo ""
echo "If you are not sure, choose/type 'C'."
echo ""
echo "Type the letter of your desired version and press enter."
echo "Choice (A or B or C):"
read -r chosen_version || true


### Check choice and process user input
if [ "$chosen_version" = "A"  ] || [ "$chosen_version" = "a"  ]; then
	native=true
	version_desc="Native Version"
	
elif [ "$chosen_version" = "B" ] || [ "$chosen_version" = "b"  ]; then
	wine_inst=true
	version_desc="Wine Installer Version"
	
elif [ "$chosen_version" = "C" ] || [ "$chosen_version" = "c"  ]; then
	wine_port=true
	version_desc="Wine Portable Version"

else
	echo "Invalid choice!"
	echo "Please run the script again"
	exit 1
fi



# Space
echo ""
echo ""
echo ""




####### COMMON TASKS


# Notify/confirm
echo "Installing $version_desc..."
read -r -p "Press any key to continue......" || true
echo ""




###### Install universal dependencies

### Install canberra library
install "libcanberra-gtk-module"


### Install libnss library 
# Needed on Chromebooks
install "libnss3"




### Setup install folder

# Retrieve the directory in which this script is running
script_dir="$( cd "$( dirname "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )"

# Determine the install path
installPath=$script_dir/SSF2

# Make folder (or do nothing if it exists already)
# (a failure is reported by the cd guard below)
mkdir -p "$installPath" || true



# Notify
echo "Downloading $version_desc..."
echo "This may take some time, please keep the terminal open..."
echo ""
	
# Install wget if needed
install "wget"

# Go into folder
cd "$installPath" || { echo "ERROR: Could not enter the install folder '$installPath'. Stopping."; exit 1; }

## Extract download URLs
echo "Extracting download URLs from official site.."
echo ""

# Download official download page as HTML
if [[ "$DRY_RUN" == "true" ]]; then
    curl -s "$offURL" -o "$offURLfile" || true
else
    wget -q "$offURL" -O "$offURLfile" || { echo "ERROR: Could not fetch the download page $offURL. Check your internet connection and try again."; exit 1; }
fi

# Holder
dwlURL=""


# Extract from HTML
dwlPatt=""
dwlFile=""
if [ "$native" = true ]; then
	dwlPatt=$patt_native
	dwlFile=$dwl_native_file
elif [ "$wine_inst" = true ]; then
	dwlPatt=$patt_wine_inst
	dwlFile=$dwl_wine_inst_file
elif [ "$wine_port" = true ]; then
	dwlPatt=$patt_wine_port
	dwlFile=$dwl_wine_port_file
fi
dwlURL="$(extractDwlUrl "$dwlPatt")"

# Remove HTML download
rm "$offURLfile"


# Download chosen SSF2 version file
if [[ "$DRY_RUN" == "true" ]]; then
    printDryBanner "wget -O $dwlFile $dwlURL"
    echo "HEAD-checking URL accessibility..."
    http_code=$(curl -sI -o /dev/null -w "%{http_code}" "$dwlURL" || true)
    echo "HEAD check: HTTP $http_code"
    if [[ "$http_code" == "200" ]]; then
        echo "URL is valid and reachable."
    else
        echo "WARNING: URL returned HTTP $http_code - real download may fail on Linux."
    fi
    echo ""
else
    requireDwlUrl "$dwlURL" "$dwlPatt"
    downloadWithFallback "$dwlURL" "$dwlFile" || exit 1
    verifyDownload "$dwlFile" || exit 1
fi

# Space
echo ""







##### Install Native Version
if [ "$native" = true ]; then

	# Extract
	echo "Extracting downloaded archive..."
	echo ""
	install "tar"
	if [[ "$DRY_RUN" == "true" ]]; then
		printDryBanner "tar -xf $dwl_native_file --one-top-level=$native_dir"
		printDryBanner "cd $native_dir/"
		printDryBanner "chmod u+x trust-ssf2.sh && ./trust-ssf2.sh (fix script)"
	else
		extractNativeArchive "$dwl_native_file"

		# Run fix script
		echo "Running fix script..."
		echo ""
		chmod u+x trust-ssf2.sh && ./trust-ssf2.sh
		echo ""
	fi

	# Print advice regarding bashrc functions
	# Argument 1: Run Command
	# Argument 2: Function Name
	[[ "$DRY_RUN" == "true" ]] && echo "(Dry run: paths below would reflect your Linux install directory)"
	giveBashrcAdvice "./SSF2" "native_ssf2"

	# Give replay folder tip
	echo "For the Native Linux version,"
	echo "there is no replay autosave option in the Data menu."
	echo "Thus there is no autosaved replay folder for this version."
fi




##### Wine
if [ "$wine_inst" = true  ] || [ "$wine_port" = true  ]; then
    echo "Installing Wine..."
	echo ""

	if [ "$PKG_MANAGER" = "apt" ]; then
		if [[ "$DRY_RUN" == "true" ]]; then
			printDryBanner "sudo dpkg --add-architecture i386"
			printDryBanner "sudo apt update"
		else
			# Enable 32-bit packages (Debian/Ubuntu only)
			sudo dpkg --add-architecture i386

			# Update package lists with new 32 bit packages (errors are reported)
			aptUpdate
		fi
		install "wine"
		install "wine32"
		install "winbind"
	else
		# On Fedora/Arch, wine includes 32-bit support in the main package
		install "wine"
		install "winbind"
	fi

fi




##### Install Wine Installer Version
if [ "$wine_inst" = true ]; then

	# Notify
	echo "An installer window will soon appear."
	echo "You will need to follow the prompts."
	read -r -p "Press any key when you're ready....." || true

	# Open Windows installer with Wine
	if [[ "$DRY_RUN" == "true" ]]; then
		printDryBanner "wine $dwl_wine_inst_file"
	else
		wine "$dwl_wine_inst_file"
	fi

	# Give advice
	echo ""
	echo ""
	echo "Advice on making the game easier to start on Ubuntu:"
	echo "Press your Windows key to search then type 'Super'."
	echo "SSF2 should come up as it is now in your list of applications."
	echo "Just click on it to start the game."
	echo ""
	echo "You can also right-click on the app after finding it in search,"
	echo "and add it to favourites for easier future access."
	echo ""
	echo "You can also copy the '.desktop' file to your desktop,"
	echo "right click on it, and enable/allow launching,"
	echo "to get a desktop shortcut."
	echo ""
fi



##### Install Wine Portable Version
if [ "$wine_port" = true ]; then

	# Extract
	echo "Extracting downloaded archive..."
	echo ""
	install "unzip"
	if [[ "$DRY_RUN" == "true" ]]; then
		printDryBanner "unzip -qq $dwl_wine_port_file"
		printDryBanner "cd SSF2BetaWindows.32bit.*.portable"
	else
		extractWinPortableArchive "$dwl_wine_port_file"
	fi

	# Print advice regarding bashrc functions
	# Argument 1: Run Command
	# Argument 2: Function Name
	[[ "$DRY_RUN" == "true" ]] && echo "(Dry run: paths below would reflect your Linux install directory)"
	giveBashrcAdvice "wine SSF2.exe" "wine_ssf2"
fi








##### Wine Autosaved Replay Path Tip
if [ "$wine_inst" = true  ] || [ "$wine_port" = true  ]; then
    echo ""
	echo "Note about Autosaved Replay Path:"
	echo "For both wine versions (Installer and Portable),"
	echo "the autosaved replay folder path will be something like:"
	if [[ "$DRY_RUN" == "true" ]]; then
		echo "/home/YOUR_USER/.wine/drive_c/users/YOUR_USER/SSF2Replays"
	else
		echo "/home/${USER:-$(whoami)}/.wine/drive_c/users/${USER:-$(whoami)}/SSF2Replays"
	fi
fi






# Finish up
echo ""
echo ""
echo ""
echo "FINISHED!"
echo ""
echo "You can now remove the downloaded archive/installer if you wish,"
echo "to free up space, now that installation has finished,"
echo "using the following command:"
if [ "$native" = true ]; then
	giveRemoveAdvice "$patt_native"
elif [ "$wine_inst" = true ]; then
	giveRemoveAdvice "$patt_wine_inst"
elif [ "$wine_port" = true ]; then
	giveRemoveAdvice "$patt_wine_port"
fi
echo ""
echo ""
echo "If you have any issues, check the Linux Troubleshooting section in the Player Guide:"
printYellow "https://docs.google.com/document/d/1l5VrAaWmLozu9qnwdjz6MGA9GyurlkgNF8t72eZ4-54/edit#heading=h.3i7wifh0e5nc"
echo ""
echo ""
echo "Enjoy playing SSF2 on Linux!"
echo ""
exit

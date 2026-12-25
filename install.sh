#!/bin/sh
# Installs nex, the review node of the i7n Platform, for the current user.
# With the Workspace id and the token of the install command that a Workspace
# shows in the console, it then starts nex and registers this machine:
#
#   curl -fsSL https://raw.githubusercontent.com/i7n-inc/nex-releases/main/install.sh | sh -s -- --workspace <workspace id> --token <token>
#
# Without them it installs nex, or moves it to the latest release, and does
# nothing else:
#
#   curl -fsSL https://raw.githubusercontent.com/i7n-inc/nex-releases/main/install.sh | sh
#
# Install. It reads the release manifest (version.json), downloads the nex
# binary for this machine from the release the manifest names, checks the
# binary against the SHA-256 in the manifest, and only then puts it in
# ~/.local/bin. No sign-in and no root are needed. Linux and macOS, amd64 and
# arm64. When this fails (no manifest, a failed download, a checksum that
# does not match, a machine that is not supported) nothing is installed,
# nothing is left behind and the exit code is not zero.
#
# Start and register. It runs `nex start`, unless nex already runs, and then
# `nex register`. The node is then pending on the Workspace until it is
# approved in the console; `nex status` shows where it stands. When the
# registration fails, nex says why and what to do, the exit code is not zero,
# and the script undoes what it did itself and nothing else: it stops the
# daemon if it started it, and removes each of nex's folders that this run
# created: the state folder (~/.local/share/i7n/nex), the configuration
# folder (~/.config/i7n/nex) when it is empty, and their parents
# (~/.local/share/i7n and ~/.config/i7n) when they are empty. So a failed
# first install leaves nothing behind but the nex binary. A daemon that
# already ran, a folder that was already there, with everything in it, and
# an earlier registration are left exactly as they were.
#
# The token is a secret that works once, for 15 minutes. The script hands it
# to `nex register` and never prints it or writes it to a file.
#
# Environment:
#   NEX_INSTALL_DIR        where to put nex; default ~/.local/bin
#   NEX_INSTALL_BASE_URL   another copy of the releases, laid out as
#                          <base>/version.json and
#                          <base>/releases/download/<version>/nex-<os>-<arch>.
#                          Must be https, or http on localhost or 127.0.0.1,
#                          without a user name or a password in it.
#   NEX_CONTROL_PLANE_URL  read by nex, not by this script: another address
#                          of the i7n Platform than the one built into nex,
#                          for the daemon this script starts.
set -eu

MANIFEST_URL="https://raw.githubusercontent.com/i7n-inc/nex-releases/main/version.json"
DOWNLOAD_URL="https://github.com/i7n-inc/nex-releases/releases/download"

tmp=""
target_tmp=""
created_dir=""

# Of the start and register steps: the arguments, the installed binary, and
# what this run did that a failed registration must undo.
workspace=""
token=""
nex=""
started_daemon=""
created_state=""
# Folders this run created that are removed again only when they are empty,
# one per line, the deepest first.
created_empty=""

cleanup() {
	undo_start
	[ -z "$tmp" ] || rm -rf "$tmp"
	[ -z "$target_tmp" ] || rm -f "$target_tmp"
	[ -z "$created_dir" ] || rmdir "$created_dir" 2>/dev/null || true
}

# undo_start: stops the daemon if this run started it and removes the
# folders this run created. It touches nothing that was there before.
undo_start() {
	if [ -n "$started_daemon" ]; then
		started_daemon=""
		"$nex" stop >/dev/null 2>&1 || true
		undone="The daemon this script started was stopped."
	fi
	if [ -n "$created_state" ]; then
		# The daemon lets go of its files a moment after it has stopped.
		rm -rf "$created_state" 2>/dev/null || { sleep 1 && rm -rf "$created_state"; } || true
		created_state=""
		undone="The daemon this script started was stopped and the folders it created were removed."
	fi
	if [ -n "$created_empty" ]; then
		# rmdir removes a folder only when it is empty.
		printf '%s\n' "$created_empty" | while IFS= read -r folder; do
			[ -z "$folder" ] || rmdir "$folder" 2>/dev/null || true
		done
		created_empty=""
	fi
}

fail() {
	echo "nex install: $*" >&2
	echo "nex install: nothing was installed." >&2
	exit 1
}

# fail_registration <why>: nex is installed, but the machine is not
# registered. Says so after undoing the start.
fail_registration() {
	undone=""
	undo_start
	echo "nex install: $*" >&2
	echo "nex install: nex is installed at $nex, but this machine was not registered. ${undone:+$undone }Nothing that was on this machine before was changed." >&2
	echo "nex install: do what the message above says, then run the install command again." >&2
	exit 1
}

# start_and_register: `nex start` unless nex already runs, then
# `nex register`.
start_and_register() {
	state_dir="$HOME/.local/share/i7n/nex"
	if "$nex" status >/dev/null 2>&1; then
		echo "nex is already running and is left running."
	else
		[ -d "$state_dir" ] || created_state=$state_dir
		for folder in "$HOME/.config/i7n/nex" "$HOME/.config/i7n" "$HOME/.local/share/i7n"; do
			[ -d "$folder" ] || created_empty="$created_empty$folder
"
		done
		"$nex" start || fail_registration "nex did not start."
		started_daemon=1
	fi
	"$nex" register --workspace "$workspace" --token "$token" || fail_registration "the registration failed."
	started_daemon=""
	created_state=""
	created_empty=""
}

# fetch <url> <file>: https only, unless the address is this machine.
fetch() {
	case "$1" in
	https://*) curl -fsSL --proto '=https' --proto-redir '=https' --retry 2 -o "$2" "$1" ;;
	*) curl -fsSL --proto '=http' --proto-redir '=http' -o "$2" "$1" ;;
	esac
}

sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d' ' -f1
	else
		shasum -a 256 "$1" | cut -d' ' -f1
	fi
}

main() {
	trap cleanup EXIT
	trap 'exit 1' INT TERM HUP

	# No message repeats an argument: one of them is the token.
	while [ $# -gt 0 ]; do
		case "$1" in
		--workspace | --token)
			[ $# -ge 2 ] || fail "$1 needs a value. Copy the install command again from the Workspace in the console."
			if [ "$1" = --workspace ]; then workspace=$2; else token=$2; fi
			shift 2
			;;
		--workspace=*)
			workspace=${1#--workspace=}
			shift
			;;
		--token=*)
			token=${1#--token=}
			shift
			;;
		*) fail "an argument is not understood. The install command of a Workspace ends in: sh -s -- --workspace <workspace id> --token <token>" ;;
		esac
	done
	if [ -n "$workspace$token" ]; then
		if [ -z "$workspace" ] || [ -z "$token" ]; then
			fail "--workspace and --token are needed together. Copy the install command again from the Workspace in the console."
		fi
		if ! printf '%s' "$workspace" | grep -Eq '^[a-z]{7}$'; then
			fail "a Workspace id is 7 lowercase letters. Copy the install command again from the Workspace in the console."
		fi
	fi

	if [ -n "${NEX_INSTALL_BASE_URL:-}" ]; then
		base=${NEX_INSTALL_BASE_URL%/}
		# What stands before an @ is a user name, and the host comes after it.
		authority=${base#*://}
		case "${authority%%[/?#]*}" in
		*@*) fail "NEX_INSTALL_BASE_URL must not hold a user name or a password." ;;
		esac
		case "$base" in
		https://* | http://localhost | http://localhost[:/]* | http://127.0.0.1 | http://127.0.0.1[:/]*) ;;
		*) fail "NEX_INSTALL_BASE_URL must start with https://; http:// is accepted only for localhost and 127.0.0.1." ;;
		esac
		MANIFEST_URL="$base/version.json"
		DOWNLOAD_URL="$base/releases/download"
	fi

	case "$(uname -s)" in
	Linux) os=linux ;;
	Darwin) os=darwin ;;
	*) fail "$(uname -s) is not supported. nex runs on Linux and macOS." ;;
	esac
	case "$(uname -m)" in
	x86_64 | amd64) arch=amd64 ;;
	aarch64 | arm64) arch=arm64 ;;
	*) fail "the processor $(uname -m) is not supported. nex runs on amd64 and arm64." ;;
	esac
	platform="$os-$arch"

	command -v curl >/dev/null 2>&1 || fail "curl is needed and was not found. Install curl and run this again."
	if ! command -v sha256sum >/dev/null 2>&1 && ! command -v shasum >/dev/null 2>&1; then
		fail "sha256sum or shasum is needed to check the download and neither was found."
	fi
	[ -n "${HOME:-}" ] || fail "HOME is not set, so there is no home folder to install into."
	dir=${NEX_INSTALL_DIR:-$HOME/.local/bin}

	tmp=$(mktemp -d) || fail "could not create a temporary folder."

	fetch "$MANIFEST_URL" "$tmp/version.json" ||
		fail "could not read the release manifest at $MANIFEST_URL. Check the connection and run this again."
	manifest=$(tr -d '\n\r\t ' <"$tmp/version.json")
	version=$(printf '%s' "$manifest" | sed -n 's/.*"version":"\([^"]*\)".*/\1/p')
	want=$(printf '%s' "$manifest" | sed -n 's/.*"'"$platform"'":"\([^"]*\)".*/\1/p')
	if ! printf '%s' "$version" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+-i[0-9]{3}$'; then
		fail "the release manifest at $MANIFEST_URL names no valid version."
	fi
	if ! printf '%s' "$want" | grep -Eq '^[0-9a-f]{64}$'; then
		fail "the release manifest has no checksum for $platform in $version."
	fi

	url="$DOWNLOAD_URL/$version/nex-$platform"
	fetch "$url" "$tmp/nex" || fail "could not download $url. Check the connection and run this again."
	got=$(sha256_of "$tmp/nex")
	if [ "$got" != "$want" ]; then
		fail "the download of nex $version for $platform does not match the release manifest (SHA-256 $got, expected $want). It was deleted."
	fi

	if [ ! -d "$dir" ]; then
		mkdir -p "$dir" || fail "could not create $dir."
		created_dir=$dir
	fi
	target_tmp="$dir/.nex-install.$$"
	if ! { cp "$tmp/nex" "$target_tmp" && chmod 755 "$target_tmp" && mv -f "$target_tmp" "$dir/nex"; }; then
		fail "could not write $dir/nex."
	fi
	target_tmp=""
	created_dir=""

	echo "nex $version is installed at $dir/nex."
	if [ -n "$workspace" ]; then
		nex="$dir/nex"
		start_and_register
	fi
	case ":$PATH:" in
	*":$dir:"*) ;;
	*) echo "Add $dir to your PATH to run it as nex." ;;
	esac
}

main "$@"

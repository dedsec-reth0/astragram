#!/bin/bash
# with-signing-keychain.sh <command…> — runs a build with the fake signing keychain (temp.keychain, made by
# build-system/Make/ImportCertificates.py) unlocked and in the search list, and takes it out of the list afterwards.
# Left in the list, it locks on a restart and macOS then asks for its password, which no account password opens.
K="$HOME/Library/Keychains/temp.keychain-db"
others() { security list-keychains -d user | sed -E 's/^ *"(.*)"$/\1/' | grep -vF "$K"; }
set_list() { local a=(); while IFS= read -r l; do [ -n "$l" ] && a+=("$l"); done; security list-keychains -d user -s "${a[@]}"; }
cleanup() { others | set_list; security lock-keychain "$K" 2>/dev/null; }
trap cleanup EXIT
trap 'exit 130' INT TERM
security unlock-keychain -p secret "$K" || exit 1
{ echo "$K"; others; } | set_list
"$@"

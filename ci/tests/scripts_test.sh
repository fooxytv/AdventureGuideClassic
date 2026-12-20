#!/usr/bin/env bash

# Exercises the packaging scripts in throwaway copies of a project, so TOC
# discovery, version stamping and the zip layout are checked without a game,
# a .env of anyone's or the real tree.
#
#   bash ci/tests/scripts_test.sh
#
# Each case builds a fixture: a temp directory holding copies of the scripts
# under test in ci/scripts/ (cp -p, because deploy.sh executes package.sh
# directly, so the mode bits matter) plus whatever TOCs and files the case
# needs. Nothing is written outside those directories, and they are removed on
# exit.

set -u

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
scripts="$repo/ci/scripts"

checks=0
failed=0
fixtures=()

cleanup() {
    local d
    for d in "${fixtures[@]}"; do
        rm -rf "$d"
    done
}
trap cleanup EXIT

# check <description> <command...>
check() {
    local description=$1
    shift
    checks=$((checks + 1))
    if "$@"; then
        echo "ok - $description"
    else
        failed=$((failed + 1))
        echo "not ok - $description"
    fi
}

# fixture <script...>: sets $fx to a new temp dir with those scripts copied in.
fixture() {
    fx=$(mktemp -d)
    fixtures+=("$fx")
    mkdir -p "$fx/ci/scripts"
    local s
    for s in "$@"; do
        cp -p "$scripts/$s" "$fx/ci/scripts/$s"
    done
}

# toc <path> <title> <version>
toc() {
    mkdir -p "$(dirname "$1")"
    printf '## Interface: 11509\n## Title: %s\n## Version: %s\n' "$2" "$3" > "$1"
}

contains() { [[ "$1" == *"$2"* ]]; }
absent() { [[ ! -e "$1" ]]; }
equals() { [[ "$1" == "$2" ]]; }

# 1. A TOC in a subfolder only: package.sh must not take it for the addon's.
fixture package.sh
toc "$fx/modules/Sub/Sub_Mainline.toc" Sub 9.9.9
out=$(cd "$fx" && bash ci/scripts/package.sh 2>&1); status=$?
check "package.sh ignores a TOC in a subfolder" \
    eval '[[ $status -ne 0 ]] && contains "$out" "Could not find a .toc" && absent "$fx/ci/dist/Sub-9.9.9.zip"'

# 2. A root TOC as well: that one names the zip.
fixture package.sh
toc "$fx/modules/Sub/Sub_Mainline.toc" Sub 9.9.9
toc "$fx/Root.toc" Root 1.2.3
out=$(cd "$fx" && bash ci/scripts/package.sh 2>&1); status=$?
zips=$(cd "$fx/ci/dist" 2>/dev/null && ls)
check "package.sh names the zip from the root TOC" \
    eval '[[ $status -eq 0 ]] && equals "$zips" "Root-1.2.3.zip"'

# 3. deploy.sh with only a subfolder TOC: refuses, deploys nothing.
fixture deploy.sh package.sh
toc "$fx/modules/Sub/Sub_Mainline.toc" Sub 9.9.9
printf 'wow_addons_dir_forever=%s/AddOns\n' "$fx" > "$fx/.env"
out=$(cd "$fx" && bash ci/scripts/deploy.sh forever 2>&1); status=$?
check "deploy.sh ignores a TOC in a subfolder" \
    eval '[[ $status -ne 0 ]] && contains "$out" "No .toc file found" && absent "$fx/AddOns"'

# 4. modules/ is a separate addon: it never ships inside the main folder.
fixture package.sh
toc "$fx/Root.toc" Root 1.2.3
mkdir -p "$fx/modules/Sub"
echo "-- sub" > "$fx/modules/Sub/x.lua"
out=$(cd "$fx" && bash ci/scripts/package.sh 2>&1); status=$?
in_zip=$(unzip -Z1 "$fx/ci/dist/Root-1.2.3.zip" 2>/dev/null | grep -c '^modules/')
check "package.sh leaves modules/ out of the zip" \
    eval '[[ $status -eq 0 ]] && equals "$in_zip" 0'

echo "$checks checks, $failed failed"
[[ $failed -eq 0 ]]

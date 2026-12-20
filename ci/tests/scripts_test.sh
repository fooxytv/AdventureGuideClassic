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

# The cases below share a fixture shaped like this repository: a root
# AdventureGuideClassic.toc, and modules/GroupFinder holding our TOC and files
# next to upstream's (LFGModern.toc, Main.xml, ...), which must neither be
# stamped nor shipped. A throwaway git repo on branch test/x, everything
# committed, because the version scripts read the sha and branch.
agc_fixture() {
    fixture package.sh repackage.sh version.sh deploy-branch.sh deploy.sh
    toc "$fx/AdventureGuideClassic.toc" AdventureGuideClassic 1.2.3
    local m="$fx/modules/GroupFinder"
    toc "$m/AdventureGuideClassic_GroupFinder_Mainline.toc" "Adventure Guide: Group Finder" 0.0.0
    toc "$m/LFGModern.toc" LFGModern 0.1.0
    mkdir -p "$m/agc" "$m/ci/tests"
    echo '<Ui/>' > "$m/GroupFinder.xml"
    echo '<Ui/>' > "$m/Main.xml"
    echo '-- guard' > "$m/agc/Guard.lua"
    echo 'readme' > "$m/README.md"
    echo 'sync' > "$m/SYNC.md"
    echo 'std = "lua51"' > "$m/.luacheckrc"
    echo '-- test' > "$m/ci/tests/t.lua"
    printf 'ci/dist/\nci/temp/\n.env\n' > "$fx/.gitignore"
    git -C "$fx" init -q -b test/x
    git -C "$fx" add -A
    git -C "$fx" -c user.name=test -c user.email=test@example.invalid commit -q -m fixture
    sha=$(git -C "$fx" rev-parse --short HEAD)
}

toc_version() { tr -d '\r' < "$1" | sed -n 's/^## Version: //p'; }
zip_version() { unzip -p "$1" "$2" | tr -d '\r' | sed -n 's/^## Version: //p'; }
gf=modules/GroupFinder
gf_toc=AdventureGuideClassic_GroupFinder_Mainline.toc

# 5. version.sh stamps our module TOC with the root's version, not upstream's.
agc_fixture
(cd "$fx" && bash ci/scripts/version.sh none alpha >/dev/null 2>&1); status=$?
root_v=$(toc_version "$fx/AdventureGuideClassic.toc")
module_v=$(toc_version "$fx/$gf/$gf_toc")
upstream_v=$(toc_version "$fx/$gf/LFGModern.toc")
check "version.sh stamps the module TOC too, and leaves LFGModern.toc alone" \
    eval '[[ $status -eq 0 ]] && equals "$root_v" "1.2.3-alpha.$sha" && equals "$module_v" "1.2.3-alpha.$sha" && equals "$upstream_v" 0.1.0'

# 6. The zip holds two addon folders, and the module one only what the game loads.
agc_fixture
(cd "$fx" && bash ci/scripts/package.sh && bash ci/scripts/repackage.sh) >/dev/null 2>&1; status=$?
zip="$fx/ci/dist/AdventureGuideClassic-1.2.3.zip"
listing=$(unzip -Z1 "$zip" 2>/dev/null)
folders=$(printf '%s\n' "$listing" | cut -d/ -f1 | sort -u | tr '\n' ' ')
has() { printf '%s\n' "$listing" | grep -qx "$1"; }
lacks() { ! printf '%s\n' "$listing" | grep -qE "$1"; }
check "repackage.sh zips AdventureGuideClassic and AdventureGuideClassic_GroupFinder" \
    eval '[[ $status -eq 0 ]] && equals "$folders" "AdventureGuideClassic AdventureGuideClassic_GroupFinder "'
check "the module folder ships its TOC, load list and code, and nothing else of ours" \
    eval 'has "AdventureGuideClassic_GroupFinder/$gf_toc" && has AdventureGuideClassic_GroupFinder/GroupFinder.xml && has AdventureGuideClassic_GroupFinder/agc/Guard.lua \
        && lacks "^AdventureGuideClassic_GroupFinder/(LFGModern\.toc|Main\.xml|README\.md|SYNC\.md|\.luacheckrc|ci/)" \
        && lacks "^AdventureGuideClassic/modules/"'

# 7. deploy-branch.sh stamps the module TOC with the branch, then restores it.
agc_fixture
(cd "$fx" && bash ci/scripts/deploy-branch.sh) >/dev/null 2>&1; status=$?
zip="$fx/ci/dist/AdventureGuideClassic-1.2.3-test-x.$sha.zip"
stamped=$(zip_version "$zip" "AdventureGuideClassic_GroupFinder/$gf_toc" 2>/dev/null)
dirty=$(git -C "$fx" status --porcelain)
check "deploy-branch.sh stamps the module TOC and restores every TOC after" \
    eval '[[ $status -eq 0 ]] && [[ "$stamped" == 1.2.3-test-x.* ]] && equals "$dirty" ""'

# 8. deploy.sh unpacks both folders side by side into the AddOns folder.
agc_fixture
printf 'wow_addons_dir_forever=%s/AddOns\n' "$fx" > "$fx/.env"
(cd "$fx" && bash ci/scripts/deploy.sh forever) >/dev/null 2>&1; status=$?
check "deploy.sh installs both addon folders into AddOns" \
    eval '[[ $status -eq 0 ]] && [[ -f "$fx/AddOns/AdventureGuideClassic/AdventureGuideClassic.toc" ]] \
        && [[ -f "$fx/AddOns/AdventureGuideClassic_GroupFinder/$gf_toc" ]] \
        && absent "$fx/AddOns/AdventureGuideClassic/AdventureGuideClassic"'

echo "$checks checks, $failed failed"
[[ $failed -eq 0 ]]

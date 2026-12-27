#!/bin/bash

# Exit immediately if a command exits with a non-zero status
set -e

# Define paths
dist_dir="./ci/dist"
temp_dir="./ci/temp"
addon_name="AdventureGuideClassic"
# The Group Finder module ships as a second addon folder in the same zip.
module_src="./modules/GroupFinder"
module_name="AdventureGuideClassic_GroupFinder"
# What of the module does not ship. A deny list, mirrored in
# install-adventure-guide.sh and Install-AdventureGuide.ps1; change all three
# together. Its tests and notes, and upstream's own TOC and load list, which our
# TOCs do not use.
module_exclude="ci .luacheckrc README.md SYNC.md LFGModern.toc Main.xml"
existing_zip=$(find "$dist_dir" -type f -name "*.zip" | head -n 1)

if [ -z "$existing_zip" ]; then
    echo -e "\033[31mError: No ZIP file found in $dist_dir.\033[0m"
    exit 1
fi

base_name=$(basename "$existing_zip" .zip)
version_build=$(echo "$base_name" | sed "s/^$addon_name-//")

if [ -z "$version_build" ]; then
    echo -e "\033[31mError: Could not extract version and build number from the ZIP file name.\033[0m"
    exit 1
fi

echo "Setting up temporary directory..."
rm -rf "$temp_dir"
mkdir -p "$temp_dir/$addon_name"

echo "Extracting $existing_zip to $temp_dir/$addon_name..."
unzip -q "$existing_zip" -d "$temp_dir/$addon_name"

folders=("$addon_name")
if [ -d "$module_src" ]; then
    echo "Adding $module_src as $module_name..."
    cp -R "$module_src" "$temp_dir/$module_name"
    for item in $module_exclude; do
        rm -rf "${temp_dir:?}/$module_name/$item"
    done
    folders+=("$module_name")
fi

# Remove the original zip so we can write the repackaged contents back under the same name
rm -f "$existing_zip"

output_zip="$(pwd)/$dist_dir/${addon_name}-${version_build}.zip"
echo "Creating new ZIP file: $output_zip"
cd "$temp_dir"
zip -r "$output_zip" "${folders[@]}"
cd - > /dev/null

echo "Cleaning up temporary files..."
rm -rf "$temp_dir"

if [ -f "$output_zip" ]; then
    echo -e "\033[32mSuccessfully created new ZIP file: $output_zip\033[0m"
else
    echo -e "\033[31mError: Failed to create new ZIP file.\033[0m"
    exit 1
fi
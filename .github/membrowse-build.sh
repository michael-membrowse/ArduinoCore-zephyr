#!/usr/bin/env bash
# Builds the loader of one board for MemBrowse: membrowse-build.sh <arduino_board>
#
# The history import checks out older commits, which do not have this file, and
# cleans the checkout before each build. So setup_cmd in membrowse-targets.json
# copies this script, the venv and the bootloader images to $HOME.
set -eo pipefail

board=$1

ln -sfn "$HOME/zephyr-venv" venv
source venv/bin/activate
unzip -oq "$HOME/membrowse-dl/bootloaders.zip" 'firmwares/*/bootloader.*'

# Move Zephyr and the modules to the revisions in this commit's west.yml. Where it
# names a branch, use the branch as it was at the time of the commit: the core and
# Arduino's Zephyr branch change together. west.yml is edited only for the update.
date=$(git log -1 --format=%cI)
for project in zephyr cannectivity; do
  read -r revision url path <<< "$(west list -f '{revision} {url} {abspath}' "$project")"
  if git ls-remote --exit-code --heads "$url" "refs/heads/$revision" > /dev/null; then
    git -C "$path" fetch -q --filter=tree:0 "$url" "refs/heads/$revision"
    pinned=$(git -C "$path" rev-list -1 --before="$date" FETCH_HEAD)
    echo "$project: $revision at $date is $pinned"
    sed -i "s|^\( *revision: \)$revision\$|\1$pinned|" west.yml
  fi
done
west update --fetch smart -o=--filter=tree:0
git checkout -q -- west.yml

# Blobs belong to a module revision. Some hal_nxp blobs no Arduino board uses are
# gone upstream, so a failed HAL fetch is only a warning; a blob the build does
# need still fails the build.
west blobs --auto-accept fetch arduino-api
hals=$(sed -n "s/^$board\.build\.zephyr_hals=//p" boards.txt)
if [ -n "$hals" ]; then
  # shellcheck disable=SC2086
  west blobs --auto-accept fetch $hals || echo "::warning::could not fetch every blob of: $hals"
fi

./extra/build.sh "$board"

# Before sysbuild, the loader was built in build/<variant> instead of
# build/<variant>/loader. Show it at the current path.
for dir in build/*/; do
  if [ ! -e "$dir/loader/zephyr" ] && [ -e "$dir/zephyr/zephyr.elf" ]; then
    mkdir -p "$dir/loader"
    ln -s ../zephyr "$dir/loader/zephyr"
  fi
done

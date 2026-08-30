#!/usr/bin/env bash
# Dev-install the android-mirror plugin into the live Omarchy shell.
#
# Tries a symlink first (fast iteration — edits under this repo take effect
# immediately). omarchy-plugin-validate's symlink check inspects files INSIDE
# the plugin folder, not the folder itself, so a symlinked plugin root is
# expected to pass; this script still verifies it and falls back to a copy
# if that assumption ever breaks.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
PLUGIN_SRC="$(dirname -- "$SCRIPT_DIR")"
PLUGIN_ID="io.github.rektyrowdyy.android-mirror"
PLUGIN_DEST="$HOME/.config/omarchy/plugins/$PLUGIN_ID"

if [[ -e "$PLUGIN_DEST" || -L "$PLUGIN_DEST" ]]; then
  echo "Removing existing $PLUGIN_DEST"
  rm -rf -- "$PLUGIN_DEST"
fi

mkdir -p "$(dirname -- "$PLUGIN_DEST")"
ln -s "$PLUGIN_SRC" "$PLUGIN_DEST"

if omarchy-plugin-validate "$PLUGIN_DEST"; then
  echo "Symlinked and validated: $PLUGIN_DEST -> $PLUGIN_SRC"
else
  echo "Symlinked plugin failed validation; falling back to a copy." >&2
  rm -f -- "$PLUGIN_DEST"
  cp -r "$PLUGIN_SRC" "$PLUGIN_DEST"
  # A copy needs re-syncing by hand after edits; the symlink case does not.
  echo "Copied (not symlinked) to: $PLUGIN_DEST — re-run this script after edits."
fi

omarchy-shell shell rescanPlugins
echo "Rescanned plugins. Enable with:"
echo "  omarchy plugin enable $PLUGIN_ID --section right"

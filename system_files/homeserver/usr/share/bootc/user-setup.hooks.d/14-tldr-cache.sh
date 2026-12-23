#!/usr/bin/env bash
set -euo pipefail

# Seeds tealdeer's page cache from the copy baked into the image, so `tldr` works offline on first boot.
# A cache the user already has (e.g. from `tldr --update`) is left alone.
SEED_DIR="/usr/share/tealdeer/tldr-pages"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/tealdeer"

# pages.en, not tldr-pages: a failed `tldr --update` leaves an empty tldr-pages directory behind
if [[ ! -d "$SEED_DIR/pages.en" || -d "$CACHE_DIR/tldr-pages/pages.en" ]]; then
    exit 0
fi

mkdir -p "$CACHE_DIR"
tmp="$(mktemp -d "$CACHE_DIR/.tldr-pages.XXXXXX")"
# Plain cp, not -a: files under /usr carry the epoch as mtime, which tealdeer would report as a decades-old cache
cp -r "$SEED_DIR/." "$tmp/"
rm -rf "$CACHE_DIR/tldr-pages"
mv "$tmp" "$CACHE_DIR/tldr-pages"

echo "Seeded tldr pages for $(whoami)"

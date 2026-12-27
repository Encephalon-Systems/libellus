#!/bin/sh
# Lector draws documents made to be hard, each within ten seconds: nested
# absurdly deep, or full of things that never end. Such files once
# overflowed its stack or hung it. Needs no display.  lector/check.sh, after gprbuild.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
deep() { head -c "$2" /dev/zero | tr '\0' "$1"; }
{ deep '>' 100000; echo ' deep'; } > "$work/quotes.md"
{ i=0; while [ $i -lt 2000 ]; do printf -- '- '; i=$((i + 1)); done; echo deep; } > "$work/lists.md"
{ i=0; while [ $i -lt 2000 ]; do printf '*a **a '; i=$((i + 1)); done; deep '*' 6000; echo; } > "$work/emphasis.md"
{ deep '[' 20000; echo; } > "$work/brackets.md"
many() { i=0; while [ $i -lt 1000 ]; do printf '%s' "$1$1$1$1$1$1$1$1$1$1$1$1$1$1$1$1$1$1$1$1"; i=$((i + 1)); done; }
long() { printf 'x '; block=$(many "$1"); printf '%s%s%s%s\n' "$block" "$block" "$block" "$block"; }
long '<!-- a ' > "$work/comments.md"          # 80,000 that never end, in one paragraph
long '<? a ' > "$work/instructions.md"
long '<![CDATA[ a ' > "$work/cdata.md"
long '<!A a ' > "$work/declarations.md"
# The files: a folder opened, one closed, a document opened from the tree,
# a click, a file that cannot be read, a folder with nothing to show.
mkdir -p "$work/tree/guide/advanced" "$work/tree/empty" "$work/tree/.hidden"
printf '# Deep\n' > "$work/tree/guide/advanced/deep.md"
printf '# Read me\n' > "$work/tree/README.md"
printf '# Hidden\n' > "$work/tree/.hidden/h.md"
printf '# Locked\n' > "$work/tree/locked.md"
chmod 000 "$work/tree/locked.md"
for keys in "home down down right down right down enter" "home down down right down left left" \
            "click:60,151 click:60,180" "home down down down down enter" "end up up up enter tab pgdn ctrl+b"; do
    timeout 10 bin/lector "$work/tree" --shot "$work/tree.ppm" 1100 420 --keys "$keys" \
        || { echo "FAIL files: $keys" >&2; exit 1; }
done
timeout 10 bin/lector "$work/tree/guide/advanced/deep.md" --shot "$work/tree.ppm" --keys "tab home enter home enter" \
    || { echo "FAIL files: going up" >&2; exit 1; }
timeout 10 bin/lector "$work/tree/empty" --shot "$work/tree.ppm" || { echo "FAIL files: empty" >&2; exit 1; }
chmod 600 "$work/tree/locked.md"
echo "ok   files"

for f in quotes lists emphasis brackets comments instructions cdata declarations; do
    timeout 10 bin/lector "$work/$f.md" --shot "$work/$f.ppm" 900 700 || { echo "FAIL $f" >&2; exit 1; }
    test -s "$work/$f.ppm" && echo "ok   $f"
done

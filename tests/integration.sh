#!/usr/bin/env bash
set -euo pipefail

tool=$(realpath "$(dirname "$0")/../wt-dedupe")
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
export HOME="$scratch/home"
export XDG_CACHE_HOME="$scratch/cache"
mkdir -p "$HOME" "$scratch/main"
main="$scratch/main"
new="$scratch/new"
git -C "$main" init -q -b main
git -C "$main" config user.name Test
git -C "$main" config user.email test@example.invalid

mkdir -p "$main/archive"
for file in 'same file.bin' changed.bin archive/skip.bin replaced.bin; do
    head -c 16384 /dev/urandom > "$main/$file"
done
printf 'small\n' > "$main/small"
git -C "$main" add .
git -C "$main" commit -qm fixture
git -C "$main" worktree add -q --detach "$new"
head -c 16384 /dev/urandom > "$new/changed.bin"
cp "$new/changed.bin" "$scratch/expected.bin"
mv "$main/replaced.bin" "$scratch/outside.bin"
ln -s "$scratch/outside.bin" "$main/replaced.bin"
git -C "$main" config --add wt-dedupe.exclude archive
git -C "$main" config --add wt-dedupe.exclude '*.tmp'

report=$("$tool" --run "$new")
[[ "$report" == *"2 files tried, 16384 bytes shared, 1 differed or failed"* ]]
cmp "$new/same file.bin" "$main/same file.bin"
cmp "$new/changed.bin" "$scratch/expected.bin"
filefrag -s -v "$new/same file.bin" | grep -Eq '(^|[ ,])shared([ ,]|$)'
if filefrag -s -v "$new/archive/skip.bin" | grep -Eq '(^|[ ,])shared([ ,]|$)'; then
    echo 'excluded file shares an extent' >&2
    exit 1
fi

git -C "$main" config --add wt-dedupe.exclude "$new"
[[ "$("$tool" --run "$new")" == "skip: excluded checkout" ]]

# Use Git's config hook when available, and exercise the file hook on older Git.
if git hook list post-checkout >/dev/null 2>&1; then
    git -C "$main" config hook.wt-dedupe.event post-checkout
    git -C "$main" config hook.wt-dedupe.command "\"$tool\""
else
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$tool" > "$main/.git/hooks/post-checkout"
    chmod +x "$main/.git/hooks/post-checkout"
fi
git -C "$main" worktree add -q --detach "$scratch/background"
log="$XDG_CACHE_HOME/wt-dedupe/log"
for _ in {1..100}; do
    if [[ -f "$log" ]] && grep -q '2 files tried, 32768 bytes shared, 0 differed' "$log"; then
        filefrag -s -v "$scratch/background/same file.bin" | grep -Eq '(^|[ ,])shared([ ,]|$)'
        printf 'worktree dedupe passed on %s\n' "$(findmnt -no FSTYPE -T "$scratch")"
        exit 0
    fi
    sleep 0.1
done
if [[ -f "$log" ]]; then
    cat "$log" >&2
fi
echo 'checkout hook did not complete successfully' >&2
exit 1

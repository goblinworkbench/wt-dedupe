# wt-dedupe

Git worktrees share the object database, but each checkout normally stores its own
file data. `wt-dedupe` asks Linux to share identical extents between tracked files
at the same paths in a linked worktree and the main checkout. This can save disk
space when many worktrees contain the same large files. The kernel compares bytes
before sharing extents. Later writes use copy-on-write.

## Install and run

Requires Linux with Python 3.9+, Git 2.36+, and XFS with reflink enabled or btrfs.
Both checkouts must be on the same filesystem. No elevated privileges are needed.

```sh
install -Dm755 wt-dedupe "$HOME/.local/bin/wt-dedupe"
# Run outside the wt-dedupe source repo, in the repo you want to dedupe.
wt-dedupe --run ../topic-worktree
```

Put `$HOME/.local/bin` on your `PATH`, or use the full path. The foreground run
works on existing worktrees. With a bare main repo, provide a second checkout
as the source: `wt-dedupe --run ../topic-worktree ../source-worktree`.

## Run automatically for new worktrees

On Git 2.54+, register a repository-local hook from the repo whose worktrees you
want to dedupe. This works alongside existing hooks.

```sh
git config --local hook.wt-dedupe.event post-checkout
git config --local hook.wt-dedupe.command "\"$HOME/.local/bin/wt-dedupe\""
git hook list post-checkout
```

On older Git, add the following to the active executable `post-checkout` hook,
retaining any existing hook logic. The default location is
`$(git rev-parse --git-path hooks)/post-checkout`.

```sh
"$HOME/.local/bin/wt-dedupe" "$@"
```

On a worktree-add checkout, the hook starts a background job with `nice` and
`ionice`. Find its output in `${XDG_CACHE_HOME:-$HOME/.cache}/wt-dedupe/log`.
Remove the config hook with `git config --local --remove-section hook.wt-dedupe`,
or remove the invocation from the file hook. Existing shared extents stay
copy-on-write.

## Exclusions

Add one case-sensitive shell glob per config entry. The default list is empty.

```sh
git config --local --add wt-dedupe.exclude 'assets/generated'
git config --local --add wt-dedupe.exclude '*.tmp'
git config --local --add wt-dedupe.exclude '/absolute/path/to/skip'
```

Relative patterns match a full tracked path or one of its parent paths.
Absolute patterns match a resolved checkout root or one of its parents. Use
`'*/name'` alongside `'name'` to match a name both at the root and deeper down.
Quote the patterns when setting them. Here `*` can match slashes.

## Limits and tests

- Compares regular tracked files of equal size and at least 4 KiB. Symlinks,
  symlinked parent directories, submodules and untracked files are skipped.
- Works with native Git worktrees. The automatic hook needs a non-bare main
  checkout and a newly populated linked checkout. Use the foreground command
  after creating a worktree with `--no-checkout`.
- Both checkouts must be trusted. Run on stable directory layouts and as the
  checkout owner. File permissions, filesystem features and alignment can
  prevent sharing. The tool may share an identical prefix before a later
  chunk differs.
- The summary counts bytes the kernel reported as shared, including ranges
  already shared. Actual space recovered depends on old extent references,
  snapshots and filesystem overhead. Reading and comparing files takes I/O,
  and the initial checkout still needs space to write the files.
- Run `TMPDIR=/path/on/reflink/filesystem tests/integration.sh` on XFS or btrfs.
  It checks actual shared extents and the real post-checkout hook.

See the [Git hook documentation](https://git-scm.com/docs/git-hook) and the
[Linux ioctl reference](https://man7.org/linux/man-pages/man2/FIDEDUPERANGE.2const.html).
Released under the MIT License.

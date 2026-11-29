#!/usr/bin/env bash
# fetch-source.sh - shallow checkout of GammaOSNextDistribution-14 plus its Git LFS files,
# on the Linux filesystem of WSL (never under /mnt/<drive>).
#
#   bash fetch-source.sh [REF] [DEST]
#     REF   develop (default, GammaOS 1.5.0 beta), v1.5.0, or a full 40-character commit
#           SHA, e.g. 592b6f2a1c675cc9a22454a7422a9cd2aa7d0c83 ("Version 1.4.4")
#     DEST  default ~/src/gammaos
#
# Re-running after a cut-off download is safe: the git fetch restarts (a git fetch cannot
# resume a half-received pack), and `git lfs pull` skips objects it already has.
# Once the tree holds fork changes, the script refuses to touch it: it never resets a
# gammaos-build branch that already exists or a tree with uncommitted edits.
# The private GammaOS Nano submodules (git@github.com:TheGammaSqueeze/*-nano) are not
# fetched: they are not public, and the tree builds without them.
set -euo pipefail

REF="${1:-develop}"
DEST="${2:-$HOME/src/gammaos}"
URL="https://github.com/TheGammaSqueeze/GammaOSNextDistribution-14.git"

case "$(realpath -m "$DEST")" in
    /mnt/*) echo "refusing: $DEST is on a Windows drive (DrvFs: case-insensitive, slow, no proper symlinks). Use a path under \$HOME." >&2; exit 1 ;;
esac
command -v git-lfs >/dev/null || { echo "git-lfs is missing: run bootstrap-ubuntu.sh first" >&2; exit 1; }

avail_gb=$(df -BG --output=avail "$(dirname "$(realpath -m "$DEST")")" 2>/dev/null | tail -1 | tr -dc 0-9 || echo 0)
if [ "${avail_gb:-0}" -lt 450 ]; then
    echo "warning: only ${avail_gb} GB free; source + LFS + out/ needs about 400-450 GB" >&2
fi

git lfs install --skip-repo
mkdir -p "$DEST"
if [ ! -d "$DEST/.git" ]; then
    git -C "$DEST" init -q
    git -C "$DEST" remote add origin "$URL"
fi

# Pointers only during the checkout; the real LFS files come with `git lfs pull` below.
export GIT_LFS_SKIP_SMUDGE=1
ok=0
for attempt in 1 2 3 4 5; do
    if git -C "$DEST" -c http.version=HTTP/1.1 -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=600 \
        fetch --depth 1 --no-tags --progress origin "$REF"; then
        ok=1; break
    fi
    echo "git fetch failed (attempt $attempt of 5), retrying in 60 s" >&2
    sleep 60
done
[ "$ok" = 1 ] || { echo "git fetch kept failing" >&2; exit 1; }

if git -C "$DEST" rev-parse -q --verify refs/heads/gammaos-build >/dev/null; then
    if [ -n "$(git -C "$DEST" status --porcelain --untracked-files=no 2>/dev/null)" ]; then
        echo "refusing: $DEST has uncommitted changes on gammaos-build. Commit or stash them first." >&2
        exit 1
    fi
    if [ "$(git -C "$DEST" rev-parse gammaos-build)" != "$(git -C "$DEST" rev-parse FETCH_HEAD)" ]; then
        git -C "$DEST" update-ref refs/remotes/origin/fetched-"${REF//\//-}" FETCH_HEAD
        echo "gammaos-build already exists and differs from $REF; not resetting it." >&2
        echo "The fetched commit is saved as origin/fetched-${REF//\//-}. Merge or rebase it yourself." >&2
    fi
    git -C "$DEST" checkout -q gammaos-build
else
    git -C "$DEST" checkout -q -b gammaos-build FETCH_HEAD
fi
echo "Checked out $(git -C "$DEST" rev-parse HEAD) ($REF)"
unset GIT_LFS_SKIP_SMUDGE

# Real files for every LFS pointer of this commit (about 24-25 GB: host clang, rust, JDKs,
# SDK stubs, webview, the GApps seeds, and gammaos/ apps and archives).
ok=0
for attempt in 1 2 3 4 5; do
    if git -C "$DEST" lfs pull; then ok=1; break; fi
    echo "git lfs pull failed (attempt $attempt of 5), retrying in 60 s" >&2
    sleep 60
done
[ "$ok" = 1 ] || { echo "git lfs pull kept failing" >&2; exit 1; }

cd "$DEST"
# `git lfs ls-files` marks a downloaded object with '*' and a pointer-only one with '-'.
missing=$(git lfs ls-files | awk '$2 == "-"' | wc -l)
total=$(git lfs ls-files | wc -l)
echo "LFS objects: $total, still pointers: $missing"
if [ "$missing" -ne 0 ]; then
    git lfs ls-files | awk '$2 == "-" {print $3}' | head -20
    echo "error: some LFS files are still pointers; run 'git lfs pull' again in $DEST" >&2
    exit 1
fi

# The clang Soong uses (clang-r510928 on develop) must be a real binary, not a pointer.
# bin/clang is a small wrapper kept in plain git, so check the real compiler behind it
# (bin/clang.real -> clang-NN, stored in LFS).
clang_ver=$(sed -n 's/.*ClangDefaultVersion *= *"\(clang-r[0-9a-z]*\)".*/\1/p' build/soong/cc/config/global.go | head -1)
clang_dir="prebuilts/clang/host/linux-x86/${clang_ver}/bin"
clang_bin="$clang_dir/clang.real"
[ -e "$clang_bin" ] || clang_bin=$(ls "$clang_dir"/clang-[0-9]* 2>/dev/null | head -1)
if [ -z "$clang_bin" ] || ! file -bL "$clang_bin" 2>/dev/null | grep -q ELF; then
    echo "error: the real clang in $clang_dir is missing or not an ELF binary (LFS files not fetched?)" >&2
    exit 1
fi
echo "Host clang OK: $clang_bin"

echo "GammaOS version in this tree: $(sed -n 's/^GAMMAOS_VERSION := //p' vendor/lineage/build/core/main_version.mk)"
for d in frameworks/base/cmds/gammaos-nano gammaos/emulators/drastic-nano gammaos/emulators/melonds-nano \
         gammaos/emulators/azahar-nano gammaos/emulators/retroarch-nano; do
    if [ -f "$d/Android.bp" ]; then echo "present: $d"; else echo "absent (private submodule or not in this commit): $d"; fi
done
echo "Source ready in $DEST. Next: bash build-gammaos.sh lite   (or full, or both)"

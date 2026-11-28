#!/usr/bin/env bash
# Copyright (C) 2026 Navotpala Tech (Bliss Co-Labs Inc.)
# SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Navotpala-Commercial
#
# Apply retro-style's patches to the projects they change.
#
# Canonical patches live in patches/api-<API>/<project path>/NNNN-*.patch.
# ROM-specific conflict resolutions live beside that set:
#
#   patches/api-<API>-resolutions/<rom>/<project path>/NNNN-*.patch
#
# When a canonical patch fails `git am --3way`, the script walks every matching
# resolution file (same basename) under api-<API>-resolutions/*/ and tries them
# until one applies. Set ROM=<name> (e.g. ROM=blissos) to try that ROM's folder
# first; other ROMs are still tried afterward.
#
# Usage (from anywhere):
#   vendor/retro-style/tools/apply-patches.sh status
#   vendor/retro-style/tools/apply-patches.sh check
#   vendor/retro-style/tools/apply-patches.sh apply
#
# Tip: start a topic branch first so `repo sync` keeps your commits apart from upstream:
#   repo start retro-style frameworks/base packages/apps/Launcher3
#
# Environment: TOP=<tree root> (default: two levels above this repo).
#              API=<level> picks the patch set (default: the only non-resolutions api-* set).
#              ROM=<name> prefers patches/api-<API>-resolutions/<name>/ on conflicts.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
TOP="${TOP:-$(cd "$here/../.." && pwd)}"

api_dirs() {
	local d base
	for d in "$here"/patches/api-*/; do
		[ -d "$d" ] || continue
		base=$(basename "$d")
		case "$base" in
		*-resolutions) continue ;;
		esac
		printf '%s\n' "${d%/}"
	done
}

if [ -n "${API:-}" ]; then
	patches="$here/patches/api-$API"
else
	mapfile -t sets < <(api_dirs)
	if [ "${#sets[@]}" -ne 1 ]; then
		echo "Set API=<level> to pick a patch set: $(api_dirs | xargs -n1 basename | tr '\n' ' ')" >&2
		exit 2
	fi
	patches="${sets[0]}"
fi
API_LEVEL=${patches##*/api-}
resolutions_root="$here/patches/api-${API_LEVEL}-resolutions"

if [ ! -d "$patches" ]; then
	echo "No patch set at $patches (nothing to do for this API)"
	exit 0
fi
cmd="${1:-status}"

say() { printf '%s\n' "$*"; }
run() { say "  \$ $*"; "$@"; }

# Every directory under the canonical patch set that holds .patch files is a project path.
projects() {
	find "$patches" -name '*.patch' -printf '%h\n' | sort -u | sed "s#^$patches/##"
}

# A patch counts as applied when a commit with the same subject is in the project's history.
# git mailinfo reads the subject the way `git am` does (long subjects span two header lines).
subject() { git mailinfo /dev/null /dev/null <"$1" | sed -n 's/^Subject: //p'; }
# No `grep -q`: it stops reading at the first match, git log then dies of SIGPIPE, and pipefail
# turns that into "not applied".
applied() { git -C "$1" log --format=%s -n 500 | grep -Fx -- "$(subject "$2")" >/dev/null; }

# ROM resolution candidates for a canonical patch path, preferred ROM first.
resolution_patches() {
	local project=$1 base=$2 rom_dir d
	[ -d "$resolutions_root" ] || return 0
	if [ -n "${ROM:-}" ] && [ -d "$resolutions_root/$ROM/$project" ]; then
		d="$resolutions_root/$ROM/$project/$base"
		[ -f "$d" ] && printf '%s\n' "$d"
	fi
	for rom_dir in "$resolutions_root"/*/; do
		[ -d "$rom_dir" ] || continue
		[ -n "${ROM:-}" ] && [ "$(basename "$rom_dir")" = "$ROM" ] && continue
		d="$rom_dir$project/$base"
		[ -f "$d" ] && printf '%s\n' "$d"
	done
}

status() {
	local project=$1 dir=$TOP/$1 p base alts
	say "$project:"
	for p in "$patches/$project"/*.patch; do
		base=$(basename "$p")
		alts=$(resolution_patches "$project" "$base" | wc -l)
		if applied "$dir" "$p"; then
			say "  [applied] $base"
		elif [ "$alts" -gt 0 ]; then
			say "  [missing] $base ($alts resolution candidate(s))"
		else
			say "  [missing] $base"
		fi
	done
}

# Try git am on one patch file. On failure, abort the in-progress am and return non-zero.
try_am() {
	local dir=$1 patch=$2 quiet=${3:-}
	if [ -n "$quiet" ]; then
		git -C "$dir" -c user.name=check -c user.email=check@localhost am -q --3way "$patch" 2>/dev/null
	else
		git -C "$dir" am --3way "$patch"
	fi
}

abort_am() {
	local dir=$1
	git -C "$dir" am --abort >/dev/null 2>&1 || true
}

# Apply one canonical patch, falling back through ROM resolutions on conflict.
apply_one() {
	local dir=$1 project=$2 canonical=$3 quiet=${4:-} base alt used
	base=$(basename "$canonical")
	if try_am "$dir" "$canonical" "$quiet"; then
		[ -n "$quiet" ] || say "  applied $base"
		return 0
	fi
	abort_am "$dir"
	while IFS= read -r alt; do
		[ -n "$alt" ] || continue
		used=${alt#"$resolutions_root/"}
		[ -n "$quiet" ] || say "  retry $base via resolutions/$used"
		if try_am "$dir" "$alt" "$quiet"; then
			[ -n "$quiet" ] || say "  applied $base (resolution)"
			return 0
		fi
		abort_am "$dir"
	done < <(resolution_patches "$project" "$base")
	say "  FAILED: $base (canonical + all resolutions)"
	return 1
}

missing_patches() {
	local dir=$1 project=${dir#"$TOP"/} p
	for p in "$patches/$project"/*.patch; do
		applied "$dir" "$p" || printf '%s\n' "$p"
	done
}

# Apply the whole series to a temporary worktree at the project's HEAD, then remove it.
check() {
	local project=$1 dir=$TOP/$1 wt p
	wt=$(mktemp -d)
	say "$project: checking in a throwaway worktree"
	run git -C "$dir" worktree add -q --detach "$wt" HEAD
	for p in $(missing_patches "$dir"); do
		if ! apply_one "$wt" "$project" "$p" quiet; then
			say "  FAILED: see conflict for $(basename "$p") (worktree kept at $wt)"
			abort_am "$wt"
			return 1
		fi
	done
	say "  OK: every missing patch applies"
	git -C "$dir" worktree remove --force "$wt"
}

apply() {
	local project=$1 dir=$TOP/$1 list p
	list=$(missing_patches "$dir")
	if [ -z "$list" ]; then
		say "$project: already has every patch"
		return
	fi
	if [ -n "$(git -C "$dir" status --porcelain --untracked-files=no)" ]; then
		say "$project: has uncommitted changes; commit or stash them first"
		return 1
	fi
	say "$project: applying $(printf '%s\n' "$list" | wc -l) patch(es)"
	for p in $list; do
		apply_one "$dir" "$project" "$p" || return 1
	done
}

case "$cmd" in
status | check | apply) ;;
*)
	say "usage: $0 status|check|apply"
	exit 2
	;;
esac

rc=0
for project in $(projects); do
	if [ ! -d "$TOP/$project/.git" ] && [ ! -f "$TOP/$project/.git" ]; then
		say "$project: not found under $TOP (set TOP=<tree root>)"
		rc=1
		continue
	fi
	"$cmd" "$project" || rc=1
done
exit $rc

#!/bin/bash
#******************************************************************************
# ZYNTHIAN PROJECT: Set Last Stable Tag
#
# + Set all repositories in the last stable tag.
#
# Copyright (C) 2026 Fernando Moyano <jofemodo@zynthian.org>
#
#******************************************************************************
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License as
# published by the Free Software Foundation; either version 2 of
# the License, or any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
# GNU General Public License for more details.
#
# For a full copy of the GNU General Public License see the LICENSE.txt file.
# ****************************************************************************

#------------------------------------------------------------------------------
# Move the repositories to the last stable tag-release ($ZYNTHIAN_STABLE_BRANCH-*).
#
#  + Only repositories on a tag-release branch ($ZYNTHIAN_STABLE_BRANCH-*) are moved.
#    With --from-staging, those on the stable (staging) branch ($ZYNTHIAN_STABLE_BRANCH)
#    are moved too: only the one-off migration (migrate_to_stable_tag.sh) does that,
#    so a user who chooses the staging branch afterwards is left on it.
#    Repositories on any other branch (testing, feature branches) are left alone.
#  + Every repository is processed, even if one fails, so a failure can't leave
#    the system half-migrated without saying so. Exit code is 1 if any failed.
#------------------------------------------------------------------------------

if [ -z "${ZYNTHIAN_STABLE_BRANCH:-}" ]; then
	source "${ZYNTHIAN_SYS_DIR:-/zynthian/zynthian-sys}/scripts/zynthian_envars_extended.sh" > /dev/null
fi
zynthian_dir="${ZYNTHIAN_DIR:-/zynthian}"
from_staging=0
if [[ "${1:-}" == "--from-staging" ]]; then
	from_staging=1
fi
stable_branch="$ZYNTHIAN_STABLE_BRANCH"

errors=0
for repo_dir in 'zynthian-sys' 'zyncoder' 'zynthian-ui' 'zynthian-help' 'zynthian-webconf' 'zynthian-data' ; do
	repo="$zynthian_dir/$repo_dir"
	if [ ! -d "$repo/.git" ]; then
		echo "Repository '$repo_dir' not found. Skipping."
		continue
	fi
	echo "Checking '$repo_dir' for stable tag-releases ..."

	branch=$(git -C "$repo" branch --show-current)
	echo -e "\tcurrent branch: ${branch:-(detached HEAD)}"
	if [[ "$branch" != "$stable_branch"-* && ( $from_staging -eq 0 || "$branch" != "$stable_branch" ) ]]; then
		echo -e "\tnot on a stable tag-release branch. Skipping."
		continue
	fi

	if ! git -C "$repo" fetch --quiet --force --prune --prune-tags --tags origin; then
		echo -e "\tERROR: can't fetch tag-releases for '$repo_dir'."
		errors=$((errors + 1))
		continue
	fi
	# Version sort: "-2610.10" comes after "-2610.9"
	last_stag=$(git -C "$repo" tag -l "$stable_branch-*" | sort -V | tail -n 1)
	if [ -z "$last_stag" ]; then
		echo -e "\tno tag-releases. Skipping."
		continue
	fi
	echo -e "\tlast tag-release: $last_stag"

	# Already there? (same branch name and same commit as the tag)
	if [[ "$branch" == "$last_stag" && "$(git -C "$repo" rev-parse HEAD)" == "$(git -C "$repo" rev-parse "refs/tags/$last_stag^{commit}")" ]]; then
		continue
	fi

	echo -e "\tMoving '$repo_dir' to tag-release '$last_stag' ..."
	# -f: discard local changes and overwrite untracked files in the way
	# -B: create the branch at the tag, or reset it there if it already exists
	if git -C "$repo" checkout --quiet -f -B "$last_stag" "refs/tags/$last_stag"; then
		if [[ "$branch" != "$last_stag" ]]; then
			git -C "$repo" branch --quiet -D "$branch" 2> /dev/null || true
		fi
	else
		echo -e "\tERROR: can't move '$repo_dir' to tag-release '$last_stag'."
		errors=$((errors + 1))
	fi
done

if [[ $errors -gt 0 ]]; then
	echo "ERROR: $errors repositories could not be moved to the last stable tag-release."
	exit 1
fi
exit 0

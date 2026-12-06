#!/bin/bash
#******************************************************************************
# ZYNTHIAN PROJECT: Migrate to Stable Tag
#
# + One-off migration of installs left on the stable (staging) branch by the
#   stable image to the last stable tag-release.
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
# The stable image was published on the staging branch ($ZYNTHIAN_STABLE_BRANCH)
# instead of a tag-release. This moves those installs to the last tag-release,
# ONCE. After that, a user who chooses the staging branch is left on it.
#
# The decision is taken the first time this runs and is kept in a state file:
#  + zynthian-sys not on the staging branch => "done", nothing is changed.
#  + zynthian-sys on the staging branch => "pending", then migrate. It becomes
#    "done" when every repository has moved. While "pending", every update
#    retries, even if some repositories (zynthian-sys too) already moved.
#
# The state file is kept out of $ZYNTHIAN_CONFIG_DIR on purpose: that folder is
# in the backups, and restoring a backup onto a freshly flashed stable image
# must not stop that image from being migrated.
#
# Exit code: 0 => migrated now, 1 => migration failed (retried next update),
#            2 => nothing to do.
#------------------------------------------------------------------------------

if [ -z "${ZYNTHIAN_STABLE_BRANCH:-}" ]; then
	source "${ZYNTHIAN_SYS_DIR:-/zynthian/zynthian-sys}/scripts/zynthian_envars_extended.sh" > /dev/null
fi
sys_dir="${ZYNTHIAN_SYS_DIR:-/zynthian/zynthian-sys}"
state_file="${ZYNTHIAN_STABLE_MIGRATION_STATE:-/var/lib/zynthian/stable_tag_migration}"

state=$(cat "$state_file" 2> /dev/null || true)
if [[ "$state" == "done" ]]; then
	exit 2
fi

mkdir -p "$(dirname "$state_file")"
if [[ "$state" != "pending" ]]; then
	sys_branch=$(git -C "$sys_dir" branch --show-current)
	if [[ "$sys_branch" != "$ZYNTHIAN_STABLE_BRANCH" ]]; then
		# Not a stable image install (or already moved by hand) => never migrate
		echo "done" > "$state_file"
		exit 2
	fi
	echo "pending" > "$state_file"
fi

echo "Migrating from the stable staging branch '$ZYNTHIAN_STABLE_BRANCH' to the last stable tag-release (once only) ..."
"$sys_dir/sbin/set_envar.py" ZYNTHIAN_STABLE_TAG last
if "$sys_dir/scripts/set_last_stable_tag.sh" --from-staging; then
	echo "done" > "$state_file"
	exit 0
fi
echo "WARNING: Can't move to the last stable tag-release. It will be retried on next update."
exit 1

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
# Enable strict mode and Catch errors with trap
#------------------------------------------------------------------------------

set -euo pipefail
set -o errtrace

function catch_error {
	echo "Error Catched! Aborting Set Last Stable Tag ...";
	exit 1
}

trap "catch_error" ERR

#------------------------------------------------------------------------------
# Set all repositories in the last stable tag.
#------------------------------------------------------------------------------

for repo_dir in 'zynthian-sys' 'zyncoder' 'zynthian-ui' 'zynthian-help' 'zynthian-webconf' 'zynthian-data' ; do
    echo "Checking '$repo_dir' for stable tag-releases ..."
    pushd /zynthian/$repo_dir > /dev/null
    # Take last tag
    #git remote update origin --prune
    git fetch --tags --all --prune --prune-tags --force
    readarray -t stags <<<$(sort <<<$(git tag -l $ZYNTHIAN_STABLE_BRANCH-*))
    last_stag=${stags[-1]}
    echo -e "\tlast release-tag: $last_stag"
    # Get current branch
    branch=$(git branch | sed -n -e 's/^\* \(.*\)/\1/p')
    echo -e "\tcurrent branch: $branch"
    # Upgrade to last release tag if needed
    if [[ "$branch" != "$last_stag" ]]; then
        echo -e "Upgrading '$repo_dir' to tag release '$last_stag' ..."
        git checkout .
        git branch -D $last_stag 2>/dev/null || true
        git checkout tags/$last_stag -b $last_stag
        git branch -D $branch 2>/dev/null || true
    fi
    popd > /dev/null
done

# -----------------------------------------------------------------------------
# Disable strict mode and error trap
# -----------------------------------------------------------------------------

set +eu
trap - ERR


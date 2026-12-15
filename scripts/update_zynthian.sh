#!/bin/bash
#******************************************************************************
# ZYNTHIAN PROJECT: Update Zynthian Software
# 
# + Update the Zynthian Software from repositories.
# + Install/update extra packages (recipes).
# + Reconfigure system.
# + Reboot when needed.
# 
# Copyright (C) 2015-2024 Fernando Moyano <jofemodo@zynthian.org>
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
# Load Environment Variables
#------------------------------------------------------------------------------

source "$ZYNTHIAN_SYS_DIR/scripts/zynthian_envars_extended.sh"

# The update calls scripts from both folders by name, but its PATH comes from whatever
# launched it: the zynthian and webconf services only have sbin, a non-interactive
# shell has neither. The transient update unit and all sub-scripts inherit this.
export PATH="$ZYNTHIAN_SYS_DIR/scripts:$ZYNTHIAN_SYS_DIR/sbin:$PATH"

UPDATE_UNIT="zynthian-update"
UPDATE_LOG="/tmp/zynthian_update.log"
UPDATE_STATE_DIR="/run/zynthian_update"

#------------------------------------------------------------------------------
# Launcher: run the update detached, in a transient systemd unit, so it
# survives stopping/restarting the UI or webconf that launched it, and so
# services can be stopped and restored (ExecStopPost) even if the update fails.
# The UI and webconf show the progress from the update log. The launcher also
# prints the log until the update ends (for running it from a terminal).
#------------------------------------------------------------------------------

function update_unit_running() {
	local state
	state=$(systemctl show -p ActiveState --value "$UPDATE_UNIT" 2> /dev/null)
	[[ "$state" == "active" || "$state" == "activating" || "$state" == "deactivating" || "$state" == "reloading" ]]
}

function follow_update() {
	local line tail_pid
	exec 3< <(tail -n +1 -F "$UPDATE_LOG" 2> /dev/null)
	tail_pid=$!
	while true; do
		if IFS= read -r -t 2 line <&3; then
			[[ "$line" == "EOUPDATE" ]] && break
			echo "$line"
		elif ! update_unit_running; then
			# Unit finished: print what's left in the log and stop
			while IFS= read -r -t 1 line <&3; do
				[[ "$line" == "EOUPDATE" ]] && break
				echo "$line"
			done
			break
		fi
	done
	kill $tail_pid 2> /dev/null
	exec 3<&-
	[[ "$(cat "$UPDATE_STATE_DIR/result" 2> /dev/null)" == "0" ]]
}

if [[ "$ZYNTHIAN_UPDATE_DETACHED" != "1" && -d /run/systemd/system ]] && command -v systemd-run > /dev/null; then
	if update_unit_running; then
		echo "An update is already running. Showing its progress..."
		follow_update
		exit $?
	fi

	# Run copies of the scripts: the originals are replaced by "git pull" during the update
	rm -rf "$UPDATE_STATE_DIR"
	mkdir -p "$UPDATE_STATE_DIR"
	cp "$0" "$UPDATE_STATE_DIR/update_zynthian.sh"
	cp "$ZYNTHIAN_SYS_DIR/scripts/update_zynthian_services.sh" "$UPDATE_STATE_DIR/update_zynthian_services.sh"
	: > "$UPDATE_LOG"
	# The UI shows the progress screen while this file exists. Removed by the restore action.
	date +%s > "$UPDATE_STATE_DIR/start_time"
	touch "$UPDATE_STATE_DIR/running"

	# Transient units don't inherit the environment. Don't pass the flags that make the
	# sourced scripts skip their setup: the unit must detect hardware, enter the venv, etc.
	env_args=()
	for name in $(compgen -e); do
		if [[ ( "$name" == ZYNTHIAN_* && "$name" != "ZYNTHIAN_FLAG_MASTER" && "$name" != "ZYNTHIAN_EXTENDED_ENVARS_DEFINED" ) || "$name" == "RESET_ZYNTHIAN_REPOSITORIES" || "$name" == "PATH" || "$name" == "HOME" || "$name" == "LANG" || "$name" == "FRAMEBUFFER" || "$name" == "VIRTUALIZATION" ]]; then
			env_args+=("--setenv=$name=${!name}")
		fi
	done

	echo "Starting update ($UPDATE_UNIT service). Log: $UPDATE_LOG"
	if systemd-run --unit="$UPDATE_UNIT" --collect --quiet \
		--property=StandardOutput="append:$UPDATE_LOG" \
		--property=StandardError="append:$UPDATE_LOG" \
		--property=ExecStopPost="/bin/bash $UPDATE_STATE_DIR/update_zynthian_services.sh restore" \
		--property=TimeoutStopSec=900 \
		"${env_args[@]}" \
		--setenv=ZYNTHIAN_UPDATE_DETACHED=1 \
		/bin/bash "$UPDATE_STATE_DIR/update_zynthian.sh" "$@"; then
		follow_update
		exit $?
	fi
	if update_unit_running; then
		echo "An update is already running. Showing its progress..."
		follow_update
		exit $?
	fi
	echo "WARNING: Can't start the update service. Running the update directly..."
	rm -rf "$UPDATE_STATE_DIR"
fi

source "$ZYNTHIAN_SYS_DIR/scripts/delayed_action_flags.sh"

mkdir -p "$UPDATE_STATE_DIR" 2> /dev/null
if [[ "$ZYNTHIAN_UPDATE_DETACHED" == "1" ]]; then
	SERVICES_SCRIPT="$UPDATE_STATE_DIR/update_zynthian_services.sh"
else
	SERVICES_SCRIPT="$ZYNTHIAN_SYS_DIR/scripts/update_zynthian_services.sh"
	# Running directly: write the log too (the UI and webconf follow it) and,
	# with no restore action, clean up on exit
	exec > >(tee "$UPDATE_LOG") 2>&1
	date +%s > "$UPDATE_STATE_DIR/start_time" 2> /dev/null
	touch "$UPDATE_STATE_DIR/running" 2> /dev/null
	trap 'rm -f "$UPDATE_STATE_DIR/running"' EXIT
fi

UPDATE_STEPS=9
update_step=0
update_errors=()

function progress() {
	update_step=$((update_step + 1))
	/bin/bash "$SERVICES_SCRIPT" progress "Updating [$update_step/$UPDATE_STEPS] $((100 * (update_step - 1) / UPDATE_STEPS))%: $*"
}

function run_step() {
	"$@"
	local res=$?
	if [[ $res -ne 0 ]]; then
		echo "WARNING: '$*' exited with code $res"
		update_errors+=("$*")
	fi
}

#------------------------------------------------------------------------------
# Check the repositories can be reached before stopping anything
#------------------------------------------------------------------------------

# Show the progress screen on the display if the UI isn't running (if it is, the UI shows it)
if [[ "$ZYNTHIAN_UPDATE_DETACHED" == "1" ]]; then
	/bin/bash "$SERVICES_SCRIPT" display
fi

progress "Checking for Internet"
if ! timeout 30 git -C "$ZYNTHIAN_SYS_DIR" ls-remote -q origin HEAD > /dev/null 2>&1; then
	echo "ERROR: Can't reach the zynthian repositories. Check the Internet connection. Update cancelled."
	/bin/bash "$SERVICES_SCRIPT" progress "Update cancelled: no Internet"
	echo "cancelled" > "$UPDATE_STATE_DIR/result" 2> /dev/null
	exit 1
fi

#------------------------------------------------------------------------------
# Free RAM on low-memory devices: stop non-essential services.
# They are restored by the update unit's ExecStopPost, also on failure.
#------------------------------------------------------------------------------

progress "Preparing"
stopped_services=0
if [[ "$ZYNTHIAN_UPDATE_DETACHED" == "1" ]] && /bin/bash "$SERVICES_SCRIPT" low_mem; then
	echo "Low memory device: the UI and other services (except webconf) are stopped during the update and restarted after it."
	/bin/bash "$SERVICES_SCRIPT" stop
	stopped_services=1
fi

#------------------------------------------------------------------------------
# Disable power save to run update at full speed
#------------------------------------------------------------------------------

powersave_control.sh off

#------------------------------------------------------------------------------
# Enable strict mode and Catch errors with trap
#------------------------------------------------------------------------------

set -euo pipefail
set -o errtrace

function catch_error {
	echo "Error Catched! Aborting Zynthian Update ...";
	exit 1
}

trap "catch_error" ERR

#------------------------------------------------------------------------------
# Start Real Update => Until now just preparing ...
#------------------------------------------------------------------------------

progress "Updating zynthian-sys"

#------------------------------------------------------------------------------
# Move to the last stable tag-release, before pulling, so staging code is never
# applied on the way:
#  + once only, if still on the stable (staging) branch where the stable image
#    left it (see migrate_to_stable_tag.sh)
#  + if attached to it (ZYNTHIAN_STABLE_TAG="last") and a newer one is out
#------------------------------------------------------------------------------
migrate_rc=0
migrate_to_stable_tag.sh || migrate_rc=$?
if [[ $migrate_rc -eq 0 ]]; then
	export ZYNTHIAN_STABLE_TAG="last"
elif [[ "$ZYNTHIAN_STABLE_TAG" == "last" ]]; then
	set_last_stable_tag.sh || echo "WARNING: Can't move to the last stable tag-release."
fi

#------------------------------------------------------------------------------
# Pull from zynthian-sys repository ...
#------------------------------------------------------------------------------

cd $ZYNTHIAN_SYS_DIR
export ZYNTHIAN_SYS_BRANCH=$(git branch | sed -n -e 's/^\* \(.*\)/\1/p')
echo "Updating zynthian-sys ($ZYNTHIAN_SYS_BRANCH)..."
git checkout .
git clean -f
if [ "${RESET_ZYNTHIAN_REPOSITORIES:-}" == "1" ]; then
	git merge --abort 2> /dev/null || true
	git fetch
	if [[ $ZYNTHIAN_SYS_BRANCH == $ZYNTHIAN_STABLE_BRANCH-* ]]; then
		git reset --hard "refs/tags/$ZYNTHIAN_SYS_BRANCH"
	else
		git reset --hard "origin/$ZYNTHIAN_SYS_BRANCH"
	fi
elif [[ $ZYNTHIAN_SYS_BRANCH == $ZYNTHIAN_STABLE_BRANCH-* ]]; then
	echo -e "Repository 'zynthian-sys' frozen in tag release '$ZYNTHIAN_SYS_BRANCH'!"
else
	git pull | grep -q -v 'Already up.to.date.' && sys_changed=1
fi


# -----------------------------------------------------------------------------
# Disable strict mode and error trap
# -----------------------------------------------------------------------------

set +eu
trap - ERR

#------------------------------------------------------------------------------
# Set/Reset patchlevel if specified ...
#------------------------------------------------------------------------------

if [[ "$1" == "--from" ]]; then
  echo "$2" > "$ZYNTHIAN_CONFIG_DIR/patchlevel.txt"
elif [[ "$1" == "--reset" ]]; then
  echo "" > "$ZYNTHIAN_CONFIG_DIR/patchlevel.txt"
fi

#------------------------------------------------------------------------------
# Call update subscripts ...
#------------------------------------------------------------------------------

cd $ZYNTHIAN_SYS_DIR/scripts
progress "System configuration"
run_step ./update_zynthian_sys.sh
progress "Software packages"
run_step ./update_zynthian_recipes.sh
progress "Data files"
run_step ./update_zynthian_data.sh
progress "System configuration"
run_step ./update_zynthian_sys.sh
progress "Zynthian software"
run_step ./update_zynthian_code.sh

# Force restart of UI & webconf services
set_restart_ui_flag
set_restart_webconf_flag

if [[ "$stopped_services" == "1" ]]; then
	# The stopped services (UI included) are started after this script ends, by the
	# restore action. Webconf (never stopped) is restarted last, by the restore action.
	clean_restart_ui_flag
	if [[ -f "$RESTART_WEBCONF_FLAGFILE" ]]; then
		clean_restart_webconf_flag
		touch "$UPDATE_STATE_DIR/restart_webconf"
	fi
	if [[ -f "$REBOOT_FLAGFILE" ]]; then
		# Rebooting brings everything back
		rm -f "$UPDATE_STATE_DIR/stopped_services"
	fi
fi

progress "Finishing"
sync

if [[ ${#update_errors[@]} -gt 0 ]]; then
	echo "WARNING: Some update steps reported problems: ${update_errors[*]}"
fi
if [[ -f "$REBOOT_FLAGFILE" ]]; then
	# Rebooting stops this unit: record the result first
	echo "${#update_errors[@]}" > "$UPDATE_STATE_DIR/result" 2> /dev/null
	/bin/bash "$SERVICES_SCRIPT" progress "Update complete. Rebooting..."
fi

run_flag_actions
sync

echo "${#update_errors[@]}" > "$UPDATE_STATE_DIR/result" 2> /dev/null

if [[ "$ZYNTHIAN_UPDATE_DETACHED" != "1" ]]; then
	echo "Update Complete."
fi

#------------------------------------------------------------------------------

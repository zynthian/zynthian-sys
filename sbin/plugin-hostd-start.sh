#!/bin/bash
#******************************************************************************
# Start a plugin-hostd on a port and return once it is ready.
#
#   plugin-hostd-start.sh <port> [<feedback port>]
#
# The one place a plugin-hostd is started on this image: mod-host-backend.sh
# runs it for MOD-UI's daemon on 5555, and the UI's plugin-hostd engine runs it
# for its own on ZYNTHIAN_PLUGIN_HOSTD_PORT. Ready is the line the daemon
# declares in its protocol file (readiness.daemon_line), printed once both its
# ports accept, and nothing else.
#
# A plugin-hostd already running on the port is left as it is, and that is
# success. Otherwise the daemon is started in the background with
# $PHD_CONF (installed from config/plugin-hostd.conf on first use), its output
# in $PHD_STATE/plugin-hostd-<port>.log, and the script prints its PID on
# stdout once the declared line is in that log. Without a feedback port the
# daemon has none (-n). Exit 1, with the reason on stderr, when the port is
# held by another program, the protocol file declares no line, or the daemon
# exits or stays silent for READY_TIMEOUT seconds (it is then stopped).
#
# A first start after an upgrade of the qualification store migrates the store
# before the daemon is ready (20 to 40 s on a Raspberry Pi 5, plugin-hostd#378)
# and says so first, in a line that starts with OPENING_LINE. While that line is
# the last of the log the wait is MIGRATE_TIMEOUT seconds in all, not
# READY_TIMEOUT; once the daemon has printed anything after it, READY_TIMEOUT
# more seconds. A daemon that says nothing is still given up at READY_TIMEOUT.
# The failure message quotes the last line of the log.
#
# ZYNTHIAN_PLUGIN_HOSTD_MIDI2 (0, the default, or alsa) makes the daemon of the
# UI's own engine (the port ZYNTHIAN_PLUGIN_HOSTD_PORT names) read each hosted
# plugin's notes from the ALSA sequencer as MIDI 2.0 (UMP) instead of from a JACK
# MIDI port: the script puts OMX_CLAP_UMP_INPUT=alsa in the daemon's
# environment, which its workers inherit. The value comes from the environment,
# else from zynthian_envars.sh. It is left off, with a line on stderr, when the
# installed omx-clap-host has no --ump-input. MOD-UI's daemon is never given it:
# a pedalboard's plugins keep their JACK midi_in.
#******************************************************************************

ZYNTHIAN_CONFIG_DIR=${ZYNTHIAN_CONFIG_DIR:-/zynthian/config}
ZYNTHIAN_SYS_DIR=${ZYNTHIAN_SYS_DIR:-/zynthian/zynthian-sys}
ZYNTHIAN_SW_DIR=${ZYNTHIAN_SW_DIR:-/zynthian/zynthian-sw}

PORT=$1
FEEDBACK_PORT=$2
PHD_CONF=${PHD_CONF:-$ZYNTHIAN_CONFIG_DIR/plugin-hostd.conf}
PHD_CONF_DEFAULT="$ZYNTHIAN_SYS_DIR/config/plugin-hostd.conf"
PHD_STATE=${PHD_STATE:-/run/plugin-hostd}
# libplugin-hostd-protocol0 installs the daemon's protocol file as
# plugin-hostd.json in its own directory.
PHD_PROTOCOL=${PHD_PROTOCOL:-/usr/share/plugin-hostd-protocol/plugin-hostd.json}
READY_TIMEOUT=${READY_TIMEOUT:-10}
MIGRATE_TIMEOUT=${MIGRATE_TIMEOUT:-120}
OPENING_LINE=${OPENING_LINE:-plugin-hostd: opening the qualification store}

case "$PORT" in
	'' | *[!0-9]*)
		echo "Usage: $0 <port> [<feedback port>]" >&2
		exit 2
		;;
esac

# PIDs of plugin-hostd daemons on the command port
phd_pids() {
	pgrep -f "^(/usr/bin/)?plugin-hostd .*-p $PORT( |$)"
}

listening() {
	ss -Hltn "sport = :$1" 2>/dev/null | grep -q .
}

# The line plugin-hostd declares for ready, from the protocol file its package installs
declared_ready_line() {
	python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["readiness"]["daemon_line"])' \
		"$PHD_PROTOCOL" 2>/dev/null || {
		echo "plugin-hostd declares no readiness line: $PHD_PROTOCOL is not readable" >&2
		return 1
	}
}

# The setting, from the environment, else from zynthian_envars.sh
midi2_setting() {
	local value=$ZYNTHIAN_PLUGIN_HOSTD_MIDI2
	if [ -z "$value" ] && [ -f "$ZYNTHIAN_CONFIG_DIR/zynthian_envars.sh" ]; then
		value=$(sed -n 's/^export ZYNTHIAN_PLUGIN_HOSTD_MIDI2=["'\'']\{0,1\}\([^"'\'']*\).*/\1/p' \
			"$ZYNTHIAN_CONFIG_DIR/zynthian_envars.sh" | tail -n 1)
	fi
	echo "${value:-0}"
}
# Whether the worker the daemon runs knows --ump-input (omx-clap 0.42.0 on)
worker_reads_ump() {
	local host
	host=$(sed -n 's/^clap_host[[:space:]]\{1,\}\([^[:space:]]\{1,\}\).*/\1/p' "$PHD_CONF" | tail -n 1)
	"${host:-omx-clap-host}" --help 2>&1 | grep -q -- '--ump-input'
}
if [ -n "$(phd_pids)" ]; then
	echo "plugin-hostd is already running on port $PORT" >&2
	if [ "$PORT" = "${ZYNTHIAN_PLUGIN_HOSTD_PORT:-5570}" ] && [ "$(midi2_setting)" = alsa ]; then
		echo "ZYNTHIAN_PLUGIN_HOSTD_MIDI2 applies at its next start" >&2
	fi
	exit 0
fi
if listening "$PORT"; then
	echo "Port $PORT is held by another program, not starting plugin-hostd" >&2
	exit 1
fi
if [ ! -f "$PHD_CONF" ]; then
	echo "Installing $PHD_CONF from $PHD_CONF_DEFAULT" >&2
	cp "$PHD_CONF_DEFAULT" "$PHD_CONF" || exit 1
fi
ready_line=$(declared_ready_line) || exit 1

if [ "$PORT" = "${ZYNTHIAN_PLUGIN_HOSTD_PORT:-5570}" ]; then
	case "$(midi2_setting)" in
		0 | off | "") ;;
		alsa)
			if worker_reads_ump; then
				export OMX_CLAP_UMP_INPUT=alsa
				echo "MIDI 2.0: the daemon reads each plugin's notes from the ALSA sequencer (ZYNTHIAN_PLUGIN_HOSTD_MIDI2=alsa)" >&2
			else
				echo "MIDI 2.0 is not turned on: omx-clap-host has no --ump-input (omx-clap 0.42.0 or later has it)" >&2
			fi
			;;
		*) echo "ZYNTHIAN_PLUGIN_HOSTD_MIDI2 '$(midi2_setting)' is not turned on: 0 or alsa" >&2 ;;
	esac
fi

# The generators plugin-hostd runs for a plugin no description holds (omx-modgui-sync and the others, --only
# <bundle>) write where every other sync on this image does: the generated bundles' folder, not /usr/local/lib/lv2,
# their default, which plugin-qualify-sync.path watches (#76). That folder is omx-modgui-look.sh's, on an image
# whose zynthian-sys has it; without it (zynthian's tree) the generators keep their default.
modgui_look=$(dirname "$(readlink -f "$0")")/omx-modgui-look.sh
[ -n "${MODGUI_DIR:-}" ] || [ ! -x "$modgui_look" ] || MODGUI_DIR=$("$modgui_look" --dir)
[ -n "${MODGUI_DIR:-}" ] && export MODGUI_DIR
# Pianoteq's LV2 is left out of LV2_PATH (install_pianoteq_binary.sh), so that jalv offers only the native
# Pianoteq engine. A plugin-hostd chain can run it, so the daemon alone is given the directory of the bundle the
# installed Pianoteq ships (the recipe unpacks one binary directory, the machine's).
pianoteq_lv2_dir() {
	local bundle
	for bundle in "$ZYNTHIAN_SW_DIR"/pianoteq/*/*.lv2; do
		if [ -f "$bundle/manifest.ttl" ]; then
			dirname "$bundle"
			return 0
		fi
	done
	return 1
}
if ptq_dir=$(pianoteq_lv2_dir); then
	case ":$LV2_PATH:" in
		*":$ptq_dir:"*) ;;
		*) export LV2_PATH="${LV2_PATH:+$LV2_PATH:}$ptq_dir" ;;
	esac
fi

mkdir -p "$PHD_STATE"
log="$PHD_STATE/plugin-hostd-$PORT.log"
echo "Starting plugin-hostd on port $PORT${FEEDBACK_PORT:+ and $FEEDBACK_PORT} with $PHD_CONF" >&2
plugin-hostd -n -p "$PORT" ${FEEDBACK_PORT:+-f "$FEEDBACK_PORT"} -c "$PHD_CONF" </dev/null >"$log" 2>&1 &
pid=$!
limit=$((READY_TIMEOUT * 10))
migrating=0
for ((i = 0; i < limit; i++)); do
	if grep -qxF "$ready_line" "$log"; then
		echo "$pid"
		exit 0
	fi
	if ! kill -0 "$pid" 2>/dev/null; then
		wait "$pid"
		echo "plugin-hostd exited with code $? before it was ready, last line of $log: $(tail -n 1 "$log")" >&2
		exit 1
	fi
	last=$(tail -n 1 "$log")
	if [[ $last == "$OPENING_LINE"* ]]; then
		migrating=1
		limit=$((MIGRATE_TIMEOUT * 10))
	elif ((migrating)); then
		migrating=0
		limit=$((i + READY_TIMEOUT * 10))
	fi
	sleep 0.1
done
last=$(tail -n 1 "$log")
echo "plugin-hostd did not print '$ready_line' in $((i / 10)) s, its last log line: ${last:-(the log is empty)}" >&2
kill -TERM "$pid" 2>/dev/null
exit 1

#!/bin/bash
#******************************************************************************
# The opt-in MIDI 2.0 input of the UI's plugin-hostd (ZYNTHIAN_PLUGIN_HOSTD_MIDI2):
# sbin/plugin-hostd-start.sh puts OMX_CLAP_UMP_INPUT=alsa in the environment of
# the daemon the UI's PH engine runs, and in no other. Stock (0, or no setting
# at all) the daemon's environment is exactly what it was. The daemon and the
# worker here are stand-ins: the daemon writes the variable it was started
# with to a file, the worker answers --help with or without --ump-input.
#
#   tests/plugin-hostd-ump-check.sh
#******************************************************************************

HERE=$(cd "$(dirname "$0")" && pwd)
SBIN=$HERE/../sbin
START=${START:-$SBIN/plugin-hostd-start.sh}
BACKEND=${BACKEND:-$SBIN/mod-host-backend.sh}

fails=0
ok() { echo "ok   $*"; }
bad() { fails=$((fails + 1)); echo "FAIL $*"; }
check() { local what=$1; shift; if "$@"; then ok "$what"; else bad "$what"; fi; }

work=$(mktemp -d)
mkdir -p "$work/bin" "$work/config"
echo "# stand-in" >"$work/config/plugin-hostd.conf"

# The daemon records its environment's OMX_CLAP_UMP_INPUT ("unset" when it has none) and prints its ready line
cat >"$work/bin/plugin-hostd" <<'STUB'
#!/bin/bash
echo "${OMX_CLAP_UMP_INPUT-unset}" >>"$FAKE_UMP"
echo "fake-hostd is up"
exec -a plugin-hostd python3 -c 'import time; time.sleep(30)' "$@"
STUB
# The worker: --help lists --ump-input unless FAKE_OLD_WORKER is set
cat >"$work/bin/omx-clap-host" <<'STUB'
#!/bin/bash
if [ "$1" = --help ]; then
	echo "usage: omx-clap-host [--thread-pool=<qualified|off|on>]${FAKE_OLD_WORKER:-" [--ump-input=<off|alsa|jack>]"}"
	exit 0
fi
exit 1
STUB
chmod +x "$work/bin/plugin-hostd" "$work/bin/omx-clap-host"
echo '{"readiness": {"daemon_line": "fake-hostd is up"}}' >"$work/protocol.json"

run() { # <port> [env...]: start the daemon on the port; stderr is returned
	local port=$1
	shift
	{
		PATH="$work/bin:$PATH" ZYNTHIAN_CONFIG_DIR="$work/config" PHD_STATE="$work/run" PHD_PROTOCOL="$work/protocol.json" \
			FAKE_UMP="$work/ump" READY_TIMEOUT=3 ZYNTHIAN_PLUGIN_HOSTD_PORT=59570 env "$@" "$START" "$port" >/dev/null
	} 2>&1
}
got() { tail -n 1 "$work/ump" 2>/dev/null; }
cleanup() {
	pkill -f '^plugin-hostd .*-p 595(5[5-9]|[67][0-9])( |$)' 2>/dev/null
	sleep 0.2
	rm -f "$work/ump"
}
trap 'cleanup; rm -rf "$work"' EXIT

echo "-- stock: no setting, and 0"
run 59570 FAKE=1 >/dev/null
check "no setting: the daemon's environment has no OMX_CLAP_UMP_INPUT" test "$(got)" = unset
cleanup
run 59570 ZYNTHIAN_PLUGIN_HOSTD_MIDI2=0 >/dev/null
check "0: the daemon's environment has no OMX_CLAP_UMP_INPUT" test "$(got)" = unset
cleanup

echo "-- alsa on the UI engine's daemon"
out=$(run 59570 ZYNTHIAN_PLUGIN_HOSTD_MIDI2=alsa)
check "alsa: the daemon is started with OMX_CLAP_UMP_INPUT=alsa" test "$(got)" = alsa
check "and says so" grep -q 'MIDI 2.0' <<<"$out"
cleanup

echo "-- the setting read from zynthian_envars.sh when the environment has none"
echo 'export ZYNTHIAN_PLUGIN_HOSTD_MIDI2="alsa"' >"$work/config/zynthian_envars.sh"
run 59570 FAKE=1 >/dev/null
check "the file's alsa is taken" test "$(got)" = alsa
cleanup
check "the environment wins over the file" bash -c "$(declare -f run got); work=$work; START=$START; run 59570 ZYNTHIAN_PLUGIN_HOSTD_MIDI2=0 >/dev/null; test \"\$(tail -n 1 $work/ump)\" = unset"
cleanup
rm -f "$work/config/zynthian_envars.sh"

echo "-- not on MOD-UI's daemon"
run 59555 ZYNTHIAN_PLUGIN_HOSTD_MIDI2=alsa >/dev/null
check "port 59555 is not the UI engine's: its pedalboards keep their JACK midi_in" test "$(got)" = unset
cleanup
echo "-- through mod-host-backend.sh"
PATH="$work/bin:$PATH" ZYNTHIAN_CONFIG_DIR="$work/config" ZYNTHIAN_MODHOST_BACKEND=plugin-hostd PHD_STATE="$work/run" \
	PHD_PROTOCOL="$work/protocol.json" FAKE_UMP="$work/ump" READY_TIMEOUT=3 ZYNTHIAN_PLUGIN_HOSTD_MIDI2=alsa \
	ZYNTHIAN_PLUGIN_HOSTD_PORT=5570 PORT=59557 FEEDBACK_PORT=59558 "$BACKEND" start >/dev/null 2>&1
check "the backend's daemon (mod-host's port, not the UI's) is left alone" test "$(got)" = unset
cleanup

echo "-- a worker that has no --ump-input"
out=$(run 59570 ZYNTHIAN_PLUGIN_HOSTD_MIDI2=alsa FAKE_OLD_WORKER=" ")
check "the daemon is started without it" test "$(got)" = unset
check "and the output says why" grep -q 'omx-clap-host has no --ump-input' <<<"$out"
cleanup

echo "-- a value that is no mode"
out=$(run 59570 ZYNTHIAN_PLUGIN_HOSTD_MIDI2=jack)
check "jack is not offered here: the daemon is started without it" test "$(got)" = unset
check "and the output names the values" grep -q "0 or alsa" <<<"$out"
cleanup

echo "-- a daemon already running"
run 59570 FAKE=1 >/dev/null
out=$(run 59570 ZYNTHIAN_PLUGIN_HOSTD_MIDI2=alsa)
check "the output says the setting applies at its next start" grep -q 'next start' <<<"$out"
cleanup

echo
if [ "$fails" = 0 ]; then echo "all passed"; else echo "$fails failed"; exit 1; fi

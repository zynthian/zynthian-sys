#!/bin/bash
#******************************************************************************
# sbin/plugin-hostd-start.sh, the one place a plugin-hostd is started, waits
# for the line plugin-hostd declares in its protocol.json and for nothing
# else; mod-host-backend.sh start goes through it. The daemon here is a
# stand-in that opens no port at all, so a wait on the ports could never pass.
#
#   tests/plugin-hostd-ready-check.sh
#******************************************************************************

HERE=$(cd "$(dirname "$0")" && pwd)
SBIN=$HERE/../sbin
BACKEND=${BACKEND:-$SBIN/mod-host-backend.sh}
START=${START:-$SBIN/plugin-hostd-start.sh}

fails=0
ok() { echo "ok   $*"; }
bad() { fails=$((fails + 1)); echo "FAIL $*"; }
alive() { [[ $1 =~ ^[0-9]+$ ]] && kill -0 "$1" 2>/dev/null; }
check() { local what=$1; shift; if "$@"; then ok "$what"; else bad "$what"; fi; }

work=$(mktemp -d)
mkdir -p "$work/bin" "$work/config"
echo "# stand-in" >"$work/config/plugin-hostd.conf"

# A daemon that is silent for $FAKE_PRE seconds, prints the line plugin-hostd prints before it opens the qualification
# store when $FAKE_OPENING is set, prints its readiness line $FAKE_DELAY seconds after that, or never, then
# stays as a process named the way plugin-hostd is, with its arguments
cat >"$work/bin/plugin-hostd" <<'STUB'
#!/bin/bash
echo "$*" >>"$FAKE_ARGS"
echo "${MODGUI_DIR:-}" >"$FAKE_ARGS.modgui-dir"
sleep "${FAKE_PRE:-0}"
[ -z "$FAKE_OPENING" ] || echo "plugin-hostd: opening the qualification store (a first start after an upgrade migrates it, which can take a minute)"
[ -z "$FAKE_ENV" ] || echo "LV2_PATH=$LV2_PATH" >>"$FAKE_ENV"
sleep "${FAKE_DELAY:-0}"
[ -z "$FAKE_AFTER" ] || echo "$FAKE_AFTER"
[ -n "$FAKE_SILENT" ] || echo "${FAKE_LINE:-plugin-hostd ready!}"
exec -a plugin-hostd python3 -c 'import time; time.sleep(30)' "$@"
STUB
chmod +x "$work/bin/plugin-hostd"
echo '{"readiness": {"daemon_line": "fake-hostd is up", "worker_marker": "ready!"}}' >"$work/protocol.json"

env_run() {
	PATH="$work/bin:$PATH" ZYNTHIAN_CONFIG_DIR="$work/config" ZYNTHIAN_MODHOST_BACKEND=plugin-hostd \
		PHD_STATE="$work/run" PHD_PROTOCOL="${PROTOCOL:-$work/protocol.json}" FAKE_ARGS="$work/args" \
		READY_TIMEOUT=${READY_TIMEOUT:-3} "$@"
}
start() { env_run env PORT=59555 FEEDBACK_PORT=59556 "$BACKEND" start 2>&1; }
cleanup() {
	pkill -f '^plugin-hostd .*-p 595(5[5-9]|6[0-3])( |$)' 2>/dev/null
	pkill -f "$work/bin/plugin-hostd" 2>/dev/null
	sleep 0.2
	rm -f "$work/args"
}
trap 'cleanup; rm -rf "$work"' EXIT

echo "-- the declared line, printed late"
started=$SECONDS
out=$(FAKE_LINE="fake-hostd is up" FAKE_DELAY=1 start); rc=$?
echo "$out" | sed 's/^/   | /'
check "start exits 0 once the declared line is printed" test $rc = 0
check "and not before it: no port ever opened, the wait was the line" test $((SECONDS - started)) -ge 1
check "the daemon got both ports and the config" \
	grep -qxF -- "-n -p 59555 -f 59556 -c $work/config/plugin-hostd.conf" "$work/args"
cleanup

echo "-- the line of another daemon is not ready"
out=$(FAKE_LINE="plugin-hostd ready!" READY_TIMEOUT=2 start); rc=$?
check "a different line is no readiness" test $rc = 1
check "and the failure names the line it waited for" grep -q "did not print 'fake-hostd is up'" <<<"$out"
cleanup

echo "-- a daemon that stays silent"
out=$(FAKE_SILENT=1 READY_TIMEOUT=1 start); rc=$?
check "start fails after READY_TIMEOUT" test $rc = 1
cleanup

echo "-- a first start after an upgrade: the daemon says it is migrating the store (plugin-hostd#378)"
# the bounds are the script's own variables, small here so the arms run in seconds: silent 2 s, migrating 8 s in all
bounded() { env_run env READY_TIMEOUT=2 MIGRATE_TIMEOUT=8 "$@"; }
started=$SECONDS
out=$(FAKE_PRE=4 FAKE_LINE="fake-hostd is up" bounded "$START" 59560 2>&1); rc=$?
echo "$out" | sed 's/^/   | /'
check "silent for longer than READY_TIMEOUT: fails" test $rc = 1
check "at READY_TIMEOUT, not later" test $((SECONDS - started)) -le 3
check "and it says the log is empty" grep -q "its last log line: (the log is empty)" <<<"$out"
cleanup
started=$SECONDS
pid=$(FAKE_OPENING=1 FAKE_DELAY=4 FAKE_LINE="fake-hostd is up" bounded "$START" 59561 2>/dev/null); rc=$?
check "the opening line, then readiness after more than READY_TIMEOUT: succeeds" test $rc = 0
check "after that wait, not before" test $((SECONDS - started)) -ge 4
check "and prints the PID of the daemon" alive "$pid"
cleanup
started=$SECONDS
out=$(FAKE_OPENING=1 FAKE_SILENT=1 bounded "$START" 59562 2>&1); rc=$?
echo "$out" | sed 's/^/   | /'
check "the opening line and no readiness: fails" test $rc = 1
check "at MIGRATE_TIMEOUT, not at READY_TIMEOUT" test $((SECONDS - started)) -ge 8
check "and the message quotes the last log line" grep -q "its last log line: plugin-hostd: opening the qualification store" <<<"$out"
cleanup
started=$SECONDS
out=$(FAKE_OPENING=1 FAKE_DELAY=1 FAKE_AFTER="the store is migrated" FAKE_SILENT=1 bounded "$START" 59563 2>&1); rc=$?
check "a daemon silent after the migration line ended: fails" test $rc = 1
check "READY_TIMEOUT after it, not MIGRATE_TIMEOUT" test $((SECONDS - started)) -le 5
check "and the message quotes the line it ended on" grep -q "its last log line: the store is migrated" <<<"$out"
cleanup

echo "-- no protocol file"
out=$(PROTOCOL="$work/absent.json" FAKE_LINE="fake-hostd is up" start); rc=$?
check "no declared line, no start" test $rc = 1
check "and it says why" grep -q "declares no readiness line" <<<"$out"
cleanup

echo "-- the protocol file is read in one place"
check "the script names no place but plugin-hostd-protocol's plugin-hostd.json" \
	sh -c "! grep -q -e PHD_PROTOCOL_PLACES -e 'plugin-hostd/protocol.json' '$START' && grep -q '/usr/share/plugin-hostd-protocol/plugin-hostd.json' '$START'"

echo "-- plugin-hostd-start.sh, as the UI engine runs it"
pid=$(FAKE_LINE="fake-hostd is up" env_run env -u MODGUI_DIR "$START" 59557 2>"$work/start.err"); rc=$?
check "it exits 0 once the declared line is printed" test $rc = 0
check "and prints the PID of the daemon it started" alive "$pid"
check "without a feedback port the daemon has none" \
	grep -qxF -- "-n -p 59557 -c $work/config/plugin-hostd.conf" "$work/args"
check "its output is in a log of its own port" grep -qxF "fake-hostd is up" "$work/run/plugin-hostd-59557.log"
check "with no omx-modgui-look.sh beside it (this tree has none) the daemon gets no MODGUI_DIR: the generators keep their default" \
	test -z "$(cat "$work/args.modgui-dir")"
check "and the start names no missing file" sh -c "! grep -q 'No such file' '$work/start.err'"
out=$(FAKE_LINE="fake-hostd is up" env_run "$START" 59557 2>&1 >"$work/again"); rc=$?
check "a daemon already on the port is success" test $rc = 0
check "and no second one is started" test "$(wc -l <"$work/args")" = 1
check "nor a PID printed for it: it is not the caller's" test ! -s "$work/again"
check "and it says so" grep -q "already running on port 59557" <<<"$out"
cleanup

echo "-- the generated bundles' folder, from omx-modgui-look.sh when the image has it"
mkdir -p "$work/sbin"
cp "$START" "$work/sbin/plugin-hostd-start.sh"
cat >"$work/sbin/omx-modgui-look.sh" <<LOOK
#!/bin/sh
[ "\$1" = --dir ] && echo "$work/generated-lv2"
LOOK
chmod +x "$work/sbin/omx-modgui-look.sh"
FAKE_LINE="fake-hostd is up" env_run env -u MODGUI_DIR "$work/sbin/plugin-hostd-start.sh" 59557 >/dev/null 2>&1
check "with an omx-modgui-look.sh beside it (an OpenMixer image) the daemon has MODGUI_DIR: the folder it answers to --dir" \
	test "$(cat "$work/args.modgui-dir")" = "$work/generated-lv2"
cleanup
FAKE_LINE="fake-hostd is up" env_run env MODGUI_DIR="$work/given" "$work/sbin/plugin-hostd-start.sh" 59557 >/dev/null 2>&1
check "and a MODGUI_DIR the caller gives is kept" test "$(cat "$work/args.modgui-dir")" = "$work/given"
cleanup

echo "-- Pianoteq's LV2: given to the daemon only"
mkdir -p "$work/sw/pianoteq/arm-64bit/Pianoteq 9.lv2" "$work/sw/pianoteq/arm-64bit/Pianoteq 9.vst3"
touch "$work/sw/pianoteq/arm-64bit/Pianoteq 9.lv2/manifest.ttl"
ptq="$work/sw/pianoteq/arm-64bit"
pianoteq_start() {
	FAKE_LINE="fake-hostd is up" env_run env ZYNTHIAN_SW_DIR="$work/sw" FAKE_ENV="$work/env" LV2_PATH="$1" \
		"$START" 59557 >/dev/null 2>&1
}
pianoteq_start "/usr/lib/lv2:/usr/local/lib/lv2"
check "the daemon gets Pianoteq's directory after Zynthian's LV2_PATH" \
	grep -qxF "LV2_PATH=/usr/lib/lv2:/usr/local/lib/lv2:$ptq" "$work/env"
cleanup; rm -f "$work/env"
pianoteq_start "/usr/lib/lv2:$ptq"
check "and not twice when LV2_PATH already has it" grep -qxF "LV2_PATH=/usr/lib/lv2:$ptq" "$work/env"
cleanup; rm -f "$work/env"
pianoteq_start ""
check "an empty LV2_PATH becomes the directory alone" grep -qxF "LV2_PATH=$ptq" "$work/env"
cleanup; rm -f "$work/env"
rm "$work/sw/pianoteq/arm-64bit/Pianoteq 9.lv2/manifest.ttl"
pianoteq_start "/usr/lib/lv2"
check "a directory with no LV2 bundle in it is not added" grep -qxF "LV2_PATH=/usr/lib/lv2" "$work/env"
cleanup; rm -f "$work/env"
rm -rf "$work/sw"
pianoteq_start "/usr/lib/lv2"
check "without Pianoteq, LV2_PATH is Zynthian's" grep -qxF "LV2_PATH=/usr/lib/lv2" "$work/env"
cleanup; rm -f "$work/env"

echo "-- mod-host-backend.sh start goes through plugin-hostd-start.sh"
mkdir -p "$work/sbin"
cp "$BACKEND" "$work/sbin/mod-host-backend.sh"
printf '#!/bin/bash\necho "$*" >"%s"\n' "$work/start-args" >"$work/sbin/plugin-hostd-start.sh"
chmod +x "$work/sbin/plugin-hostd-start.sh"
BACKEND="$work/sbin/mod-host-backend.sh" start >/dev/null
check "with MOD-UI's ports" grep -qxF "59555 59556" "$work/start-args"

echo "$fails failed"
exit $((fails > 0))

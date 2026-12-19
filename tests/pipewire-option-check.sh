#!/bin/bash
#******************************************************************************
# PipeWire as the audio server is an option (sbin/zynthian_pipewire.sh); jack2
# stays the default. Over a scratch tree: PipeWire's configuration is
# JACKD_OPTIONS' (priority, device, rate, period, periods), enable puts
# PipeWire in jack2.service's place and pipewire-jack's libjack first, refuses
# without the packages, and disable gives the tree back exactly as it was.
# Running it on a Zynthian (PipeWire, a JACK client of a system unit) is the
# container proof in the pull request; this checks the files.
#
#   tests/pipewire-option-check.sh
#******************************************************************************

HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT=$HERE/../sbin/zynthian_pipewire.sh

fails=0
ok() { echo "ok   $*"; }
bad() { fails=$((fails + 1)); echo "FAIL $*"; }
check() { local what=$1; shift; if "$@"; then ok "$what"; else bad "$what"; fi; }

w=$(mktemp -d)
trap 'rm -rf "$w"' EXIT
root=$w/root bin=$w/bin
mkdir -p "$root/usr/share/pipewire" "$root/proc/asound/card2" "$root/etc/systemd/system" "$root/etc/ld.so.conf.d" "$bin" "$w/pwjack"
printf 'context.modules = [\n    { name = libpipewire-module-rt\n        args = {\n            rt.prio       = 88\n        }\n    }\n]\n' \
	>"$root/usr/share/pipewire/pipewire.conf"
ln -s card2 "$root/proc/asound/M2"
touch "$w/pwjack/libjack.so.0"
# pipewire-jack 1.4.2 rebuilt with the fix (scripts/recipes/install_pipewire-jack.sh): its changelog names it
mkdir -p "$root/usr/share/doc/pipewire-jack"
printf 'pipewire (1.4.2-1+rpt5+zynthian1) trixie; urgency=medium\n\n  * %s\n' \
	"pipewire-jack: free port and clear buffers before disconnect (PipeWire #5455, upstream 3aa4cf18f)" |
	gzip >"$root/usr/share/doc/pipewire-jack/changelog.Debian.gz"
# systemctl and ldconfig record their calls; dpkg-query answers "installed" unless told otherwise, and pipewire-jack's
# version ($PW_JACK_VERSION); dpkg compares upstream versions
printf '#!/bin/sh\necho "systemctl $*" >>"%s/calls"\n' "$w" >"$bin/systemctl"
printf '#!/bin/sh\necho ldconfig >>"%s/calls"\n' "$w" >"$bin/ldconfig"
cat >"$bin/dpkg-query" <<'STUB'
#!/bin/sh
case "$3" in
*Status*) [ -n "$NOT_INSTALLED" ] && [ "$4" = "$NOT_INSTALLED" ] && exit 1; echo "install ok installed" ;;
*Version*)
	case "$4" in
	libspa-0.2-bluetooth) [ -n "$SPA_BT_VERSION" ] || exit 1; printf '%s' "$SPA_BT_VERSION" ;;
	*) printf '%s' "${PW_JACK_VERSION:-1.4.2-1+rpt5+zynthian1}" ;;
	esac ;;
esac
STUB
cat >"$bin/dpkg" <<'STUB'
#!/bin/sh
[ "$1" = --compare-versions ] && [ "$3" = ge ] && [ "$(printf '%s\n%s\n' "$2" "$4" | sort -V | head -1)" = "$4" ]
STUB
# the card answers its rates ($CARD_RATES, as aplay --dump-hw-params prints them), or is busy
cat >"$bin/aplay" <<'STUB'
#!/bin/sh
[ "$CARD_RATES" = busy ] && { echo "aplay: main:831: audio open error: Device or resource busy" >&2; exit 1; }
printf 'HW Params of device "%s":\n--------------------\nCHANNELS: 2\nRATE: %s\nPERIOD_TIME: (20 743039)\n' "$2" "${CARD_RATES:-[44100 192000]}" >&2
exit 1
STUB
cp "$bin/aplay" "$bin/arecord"
chmod +x "$bin"/*

run() {
	PATH=$bin:$PATH ZYNTHIAN_PIPEWIRE_ROOT=$root PW_JACK_DIR=$w/pwjack SYSTEMCTL=systemctl LDCONFIG=ldconfig \
		ZYNTHIAN_SYS_DIR=/zynthian/zynthian-sys ZYNTHIAN_CONFIG_DIR=$w/config \
		JACKD_OPTIONS="-P 70 -s -S -d alsa -d hw:M2 -r 96000 -p 128 -n 3 -X raw" "$SCRIPT" "$@"
}
tree() { (cd "$root" && find . | sort) }
quiet() { "$@" >/dev/null; }

before=$(tree)
check "the default is jack2" test "$(run status)" = jack2

NOT_INSTALLED=wireplumber run enable >"$w/out" 2>&1
check "enable refuses without wireplumber, and says so" grep -q "wireplumber is not installed" "$w/out"
check "a refused enable writes nothing" test "$(tree)" = "$before"
check "a refused enable calls nothing" test ! -e "$w/calls"

# pipewire-jack's jack_client_close fix (PipeWire #5455): upstream 1.6.10 on, or a build whose changelog names it
fix() { PATH=$bin:$PATH ZYNTHIAN_PIPEWIRE_ROOT=$1 PW_JACK_VERSION=$2 "$SCRIPT" jack-fix; }
not() { ! "$@"; }
check "jack-fix: 1.4.2 rebuilt with the fix (its changelog names it)" fix "$root" 1.4.2-1+rpt5+zynthian1
check "jack-fix: stock 1.4.2 lacks it" not fix "$w/stock" 1.4.2-1+rpt5
check "jack-fix: 1.6.9 lacks it" not fix "$w/stock" 1.6.9-1
check "jack-fix: 1.6.10 has it" fix "$w/stock" 1.6.10-1
check "jack-fix: 1.6.12 with an epoch has it" fix "$w/stock" 1:1.6.12-1
mv "$root/usr/share/doc/pipewire-jack/changelog.Debian.gz" "$w/changelog.gz"
stock=$(tree)
PW_JACK_VERSION=1.4.2-1+rpt5 run enable >"$w/out" 2>&1
check "enable refuses a pipewire-jack without the fix, and names the recipe" \
	grep -q "lacks the jack_client_close fix (PipeWire #5455): run .*/scripts/recipes/install_pipewire-jack.sh" "$w/out"
check "that refused enable writes nothing" test "$(tree)" = "$stock"
mv "$w/changelog.gz" "$root/usr/share/doc/pipewire-jack/changelog.Debian.gz"

check "enable" quiet run enable
check "then the server is pipewire" test "$(run status)" = pipewire
dropin=$root/etc/systemd/system/jack2.service.d/zynthian-pipewire.conf
check "jack2.service runs PipeWire in jackd's place" \
	test "$(grep '^ExecStart' "$dropin" | tr '\n' '|')" = "ExecStartPre=/zynthian/zynthian-sys/sbin/zynthian_pipewire.sh config|ExecStart=|ExecStart=/usr/bin/pipewire -c zynthian.conf|"
check "on the runtime directory a client of a system unit finds" grep -q '^Environment=PIPEWIRE_RUNTIME_DIR=/run/pipewire$' "$dropin"
check "pipewire-jack's libjack first, before the architecture's own ld.so.conf.d file" \
	test "$(cat "$root/etc/ld.so.conf.d/00-zynthian-pipewire-jack.conf")" = "$w/pwjack"
check "ldconfig and daemon-reload ran" test "$(grep -c -e '^ldconfig$' -e '^systemctl daemon-reload$' "$w/calls")" = 2
# PipeWire bridges ALSA MIDI itself (Midi-Bridge:); a2jmidid would add a second JACK port for the ALSA ports it exports,
# and zynautoconnect wires both, so a note arrives twice
a2j=$root/etc/systemd/system/a2jmidid.service.d/zynthian-pipewire.conf
check "a2jmidid does not start while jack2.service runs PipeWire" \
	grep -q '^ConditionPathExists=!/etc/systemd/system/jack2.service.d/zynthian-pipewire.conf$' "$a2j"
# Zynthian's D-Bus policy for bluetoothd (etc/dbus-1/system.d/bluetooth.conf) lets it call no client back: PipeWire's
# A2DP endpoints are never registered ("RegisterApplication() failed") and pairing finds no agent
bt_policy_allows() {
	local i
	for i in org.bluez.Agent1 org.bluez.MediaEndpoint1 org.freedesktop.DBus.ObjectManager; do
		grep -q "send_interface=\"$i\"" "$root/etc/dbus-1/system.d/zynthian-pipewire-bluetooth.conf" || return 1
	done
}
check "bluetoothd may call PipeWire's endpoints and a pairing agent back" bt_policy_allows
check "and D-Bus reads it" grep -q '^systemctl reload dbus$' "$w/calls"
check "a login's own PipeWire is masked" grep -q '^systemctl --global mask pipewire.socket pipewire.service wireplumber.service' "$w/calls"

pw=$root/etc/pipewire/zynthian.conf.d/10-zynthian.conf
check "jackd's -P is PipeWire's rt.prio" grep -q 'rt.prio = 70$' "$root/etc/pipewire/zynthian.conf"
check "jackd's -r is the clock rate" grep -q 'default.clock.force-rate = 96000$' "$pw"
check "jackd's -p is the quantum" grep -q 'default.clock.force-quantum = 128$' "$pw"
check "PipeWire starts WirePlumber" grep -q 'path = "/usr/bin/wireplumber"' "$pw"
check "ports named system:playback_N" grep -q 'jack.default-as-system = true' "$root/etc/pipewire/jack.conf.d/10-zynthian.conf"
wp=$root/etc/wireplumber/wireplumber.conf.d/10-zynthian.conf
check "jackd's -d hw:M2 is the one card enabled (card 2)" grep -q 'api.alsa.card = "2"' "$wp"
check "every other card disabled (HDMI and the rest)" grep -q '{ device.name = "~alsa_card.\*" } ] actions = { update-props = { device.disabled = true } }' "$wp"
check "jackd's -p and -n are the ALSA period and periods" grep -q 'api.alsa.period-size = 128, api.alsa.period-num = 3' "$wp"
# WirePlumber on the system bus cannot own org.freedesktop.ReserveDevice1.AudioN: with reservation on, the card never appears
check "no device reservation (WirePlumber 0.5 reads the profile feature)" grep -q 'monitor.alsa.reserve-device = disabled' "$wp"

# Bluetooth audio follows Zynthian's Bluetooth setting (ZYNTHIAN_MIDI_BLE_ENABLED in the MIDI profile), off by default
check "Bluetooth off by default: WirePlumber loads no Bluetooth monitor" grep -q 'hardware.bluetooth = disabled' "$wp"
mkdir -p "$w/config/midi-profiles"
printf '#!/bin/bash\nexport ZYNTHIAN_MIDI_SYS_ENABLED="1"\nexport ZYNTHIAN_MIDI_BLE_ENABLED="1"\n' >"$w/config/midi-profiles/default.sh"
quiet run config
check "Bluetooth on in the MIDI profile: the Bluetooth monitor is loaded" not grep -q 'hardware.bluetooth = disabled' "$wp"
# a root WirePlumber has no login seat: with seat monitoring on, bluez5 never creates a device
check "Bluetooth on: no seat monitoring (a system WirePlumber has no seat)" grep -q 'monitor.bluez.seat-monitoring = disabled' "$wp"
# bluetoothd's own MIDI plugin carries Zynthian's BLE MIDI (through ALSA, then Midi-Bridge); WirePlumber's would be a second
check "Bluetooth on: BLE MIDI stays bluetoothd's (no WirePlumber BLE MIDI)" grep -q 'monitor.bluez-midi = disabled' "$wp"
sed -i 's/BLE_ENABLED="1"/BLE_ENABLED="0"/' "$w/config/midi-profiles/default.sh"
quiet run config
check "Bluetooth off in the MIDI profile: the monitor is off again" grep -q 'hardware.bluetooth = disabled' "$wp"
rm -r "$w/config"

# jackd refuses a rate the card lacks; PipeWire would report it and run the card at another (#86)
written=$(cat "$pw" "$wp")
CARD_RATES="[5512 48000]" run config 2>"$w/err"
rc=$?
check "config refuses a rate above the card's, and says what the card has" \
	eval '[ $rc -ne 0 ] && grep -q "card .M2. has no rate 96000 (JACKD_OPTIONS -r): it has 5512 to 48000 Hz" "$w/err"'
check "that refused config writes nothing" test "$(cat "$pw" "$wp")" = "$written"
CARD_RATES="(176400 192000)" run config 2>/dev/null
rc=$?
check "config refuses a rate below the card's" test $rc -ne 0
CARD_RATES=96000 check "a card with the one rate asked for is taken" quiet run config
CARD_RATES=busy check "a card that cannot be asked (busy) is taken as before" quiet run config

PATH=$bin:$PATH ZYNTHIAN_PIPEWIRE_ROOT=$root JACKD_OPTIONS="-P 70 -s -S -d dummy -r 48000 -p 256" "$SCRIPT" config 2>"$w/err"
check "the dummy driver: 48000/256, no card enabled, and it says so" \
	eval 'grep -q "force-quantum = 256$" "$pw" && grep -q "api.alsa.card = \"none\"" "$wp" && grep -q "no ALSA card" "$w/err"'

: >"$w/calls"
check "disable" eval 'run disable >"$w/out"'
check "disable says to start a2jmidid again" grep -q "systemctl restart jack2 a2jmidid zynthian" "$w/out"
check "then the server is jack2 again" test "$(run status)" = jack2
after=$(tree)
check "disable gives the tree back exactly" test "$after" = "$before"
check "a login's own PipeWire is unmasked" grep -q '^systemctl --global unmask pipewire.socket' "$w/calls"

# the recipe builds PipeWire's Bluetooth plugin (libspa-0.2-bluetooth) too: a pipewire-jack already at the release is not
# enough to skip the build while the plugin of that release is missing
recipe() {
	PATH=$bin:$PATH ZYNTHIAN_SYS_DIR=$HERE/.. ZYNTHIAN_PIPEWIRE_ROOT=$root PW_JACK_VERSION=1.6.12-1+zynthian1 \
		"$HERE/../scripts/recipes/install_pipewire-jack.sh" 2>&1
}
printf '#!/bin/sh\nexit 1\n' >"$bin/apt-get"
printf '#!/bin/sh\n' >"$bin/apt-cache"
chmod +x "$bin/apt-get" "$bin/apt-cache"
check "recipe: pipewire-jack 1.6.12 with its Bluetooth plugin: nothing to build" \
	eval 'SPA_BT_VERSION=1.6.12-1+zynthian1 recipe | grep -q "is 1.6.12 or newer"'
check "recipe: pipewire-jack 1.6.12 without its Bluetooth plugin: it builds" \
	eval 'recipe | grep -q "No source for pipewire"'
check "recipe: a Bluetooth plugin of another release: it builds" \
	eval 'SPA_BT_VERSION=1.4.2-1+rpt5 recipe | grep -q "No source for pipewire"'

echo
[ $fails -eq 0 ] && echo "pipewire-option-check: all ok" || echo "pipewire-option-check: $fails failed"
exit $((fails > 0))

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
# systemctl and ldconfig record their calls; dpkg-query answers "installed" unless told otherwise
printf '#!/bin/sh\necho "systemctl $*" >>"%s/calls"\n' "$w" >"$bin/systemctl"
printf '#!/bin/sh\necho ldconfig >>"%s/calls"\n' "$w" >"$bin/ldconfig"
printf '#!/bin/sh\n[ -n "$NOT_INSTALLED" ] && [ "$4" = "$NOT_INSTALLED" ] && exit 1\necho "install ok installed"\n' >"$bin/dpkg-query"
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

check "enable" quiet run enable
check "then the server is pipewire" test "$(run status)" = pipewire
dropin=$root/etc/systemd/system/jack2.service.d/zynthian-pipewire.conf
check "jack2.service runs PipeWire in jackd's place" \
	test "$(grep '^ExecStart' "$dropin" | tr '\n' '|')" = "ExecStartPre=/zynthian/zynthian-sys/sbin/zynthian_pipewire.sh config|ExecStart=|ExecStart=/usr/bin/pipewire -c zynthian.conf|"
check "on the runtime directory a client of a system unit finds" grep -q '^Environment=PIPEWIRE_RUNTIME_DIR=/run/pipewire$' "$dropin"
check "pipewire-jack's libjack first, before the architecture's own ld.so.conf.d file" \
	test "$(cat "$root/etc/ld.so.conf.d/00-zynthian-pipewire-jack.conf")" = "$w/pwjack"
check "ldconfig and daemon-reload ran" test "$(grep -c -e '^ldconfig$' -e '^systemctl daemon-reload$' "$w/calls")" = 2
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

PATH=$bin:$PATH ZYNTHIAN_PIPEWIRE_ROOT=$root JACKD_OPTIONS="-P 70 -s -S -d dummy -r 48000 -p 256" "$SCRIPT" config 2>"$w/err"
check "the dummy driver: 48000/256, no card enabled, and it says so" \
	eval 'grep -q "force-quantum = 256$" "$pw" && grep -q "api.alsa.card = \"none\"" "$wp" && grep -q "no ALSA card" "$w/err"'

: >"$w/calls"
check "disable" quiet run disable
check "then the server is jack2 again" test "$(run status)" = jack2
after=$(tree)
check "disable gives the tree back exactly" test "$after" = "$before"
check "a login's own PipeWire is unmasked" grep -q '^systemctl --global unmask pipewire.socket' "$w/calls"

echo
[ $fails -eq 0 ] && echo "pipewire-option-check: all ok" || echo "pipewire-option-check: $fails failed"
exit $((fails > 0))

#!/bin/bash
#******************************************************************************
# ZYNTHIAN PROJECT: Zynthian System
#
# PipeWire as Zynthian's audio server, opt-in. jack2 stays the default.
#
#   zynthian_pipewire.sh enable    run PipeWire in jack2.service's place
#   zynthian_pipewire.sh disable   back to jack2, exactly as before
#   zynthian_pipewire.sh config    write PipeWire's configuration from JACKD_OPTIONS
#   zynthian_pipewire.sh status    jack2 or pipewire
#   zynthian_pipewire.sh jack-fix  does the installed pipewire-jack carry the jack_client_close fix?
#
# JACKD_OPTIONS stays the one audio setting (webconf's audio page edits it): its
# priority (-P), device (-d hw:CARD), rate (-r), period (-p) and periods (-n)
# become PipeWire's, rewritten at every start of jack2.service. Every unit that
# needs jack2.service (zynthian, mod-host, ...) gets PipeWire through it
# unchanged, and JACK clients get pipewire-jack's libjack through ld.so.conf.d.
# The ports keep their jack2 names (system:playback_N). Bluetooth audio (A2DP,
# HFP) follows Zynthian's Bluetooth setting (ZYNTHIAN_MIDI_BLE_ENABLED in the MIDI
# profile, as read at the start of jack2.service): off, WirePlumber loads no
# Bluetooth monitor; on, it does, and bluetoothd (bluetooth.service, started by
# zynthian-ui as under jack2) keeps BLE MIDI. a2jmidid does not start:
# PipeWire bridges ALSA MIDI itself (Midi-Bridge:), and with both, an ALSA port
# a2jmidid exports has two JACK ports, both wired, so its notes arrive twice.
#
# Needs: pipewire, pipewire-jack and wireplumber (Debian packages), pipewire-jack
# with upstream's jack_client_close fix (PipeWire #5455: since 1.3.81 closing a
# client frees its ports' memory maps twice; fixed in 1.6.10). An older
# pipewire-jack is rebuilt with it by scripts/recipes/install_pipewire-jack.sh,
# which also installs PipeWire's Bluetooth plugin (libspa-0.2-bluetooth).
#
# Copyright (C) 2026 Pau Aliagas <linuxnow@gmail.com>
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
#
#******************************************************************************

# ROOT is "" on a Zynthian; the checks point it at a scratch tree
ROOT=${ZYNTHIAN_PIPEWIRE_ROOT:-}
SYSTEMCTL=${SYSTEMCTL:-systemctl}
LDCONFIG=${LDCONFIG:-ldconfig}
ZYNTHIAN_SYS_DIR=${ZYNTHIAN_SYS_DIR:-/zynthian/zynthian-sys}
ZYNTHIAN_CONFIG_DIR=${ZYNTHIAN_CONFIG_DIR:-/zynthian/config}

PW_JACK_DIR=${PW_JACK_DIR:-$(ls -d /usr/lib/*/pipewire-0.3/jack 2>/dev/null | head -1)}
DROPIN=$ROOT/etc/systemd/system/jack2.service.d/zynthian-pipewire.conf
A2J_DROPIN=$ROOT/etc/systemd/system/a2jmidid.service.d/zynthian-pipewire.conf
# Zynthian's D-Bus policy for bluetoothd lets it call no client back (PipeWire's A2DP endpoints, a pairing agent)
BT_POLICY=$ROOT/etc/dbus-1/system.d/zynthian-pipewire-bluetooth.conf
# sorted before the architecture's own file (aarch64-linux-gnu.conf), so pipewire-jack's libjack is found first
LDSO=$ROOT/etc/ld.so.conf.d/00-zynthian-pipewire-jack.conf
PW_CONF=$ROOT/etc/pipewire/zynthian.conf
PW_CONF_D=$ROOT/etc/pipewire/zynthian.conf.d/10-zynthian.conf
JACK_CONF_D=$ROOT/etc/pipewire/jack.conf.d/10-zynthian.conf
WP_CONF_D=$ROOT/etc/wireplumber/wireplumber.conf.d/10-zynthian.conf
# a login's own PipeWire would take the card from Zynthian's
USER_UNITS="pipewire.socket pipewire.service wireplumber.service pipewire-pulse.socket pipewire-pulse.service"

# JACKD_OPTIONS -> PRIO DEVICE RATE PERIOD NPERIODS (jackd's defaults where not given)
parse_jackd_options() {
	PRIO=70 DEVICE="" RATE=48000 PERIOD=256 NPERIODS=2
	local driver="" opt
	set -- $JACKD_OPTIONS
	while [ $# -gt 0 ]; do
		opt=$1
		shift
		case "$opt" in
		-P) PRIO=$1; shift ;;
		-d)
			if [ -z "$driver" ]; then driver=$1; else DEVICE=${1#hw:}; DEVICE=${DEVICE%%,*}; fi
			shift ;;
		-r) RATE=$1; shift ;;
		-p) PERIOD=$1; shift ;;
		-n) NPERIODS=$1; shift ;;
		esac
	done
	[ "$driver" = dummy ] && DEVICE=Dummy
}

# the ALSA card index of a card id ("sndrpihifiberry", "M2") or index
card_index() {
	local link
	link=$(readlink -f "$ROOT/proc/asound/$1" 2>/dev/null)
	case "$link" in
	*/card[0-9]*) echo "${link##*/card}" ;;
	*) [[ "$1" =~ ^[0-9]+$ ]] && echo "$1" ;;
	esac
}

# the card's rates as "MIN MAX", asked of the card itself; nothing when it cannot be asked (busy, no aplay)
card_rates() {
	local tool line
	for tool in aplay arecord; do
		line=$(timeout 5 "$tool" -D "hw:$1" --dump-hw-params -d 1 /dev/zero 2>&1 | sed -n 's/^RATE: *//p' | head -n 1)
		line=$(echo "$line" | tr -d '[]()')
		# shellcheck disable=SC2086
		set -- "$1" $line
		if [[ "${2:-}" =~ ^[0-9]+$ ]] && [[ "${!#}" =~ ^[0-9]+$ ]]; then
			echo "$2 ${!#}"
			return 0
		fi
	done
}

# Zynthian's Bluetooth setting: 1 when ZYNTHIAN_MIDI_BLE_ENABLED is 1, in the environment or else in the MIDI profile
bluetooth_enabled() {
	local profile=${ZYNTHIAN_SCRIPT_MIDI_PROFILE:-$ZYNTHIAN_CONFIG_DIR/midi-profiles/default.sh} ble=${ZYNTHIAN_MIDI_BLE_ENABLED:-}
	[ -n "$ble" ] || ble=$(sed -n 's/^export ZYNTHIAN_MIDI_BLE_ENABLED="\{0,1\}\([0-9]*\)"\{0,1\}.*/\1/p' "$profile" 2>/dev/null | tail -n 1)
	[ "$ble" = 1 ]
}

write_config() {
	if [ -z "$JACKD_OPTIONS" ] && [ -f "$ZYNTHIAN_CONFIG_DIR/zynthian_envars.sh" ]; then
		# shellcheck source=/dev/null
		source "$ZYNTHIAN_CONFIG_DIR/zynthian_envars.sh"
	fi
	parse_jackd_options
	local card rates
	card=$(card_index "$DEVICE")
	# jackd refuses to start at a rate the card lacks; PipeWire would report the forced rate and run the card at another
	if [ -n "$card" ]; then
		rates=$(card_rates "$card")
		if [ -n "$rates" ] && { [ "$RATE" -lt "${rates% *}" ] || [ "$RATE" -gt "${rates#* }" ]; }; then
			echo "zynthian_pipewire: card '$DEVICE' has no rate $RATE (JACKD_OPTIONS -r): it has ${rates% *} to ${rates#* } Hz; PipeWire is not started at a rate the card would not run at" >&2
			return 1
		fi
	fi
	mkdir -p "${PW_CONF%/*}" "${PW_CONF_D%/*}" "${JACK_CONF_D%/*}" "${WP_CONF_D%/*}"
	# PipeWire's own configuration, at jackd's real-time priority
	sed -e "s/rt\.prio *= *[0-9]*/rt.prio = $PRIO/" "$ROOT/usr/share/pipewire/pipewire.conf" >"$PW_CONF"
	cat >"$PW_CONF_D" <<-EOF
		# Written by zynthian_pipewire.sh from JACKD_OPTIONS ($JACKD_OPTIONS)
		context.properties = {
		    default.clock.rate = $RATE
		    default.clock.allowed-rates = [ $RATE ]
		    default.clock.force-rate = $RATE
		    default.clock.quantum = $PERIOD
		    default.clock.min-quantum = $PERIOD
		    default.clock.max-quantum = $PERIOD
		    default.clock.force-quantum = $PERIOD
		}
		context.exec = [
		    { path = "/usr/bin/wireplumber" }
		]
	EOF
	# JACK clients see the device as system:capture_N / system:playback_N, the names zynautoconnect wires
	cat >"$JACK_CONF_D" <<-EOF
		# Written by zynthian_pipewire.sh
		jack.properties = {
		    jack.default-as-system = true
		}
	EOF
	# Bluetooth off: no Bluetooth monitor. On: a system WirePlumber has no login seat (with seat monitoring bluez5 never
	# creates a device), and BLE MIDI stays bluetoothd's own (through ALSA, then Midi-Bridge), not a second one
	local bluetooth="hardware.bluetooth = disabled"
	bluetooth_enabled && bluetooth="monitor.bluez.seat-monitoring = disabled, monitor.bluez-midi = disabled"
	# only jackd's device, all channels (pro-audio), jackd's period and periods, never suspended
	cat >"$WP_CONF_D" <<-EOF
		# Written by zynthian_pipewire.sh from JACKD_OPTIONS ($JACKD_OPTIONS)
		monitor.alsa.rules = [
		  { matches = [ { device.name = "~alsa_card.*" } ] actions = { update-props = { device.disabled = true } } }
		  { matches = [ { api.alsa.card = "${card:-none}" } ]
		    actions = { update-props = { device.disabled = false, device.profile = "pro-audio" } } }
		  { matches = [ { node.name = "~alsa_.*" } ]
		    actions = { update-props = { api.alsa.period-size = $PERIOD, api.alsa.period-num = $NPERIODS,
		                                 session.suspend-timeout-seconds = 0, node.pause-on-idle = false } } }
		]
		monitor.alsa.properties = { alsa.reserve = false }
		# no device reservation: on the system bus WirePlumber cannot own org.freedesktop.ReserveDevice1.AudioN, and then
		# never creates the card (WirePlumber 0.5 reads this feature, not alsa.reserve); Bluetooth as Zynthian's setting
		wireplumber.profiles = { main = { monitor.libcamera = disabled, monitor.v4l2 = disabled,
		                                 monitor.alsa.reserve-device = disabled, $bluetooth } }
	EOF
	[ -n "$card" ] || echo "zynthian_pipewire: no ALSA card '$DEVICE' (JACKD_OPTIONS): PipeWire runs without a device" >&2
}

# the installed pipewire-jack's version, empty when it is not installed
jack_version() {
	dpkg-query -W -f '${Version}' pipewire-jack 2>/dev/null
}

# 0 when pipewire-jack $1 (jack_version) has the fix: upstream 1.6.10 or later, or a build whose changelog names it
jack_fix() {
	local version=$1
	[ -n "$version" ] || return 1
	version=${version#*:}
	dpkg --compare-versions "${version%%-*}" ge 1.6.10 && return 0
	zcat "$ROOT/usr/share/doc/pipewire-jack/changelog.Debian.gz" 2>/dev/null | grep -q -e 'PipeWire #5455' -e '3aa4cf18f'
}

enable() {
	local pkg version
	for pkg in pipewire pipewire-jack wireplumber; do
		if ! dpkg-query -W -f '${Status}' "$pkg" 2>/dev/null | grep -q "ok installed"; then
			echo "zynthian_pipewire: $pkg is not installed (apt-get install --no-install-recommends pipewire pipewire-jack wireplumber)" >&2
			return 1
		fi
	done
	version=$(jack_version)
	if ! jack_fix "$version"; then
		echo "zynthian_pipewire: pipewire-jack $version lacks the jack_client_close fix (PipeWire #5455): run $ZYNTHIAN_SYS_DIR/scripts/recipes/install_pipewire-jack.sh" >&2
		return 1
	fi
	[ -n "$PW_JACK_DIR" ] && [ -e "$PW_JACK_DIR/libjack.so.0" ] || { echo "zynthian_pipewire: no pipewire-jack libjack (/usr/lib/*/pipewire-0.3/jack)" >&2; return 1; }
	write_config || return 1
	mkdir -p "${DROPIN%/*}" "${A2J_DROPIN%/*}" "${LDSO%/*}"
	cat >"$DROPIN" <<-EOF
		# Written by zynthian_pipewire.sh enable: PipeWire in jack2.service's place. zynthian_pipewire.sh disable removes it.
		[Unit]
		Description=PipeWire Audio Server (JACK)

		[Service]
		Environment=PIPEWIRE_RUNTIME_DIR=/run/pipewire
		Environment=XDG_RUNTIME_DIR=/run/pipewire
		RuntimeDirectory=pipewire
		ExecStartPre=$ZYNTHIAN_SYS_DIR/sbin/zynthian_pipewire.sh config
		ExecStart=
		ExecStart=/usr/bin/pipewire -c zynthian.conf
	EOF
	cat >"$A2J_DROPIN" <<-EOF
		# Written by zynthian_pipewire.sh enable: PipeWire bridges ALSA MIDI itself (Midi-Bridge:), so a2jmidid does not
		# start while jack2.service runs PipeWire. zynthian_pipewire.sh disable removes it.
		[Unit]
		ConditionPathExists=!${DROPIN#"$ROOT"}
	EOF
	# without it bluetoothd cannot ask WirePlumber for its A2DP endpoints ("RegisterApplication() failed") nor a pairing
	# agent to confirm ("No agent available"); it lets root's bluetoothd call root's clients back, nothing else
	mkdir -p "${BT_POLICY%/*}"
	cat >"$BT_POLICY" <<-EOF
		<!-- Written by zynthian_pipewire.sh enable: bluetoothd calls PipeWire and a pairing agent back. disable removes it. -->
		<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN"
		 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
		<busconfig>
		  <policy user="root">
		    <allow send_interface="org.bluez.Agent1"/>
		    <allow send_interface="org.bluez.MediaEndpoint1"/>
		    <allow send_interface="org.bluez.MediaPlayer1"/>
		    <allow send_interface="org.bluez.Profile1"/>
		    <allow send_interface="org.bluez.BatteryProvider1"/>
		    <allow send_interface="org.freedesktop.DBus.ObjectManager"/>
		    <allow send_interface="org.freedesktop.DBus.Properties"/>
		  </policy>
		</busconfig>
	EOF
	$SYSTEMCTL reload dbus
	echo "$PW_JACK_DIR" >"$LDSO"
	$LDCONFIG
	$SYSTEMCTL --global mask $USER_UNITS >/dev/null 2>&1
	$SYSTEMCTL daemon-reload
	echo "zynthian_pipewire: enabled; restart jack2 and zynthian (systemctl restart jack2 zynthian)"
}

disable() {
	rm -f "$DROPIN" "$A2J_DROPIN" "$LDSO" "$PW_CONF" "$PW_CONF_D" "$JACK_CONF_D" "$WP_CONF_D" "$BT_POLICY"
	rmdir "${DROPIN%/*}" "${A2J_DROPIN%/*}" "${PW_CONF_D%/*}" "${JACK_CONF_D%/*}" "${WP_CONF_D%/*}" 2>/dev/null
	rmdir "${PW_CONF%/*}" "${WP_CONF_D%/*/*}" "${BT_POLICY%/*}" "${BT_POLICY%/*/*}" 2>/dev/null
	$SYSTEMCTL reload dbus
	$LDCONFIG
	$SYSTEMCTL --global unmask $USER_UNITS >/dev/null 2>&1
	$SYSTEMCTL daemon-reload
	echo "zynthian_pipewire: disabled; restart jack2, a2jmidid and zynthian (systemctl restart jack2 a2jmidid zynthian)"
}

case "${1:-}" in
enable) enable ;;
disable) disable ;;
config) write_config ;;
status) if [ -f "$DROPIN" ]; then echo pipewire; else echo jack2; fi ;;
jack-fix) jack_fix "$(jack_version)" ;;
*)
	echo "usage: $0 enable|disable|config|status|jack-fix" >&2
	exit 2
	;;
esac

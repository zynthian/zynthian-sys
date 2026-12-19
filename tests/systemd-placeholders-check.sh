#!/bin/bash
#******************************************************************************
# Every #NAME# placeholder in a unit under etc/systemd is replaced by
# scripts/update_zynthian_sys.sh for that unit. A placeholder left in an
# installed unit makes systemd refuse it ("Unit configuration has fatal
# error"), and nothing else says so.
#
# Static: reads the tree only, needs no Zynthian. Exit 1 names each one.
#******************************************************************************

SYS_DIR=${SYS_DIR:-$(cd "$(dirname "$0")/.." && pwd)}
UPDATE=$SYS_DIR/scripts/update_zynthian_sys.sh
fails=0
checks=0
for unit in "$SYS_DIR"/etc/systemd/*; do
	[ -f "$unit" ] || continue
	name=$(basename "$unit")
	for ph in $(grep -oE '#[A-Z][A-Z0-9_]*#' "$unit" | sort -u); do
		checks=$((checks + 1))
		if grep -qF "s/$ph/" <(grep -F "/etc/systemd/system/$name" "$UPDATE"); then
			echo "ok   $name: $ph"
		else
			fails=$((fails + 1))
			echo "FAIL $name: $ph is never replaced by update_zynthian_sys.sh"
		fi
	done
done
echo "$checks checks, $fails failed"
[ "$fails" = 0 ]

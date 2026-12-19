#!/bin/bash
# The latest PipeWire release for the PipeWire option (sbin/zynthian_pipewire.sh), built from Debian's own packaging
#
# Since PipeWire 1.3.81 jack_client_close() frees its ports' memory maps twice (PipeWire #5455): a JACK client that
# closes with linked ports, as mod-host removing a plugin does, can crash. Upstream fixed it in 3aa4cf18f, first
# released in 1.6.10; Debian trixie and Raspberry Pi OS ship 1.4.2. This takes the archive's pipewire source package's
# debian/ directory, puts the upstream release PIPEWIRE_VERSION (default 1.6.12, the latest checked) under it, builds
# and installs the packages that are installed and PipeWire's Bluetooth plugin (libspa-0.2-bluetooth, for Bluetooth audio
# when Zynthian's Bluetooth is on), as version <PIPEWIRE_VERSION>-1+zynthian1. Nothing is done when the installed
# pipewire-jack is that release or newer, has the fix, and the Bluetooth plugin of the same build is installed. Patches of ours still owed to a release live in
# scripts/recipes/pipewire-patches/*.patch and are applied only when the source lacks them (none today: the one we
# had, #5455's, is in every release from 1.6.10).
#
# Needs the deb-src line of the archive pipewire comes from. On Raspberry Pi OS it is in
# /etc/apt/sources.list.d/raspi.list, commented out: uncomment it, then apt-get update.

set -e

PIPEWIRE_SH=${ZYNTHIAN_SYS_DIR:-/zynthian/zynthian-sys}/sbin/zynthian_pipewire.sh
PIPEWIRE_VERSION=${PIPEWIRE_VERSION:-1.6.12}
PATCH_DIR=$(dirname "$(readlink -f "$0")")/pipewire-patches
URL=https://gitlab.freedesktop.org/pipewire/pipewire/-/archive/$PIPEWIRE_VERSION/pipewire-$PIPEWIRE_VERSION.tar.gz

installed=$(dpkg-query -W -f '${Version}' pipewire-jack 2>/dev/null || true)
bluetooth=$(dpkg-query -W -f '${Version}' libspa-0.2-bluetooth 2>/dev/null || true)
if [ -n "$installed" ] && "$PIPEWIRE_SH" jack-fix && dpkg --compare-versions "$installed" ge "$PIPEWIRE_VERSION" &&
	[ "$bluetooth" = "$installed" ]; then
	echo "pipewire-jack $installed is $PIPEWIRE_VERSION or newer and has the jack_client_close fix, with its Bluetooth plugin"
	exit 0
fi

# the archive's own pipewire source (its debian/ directory is the packaging we build on), whatever is installed now
if ! apt-get source --print-uris pipewire 2>/dev/null | grep -q "\.dsc'"; then
	echo "No source for pipewire: add the deb-src line of the archive it comes from, then apt-get update" >&2
	# Raspberry Pi OS ships that line commented out (/etc/apt/sources.list.d/raspi.list): say where it is.
	# The archive is the first one apt-cache policy lists ("500 http://archive.raspberrypi.com/debian trixie/main ...")
	read -r origin suite < <(apt-cache policy pipewire | sed -n 's|^ *[0-9]\+ \(https\?://[^ ]*\) \([^/ ]*\).*|\1 \2|p' | head -n 1) || true
	[ -n "$origin" ] && grep -Hn '^#[[:space:]]*deb-src' /etc/apt/sources.list /etc/apt/sources.list.d/*.list 2>/dev/null |
		grep -F "${origin%/}" | grep -F " $suite " | sed 's/^/  it is there, commented out: /' >&2
	exit 1
fi

apt-get -y build-dep pipewire

build_dir=${ZYNTHIAN_SW_DIR:-/zynthian/zynthian-sw}/pipewire-jack-build
rm -rf "$build_dir"
mkdir -p "$build_dir"
cd "$build_dir"
apt-get source pipewire
old=$(ls -d pipewire-*/ | head -1)
mkdir new
curl -fsSL "$URL" | tar -xzf - -C new --strip-components=1
cp -a "${old}debian" new/debian
cd new

# Debian's own patches were written for the old release: keep one only when it still applies
if [ -s debian/patches/series ]; then
	: >debian/patches/series.new
	while read -r p; do
		# blank lines and comments ("# Backport: ...") are not patches
		case "$p" in '' | '#'*) continue ;; esac
		if patch -p1 --dry-run -s <"debian/patches/$p" >/dev/null 2>&1; then echo "$p" >>debian/patches/series.new
		else echo "dropped Debian patch $p: it does not apply to $PIPEWIRE_VERSION"; fi
	done <debian/patches/series
	mv debian/patches/series.new debian/patches/series
fi
# Debian's rules say -Dauto_features=enabled, so a feature the new release added, whose library trixie lacks (the
# LDAC decoder, spandsp), would stop the build. Features the rules name themselves keep their setting; the rest are
# built when their library is there and skipped when it is not.
sed -i 's/-Dauto_features=enabled/-Dauto_features=auto/' debian/rules
# ... except the ones the rules force on: PipeWire 1.6.12's libcamera plugin needs libcamera >= 0.6.0 and trixie has
# 0.4.0 (meson stops with "found 0.4.0 but need >= 0.6.0"), so it is built only where the library is new enough
sed -i 's/^LIBCAMERA=enabled/LIBCAMERA=auto/' debian/rules
# A feature skipped above leaves its debian/*.install lines pointing at files that were not built (the libcamera
# plugin, a glib schema the release moved), and dh_install stops on a missing file. Lines whose files were not built
# are dropped, and said so; and files the new release installs that no package lists are reported, not fatal (the
# packages that are installed here, pipewire, pipewire-jack and their libraries, are not affected by either).
cat >debian/prune-install.sh <<'EOF'
for f in debian/*.install; do
	: >"$f.new"
	while IFS= read -r line; do
		src=${line%% *}
		case "$line" in ''|'#'*|*'$'*) echo "$line" >>"$f.new"; continue ;; esac
		# shellcheck disable=SC2086
		if ls -d debian/tmp/$src ./$src 2>/dev/null | grep -q .; then echo "$line" >>"$f.new"
		else echo "not built, dropped from $f: $line"; fi
	done <"$f"
	mv "$f.new" "$f"
done
EOF
printf 'override_dh_install:\n\tsh debian/prune-install.sh\n\tdh_install\n\noverride_dh_missing:\n\tdh_missing --list-missing\n' >>debian/rules
# Debian's symbols files are for the old release: a new release adds symbols, and -c4 turns that into an error.
sed -i 's/-- -c4/-- -c0/' debian/rules
# our patches: only those the source does not have already (the reverse applies cleanly when it has them)
for p in "$PATCH_DIR"/*.patch; do
	[ -e "$p" ] || continue
	if patch -p1 -R --dry-run -s <"$p" >/dev/null 2>&1; then echo "$(basename "$p") is already in $PIPEWIRE_VERSION"
	else mkdir -p debian/patches && cp "$p" debian/patches/ && basename "$p" >>debian/patches/series; fi
done
{
	echo "pipewire ($PIPEWIRE_VERSION-1+zynthian1) UNRELEASED; urgency=medium"
	echo
	echo "  * upstream release $PIPEWIRE_VERSION (has the jack_client_close fix, PipeWire #5455, 3aa4cf18f)"
	echo
	echo " -- Zynthian <info@zynthian.org>  $(date -R)"
	echo
	cat debian/changelog
} >debian/changelog.new
mv debian/changelog.new debian/changelog

# A Zynthian has its own lilv in /usr/local, in front of Debian's, and no package owns it: dpkg-shlibdeps finds it
# under the LV2 filter-graph plugin and stops the build ("no dependency information found"). The packages other
# than pipewire-jack are built with that check relaxed; their dependencies stay those of the installed ones.
sed -i 's/^\t\t--remaining-packages \\$/\t\t--remaining-packages --dpkg-shlibdeps-params=--ignore-missing-info \\/' debian/rules
grep -q -e '--remaining-packages --dpkg-shlibdeps-params=--ignore-missing-info' debian/rules || {
	echo "debian/rules of pipewire has no 'dh_shlibdeps --remaining-packages' line to relax" >&2
	exit 1
}

DEB_BUILD_OPTIONS="nocheck nodoc parallel=$(nproc)" dpkg-buildpackage -b -uc -us -d

# the rebuilt packages that are installed, and the Bluetooth plugin, together: they depend on each other at the same
# version (apt brings the plugin's codec libraries)
cd ..
debs=()
for deb in ./*.deb; do
	pkg=$(dpkg-deb -f "$deb" Package)
	if [ "$pkg" = libspa-0.2-bluetooth ] || dpkg-query -W -f '${Status}' "$pkg" 2>/dev/null | grep -q "ok installed"; then
		debs+=("$deb")
	fi
done
apt-get install -y "${debs[@]}"

"$PIPEWIRE_SH" jack-fix
echo "pipewire-jack $(dpkg-query -W -f '${Version}' pipewire-jack) has the jack_client_close fix"
[ "$(dpkg-query -W -f '${Version}' libspa-0.2-bluetooth 2>/dev/null)" = "$(dpkg-query -W -f '${Version}' pipewire-jack)" ] || {
	echo "PipeWire's Bluetooth plugin (libspa-0.2-bluetooth) was not built: are libbluetooth-dev and libsbc-dev installed?" >&2
	exit 1
}
cd /
rm -rf "$build_dir"

#!/bin/bash
#******************************************************************************
# ZYNTHIAN PROJECT: Zynthian Setup Script
#
# Setup zynthian software stack in a fresh "trixie" LXC container
#
# Copyright (C) 2015-2026 Fernando Moyano <jofemodo@zynthian.org>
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

#------------------------------------------------------------------------------
# Set default password & enable ssh on first boot
#------------------------------------------------------------------------------

# Set the default zynthian password
echo "root:opensynth" | chpasswd

#------------------------------------------------------------------------------
# Load Environment Variables
#------------------------------------------------------------------------------

source "zynthian_envars_extended.sh"

#------------------------------------------------
# Set default config
#------------------------------------------------

[ -n "$ZYNTHIAN_INCLUDE_RPI_UPDATE" ] || ZYNTHIAN_INCLUDE_RPI_UPDATE=no
[ -n "$ZYNTHIAN_INCLUDE_PIP" ] || ZYNTHIAN_INCLUDE_PIP=yes
[ -n "$ZYNTHIAN_CHANGE_HOSTNAME" ] || ZYNTHIAN_CHANGE_HOSTNAME=yes

[ -n "$ZYNTHIAN_SYS_REPO" ] || ZYNTHIAN_SYS_REPO="https://github.com/zynthian/zynthian-sys.git"
[ -n "$ZYNTHIAN_UI_REPO" ] || ZYNTHIAN_UI_REPO="https://github.com/zynthian/zynthian-ui.git"
[ -n "$ZYNTHIAN_ZYNCODER_REPO" ] || ZYNTHIAN_ZYNCODER_REPO="https://github.com/zynthian/zyncoder.git"
[ -n "$ZYNTHIAN_WEBCONF_REPO" ] || ZYNTHIAN_WEBCONF_REPO="https://github.com/zynthian/zynthian-webconf.git"
[ -n "$ZYNTHIAN_DATA_REPO" ] || ZYNTHIAN_DATA_REPO="https://github.com/zynthian/zynthian-data.git"
[ -n "$ZYNTHIAN_HELP_REPO" ] || ZYNTHIAN_HELP_REPO="https://github.com/zynthian/zynthian-help.git"
[ -n "$ZYNTHIAN_PACKAGES_REPO" ] || ZYNTHIAN_PACKAGES_REPO="https://github.com/zynthian/zynthian-packages.git"

[ -n "$ZYNTHIAN_BRANCH" ] || ZYNTHIAN_BRANCH="vangelis"
[ -n "$ZYNTHIAN_SYS_BRANCH" ] || ZYNTHIAN_SYS_BRANCH="vangelis"
[ -n "$ZYNTHIAN_UI_BRANCH" ] || ZYNTHIAN_UI_BRANCH=$ZYNTHIAN_BRANCH
[ -n "$ZYNTHIAN_ZYNCODER_BRANCH" ] || ZYNTHIAN_ZYNCODER_BRANCH=$ZYNTHIAN_BRANCH
[ -n "$ZYNTHIAN_WEBCONF_BRANCH" ] || ZYNTHIAN_WEBCONF_BRANCH=$ZYNTHIAN_BRANCH
[ -n "$ZYNTHIAN_DATA_BRANCH" ] || ZYNTHIAN_DATA_BRANCH=$ZYNTHIAN_BRANCH
[ -n "$ZYNTHIAN_HELP_BRANCH" ] || ZYNTHIAN_HELP_BRANCH=$ZYNTHIAN_BRANCH

#------------------------------------------------
# Update System & Firmware
#------------------------------------------------

# Update System
apt-get -y update --allow-releaseinfo-change
apt-get -y full-upgrade

# Install required dependencies if needed
apt-get -y install apt-utils apt-transport-https sudo parted dirmngr gpgv wget

#------------------------------------------------
# Add Repositories
#------------------------------------------------

# deb-multimedia repo
echo "deb https://www.deb-multimedia.org trixie main non-free" >> /etc/apt/sources.list
apt-get -y update -oAcquire::AllowInsecureRepositories=true
apt-get -y --allow-unauthenticated  install deb-multimedia-keyring

# KXStudio
wget https://launchpad.net/~kxstudio-debian/+archive/kxstudio/+files/kxstudio-repos_11.2.0_all.deb
sudo dpkg -i kxstudio-repos_11.2.0_all.deb
rm -f kxstudio-repos_11.2.0_all.deb
# Debian has priority over the KXStudio PPAs (Ubuntu builds, some with dependencies missing in trixie, e.g. calf-plugins)
cat > /etc/apt/preferences.d/zynthian-kxstudio <<EOF
Package: *
Pin: release o=LP-PPA-kxstudio-debian-*
Pin-Priority: 100
EOF

# Sfizz => Repo version segfaults!!
#sfizz_url_base="https://download.opensuse.org/repositories/home:/sfztools:/sfizz/Raspbian_12"
#echo "deb $sfizz_url_base/ /" | sudo tee /etc/apt/sources.list.d/home:sfztools:sfizz.list
#curl -fsSL $sfizz_url_base/Release.key | gpg --dearmor | sudo tee /etc/apt/trusted.gpg.d/home_sfztools_sfizz.gpg > /dev/null

apt-get -y update
apt-get -y full-upgrade
apt-get -y autoremove

#------------------------------------------------
# Install Required Packages
#------------------------------------------------

# System
#apt-get -y remove --purge isc-dhcp-client
apt-get -y install systemd avahi-daemon usbutils udisks2 udevil exfatprogs \
xinit xserver-xorg-video-fbdev x11-xserver-utils xinput libgl1-mesa-dri tigervnc-standalone-server \
xfwm4 xfce4-panel xdotool wpasupplicant wireless-tools iw dnsmasq firmware-ath9k-htc \
shiki-colors-xfwm-theme fonts-freefont-ttf x11vnc xserver-xorg-input-evdev \
flite espeak-ng sox plymouth plymouth-themes openssh-server network-manager

#TODO => Configure xfwm to use shiki-colors theme in VNC

# CLI Tools
apt-get -y install psmisc tree joe nano vim p7zip-full i2c-tools ddcutil evtest libts-bin \
fbi scrot mpg123 mplayer xloadimage imagemagick fbcat abcmidi ffmpeg qjackctl mediainfo \
xterm gpiod xfce4-terminal tigervnc-tools rsync unzip

#------------------------------------------------
# Development Environment
#------------------------------------------------

# Libraries
# AV Libraries => WARNING It should be reviewed on every new debian version!!
apt-get -y --no-install-recommends install libx11-dev libx11-xcb-dev libxcb-util-dev libxkbcommon-dev \
libfftw3-dev libmxml-dev zlib1g-dev fluid libfltk1.3-dev libfltk1.3-compat-headers libpango1.0-dev \
libncurses-dev liblo-dev dssi-dev libjpeg-dev libxpm-dev libcairo2-dev libglu1-mesa-dev \
libasound2-dev dbus-x11 jackd2 libjack-jackd2-dev a2jmidid jack-midi-clock libffi-dev \
fontconfig-config libfontconfig1-dev libxft-dev libexpat1-dev libglib2.0-dev libgettextpo-dev libsqlite3-dev \
libglibmm-2.4-dev libeigen3-dev libsamplerate0-dev libarmadillo-dev libreadline-dev ttf-bitstream-vera \
libxi-dev libgtk2.0-dev libgtkmm-2.4-dev liblrdf0-dev libboost-system-dev libzita-convolver-dev \
libzita-resampler-dev fonts-roboto libxcursor-dev libxinerama-dev mesa-common-dev libgl1-mesa-dev \
libfreetype-dev libswscale-dev qtbase5-dev qtdeclarative5-dev '^libxcb.*-dev' \
libcanberra-gtk3-module libxcb-cursor-dev libgtk-3-dev libxcb-util0-dev libxcb-keysyms1-dev libxcb-xkb-dev \
libxkbcommon-x11-dev libssl-dev libmpg123-0 libmp3lame0 libqt5svg5-dev libxrender-dev librubberband-dev \
libavcodec60 libavformat60 libavutil59 libavformat-dev libavcodec-dev libgpiod-dev \
libsdl2-dev libibus-1.0-dev gir1.2-ibus-1.0 libdecor-0-dev libflac-dev libgbm-dev libibus-1.0-5 \
libmpg123-dev libvorbis-dev libogg-dev libopus-dev libpulse-dev libpulse-mainloop-glib0 libsndio-dev \
libsystemd-dev libudev-dev libxss-dev libxt-dev libxv-dev libxxf86vm-dev libftgl-dev libical-dev \
libclthreads-dev libclxclient-dev libwebkit2gtk-4.1-dev libboost-python-dev libboost-thread-dev libsndfile-dev \
liblilv-dev lilv-utils libsuil-dev liblo-tools nlohmann-json3-dev libmimalloc3 libmimalloc-dev \
ntk-static
# Missed libs from previous OS versions:
# Removed from trixie: lv2-c++-tools libganv-dev

# Tools
apt-get -y --no-install-recommends install build-essential git swig pkg-config autoconf automake premake \
subversion gettext intltool libtool libtool-bin cmake cmake-curses-gui flex bison ngrep qt5-qmake gobjc++ \
ruby rake xsltproc vorbis-tools zenity doxygen graphviz glslang-tools rubberband-cli docutils-common faust \
zita-ajbridge jack-example-tools patchelf qmidinet alsa-utils

# Python3
apt-get -y install python3 python3-dev python3-pip cython3 python3-cffi python3-tk python3-dbus python3-mpmath \
python3-pil python3-pil.imagetk python3-setuptools python3-pyqt5 python3-numpy python3-evdev python3-usb \
python3-soundfile python3-psutil python3-pexpect python3-jsonpickle python3-requests python3-mido python3-rtmidi \
python3-mutagen python3-pam python3-bcrypt python3-liblo python3-lilv python3-alsaaudio python3-levenshtein \
python3-websocket python3-pyudev python3-py7zr python3-rarfile pyliblo-utils python3.13-venv python3-rdflib python3-bs4

#------------------------------------------------
# Create Zynthian Directory Tree
# Install Zynthian Software from repositories
#------------------------------------------------

# Create needed directories
mkdir "$ZYNTHIAN_DIR"
mkdir "$ZYNTHIAN_CONFIG_DIR"
mkdir "$ZYNTHIAN_SW_DIR"
mkdir "$ZYNTHIAN_SW_DIR/plugins"

# Zynthian System Scripts and Config files
cd "$ZYNTHIAN_DIR"
git clone -b "${ZYNTHIAN_SYS_BRANCH}" "${ZYNTHIAN_SYS_REPO}"

# Zynthian Envars for this kit & zynthian-sys scripts on PATH, before anything is built:
# zyncoder/build.sh reads the wiring layout and create_my_data_dirtree.sh is in zynthian-sys/scripts
cp $ZYNTHIAN_SYS_DIR/config/zynthian_envars_LXC_x86_64.sh $ZYNTHIAN_CONFIG_DIR/zynthian_envars.sh
unset ZYNTHIAN_EXTENDED_ENVARS_DEFINED
source $ZYNTHIAN_SYS_DIR/scripts/zynthian_envars_extended.sh
export PATH=$PATH:$ZYNTHIAN_SYS_DIR/scripts:$ZYNTHIAN_SYS_DIR/sbin

# Config "git pull" strategy globally
# QUESTION: is this needed at all?
#git config --global pull.rebase false

# Zyncoder library
cd "$ZYNTHIAN_DIR"
git clone -b "${ZYNTHIAN_ZYNCODER_BRANCH}" "${ZYNTHIAN_ZYNCODER_REPO}"
./zyncoder/build.sh

# Zynthian UI
cd "$ZYNTHIAN_DIR"
git clone -b "${ZYNTHIAN_UI_BRANCH}" "${ZYNTHIAN_UI_REPO}"
cd "$ZYNTHIAN_UI_DIR/zynlibs"
./build.sh

# Zynthian Data
cd "$ZYNTHIAN_DIR"
git clone -b "${ZYNTHIAN_DATA_BRANCH}" "${ZYNTHIAN_DATA_REPO}"

# Zynthian Webconf Tool
cd "$ZYNTHIAN_DIR"
git clone -b "${ZYNTHIAN_WEBCONF_BRANCH}" "${ZYNTHIAN_WEBCONF_REPO}"

# Zynthian Help
cd "$ZYNTHIAN_DIR"
git clone -b "${ZYNTHIAN_HELP_BRANCH}" "${ZYNTHIAN_HELP_REPO}"

# Zynthian Packages
cd "$ZYNTHIAN_DIR"
git clone "${ZYNTHIAN_PACKAGES_REPO}"

# Create needed directories
#mkdir "$ZYNTHIAN_DATA_DIR/soundfonts"
#mkdir "$ZYNTHIAN_DATA_DIR/soundfonts/sf2"
mkdir "$ZYNTHIAN_DATA_DIR/soundfonts/sfz"
mkdir "$ZYNTHIAN_DATA_DIR/soundfonts/gig"
mkdir "$ZYNTHIAN_PLUGINS_DIR"
mkdir "$ZYNTHIAN_PLUGINS_DIR/lv2"
create_my_data_dirtree.sh

#------------------------------------------------
# Python Environment
#------------------------------------------------

cd "$ZYNTHIAN_DIR"
python3 -m venv venv --system-site-packages
source "$ZYNTHIAN_DIR/venv/bin/activate"

pip3 install --upgrade pip
pip3 install JACK-Client oyaml adafruit-circuitpython-neopixel-spi hwmon vcgencmd meson ninja \
pyrubberband mididings sox scipy wavio abletonparsing tkinterweb ffmpeg \
tornado tornadostreamform websocket-client tornado_xstatic terminado xstatic XStatic_term.js \
moderngl moderngl_window pyopengltk pyglm glcontext pyglet websocket-server

#------------------------------------------------
# System Adjustments
#------------------------------------------------

# VNC password
if [ ! -d "/root/.vnc/" ]; then
	mkdir "/root/.vnc/"
fi
echo "opensynth" | vncpasswd -f > /root/.vnc/passwd
chmod go-r /root/.vnc/passwd

# Setup locale inside the container ...
#echo "export LANG=en_US.UTF-8" >> /root/.bashrc
#echo "export LC_ALL=en_US.UTF-8"  >> /root/.bashrc
#echo "export LANGUAGE=en_US:en"  >> /root/.bashrc
#echo "unset WAYLAND_DISPLAY" >> /root/.bashrc

# Generate the needed locales
locale-gen
update-locale LANG=en_US.UTF-8

# Setup loading of Zynthian Environment variables ...
echo "source $ZYNTHIAN_SYS_DIR/scripts/zynthian_envars_extended.sh > /dev/null 2>&1" >> /root/.bashrc
#echo "source $ZYNTHIAN_SYS_DIR/etc/profile.zynthian" >> /root/.bashrc
# => Shell Login Config
echo "source $ZYNTHIAN_SYS_DIR/etc/profile.zynthian" >> /root/.profile
source $ZYNTHIAN_SYS_DIR/etc/profile.zynthian

# => Allow root ssh login
echo -e "\nPermitRootLogin yes" >> /etc/ssh/sshd_config

# ZynthianOS version
export ZYNTHIANOS_VERSION="2610"
echo $ZYNTHIANOS_VERSION > /etc/zynthianos_version
# Build Info
echo "ZynthianOS VANGELIS-$ZYNTHIANOS_VERSION" > $ZYNTHIAN_DIR/build_info.txt
echo "" >> $ZYNTHIAN_DIR/build_info.txt
echo "Timestamp: 2026-10-15"  >> $ZYNTHIAN_DIR/build_info.txt
echo "" >> $ZYNTHIAN_DIR/build_info.txt
echo "Built from Debian Trixie ($MACHINE_HW_NAME)" >> $ZYNTHIAN_DIR/build_info.txt

# Run configuration script
$ZYNTHIAN_SYS_DIR/scripts/update_zynthian_data.sh
$ZYNTHIAN_SYS_DIR/scripts/update_zynthian_sys.sh

#----------------------------------------------------------------------------------------------------------
# Specific software for Virtualized Zynthian (LXC)
#----------------------------------------------------------------------------------------------------------

# Install MediaMTX to pipe audio via WebRTC (whep)
$ZYNTHIAN_RECIPE_DIR/install_mediamtx.sh

# Install KasmVNC server
$ZYNTHIAN_RECIPE_DIR/install_kasmvnc.sh

#----------------------------------------------------------------------------------------------------------
# Configure Systemd Services
#----------------------------------------------------------------------------------------------------------

# Disable/mask uneeded services
systemctl daemon-reload
#systemctl disable cron
systemctl disable dnsmasq
#systemctl disable dhcpcd
systemctl disable apt-daily.timer
#systemctl disable ModemManager
#systemctl disable glamor-test.service
#systemctl mask packagekit
#systemctl mask polkit
#systemctl disable nfs-blkmap.service
#systemctl mask nfs-blkmap.service

# Enable some needed services
systemctl enable avahi-daemon
systemctl enable devmon@root

# Zynthian specific systemd services
systemctl enable jack2
systemctl enable mod-ttymidi
systemctl enable a2jmidid
#systemctl enable zynthian
systemctl enable zynthian-webconf
#systemctl enable zynthian-config-on-boot

# Specific services for virtual zynthian (LXC):
systemctl enable mediamtx
systemctl enable jack2whip
systemctl enable virtual_zynthian

# The UI runs as virtual_zynthian.service: zynthian.service (it starts its own X server) must never run here.
# It stays disabled, and a drop-in turns it into a trigger, so "systemctl restart zynthian" (UI restart after
# updates & config changes, from scripts and webconf) restarts virtual_zynthian instead.
mkdir -p /etc/systemd/system/zynthian.service.d
cat > /etc/systemd/system/zynthian.service.d/virtual_zynthian.conf << 'EOF'
[Service]
Type=oneshot
ExecStartPre=
ExecStart=
ExecStart=/bin/systemctl restart --no-block virtual_zynthian.service
ExecStop=
Restart=no
EOF

# On first boot, resize SD partition, regenerate keys, etc.
#$ZYNTHIAN_SYS_DIR/scripts/set_first_boot.sh

#------------------------------------------------
# Build & Install Required Libraries
#------------------------------------------------

# Install mod-ttymidi (MOD's ttymidi version with jackd MIDI support)
$ZYNTHIAN_RECIPE_DIR/install_mod-ttymidi.sh

# Install LV2 lilv library
#$ZYNTHIAN_RECIPE_DIR/install_lv2_lilv.sh

# Create legacy old_headers compatibility softlinks
mkdir -p /usr/include/lv2/lv2plug.in/ns
ln -s /usr/include/lv2 /usr/include/lv2/lv2plug.in/ns/ext
ln -s /usr/include/lv2/core /usr/include/lv2/lv2plug.in/ns/lv2core
ln -s /usr/include/lv2 /usr/include/lv2/lv2plug.in/ns/extensions

# Install the LV2 C++ Tool Kit
$ZYNTHIAN_RECIPE_DIR/install_lvtk.sh
# => lvtk-1 failed
# TODO FAILED=> ninja: build stopped: subcommand failed.

# Install LV2 Jalv Plugin Host
$ZYNTHIAN_RECIPE_DIR/install_lv2_just_jalv.sh

# Install jpmidi (MID player for jack with transport sync)
#$ZYNTHIAN_RECIPE_DIR/install_jpmidi.sh
# TODO => No configure !! It must be changed to meson or waf or something like that....
# Do we need this? => I think no!!

# Install jack_capture (jackd audio recorder)
$ZYNTHIAN_RECIPE_DIR/install_jack_capture.sh

# Install jack_smf utils (jackd MID-file player/recorder)
$ZYNTHIAN_RECIPE_DIR/install_jack-smf-utils.sh

# Install touchosc2midi (TouchOSC Bridge)
#$ZYNTHIAN_RECIPE_DIR/install_touchosc2midi.sh
# TODO FALLA!!

# Install jackclient (jack-client python library)
#$ZYNTHIAN_RECIPE_DIR/install_jackclient-python.sh

# Install QMidiNet (MIDI over IP Multicast)
#$ZYNTHIAN_RECIPE_DIR/install_qmidinet.sh
# INSTALLED as deb package!

# Install jackrtpmidid (jack RTP-MIDI daemon)
$ZYNTHIAN_RECIPE_DIR/install_jackrtpmidid.sh

# Install the DX7 SysEx parser
$ZYNTHIAN_RECIPE_DIR/install_dxsyx.sh

# Install preset2lv2 (Convert native presets to LV2)
$ZYNTHIAN_RECIPE_DIR/install_preset2lv2.sh

# Install QJackCtl
#$ZYNTHIAN_RECIPE_DIR/install_qjackctl.sh

# Install patchage
#$ZYNTHIAN_RECIPE_DIR/install_patchage.sh
# TODO => dependency broken with ganv-1

# Install the njconnect Jack Graph Manager
$ZYNTHIAN_RECIPE_DIR/install_njconnect.sh

# Install Mutagen (when available, use pip3 install)
# $ZYNTHIAN_RECIPE_DIR/install_mutagen.sh

# Install noVNC web viewer
$ZYNTHIAN_RECIPE_DIR/install_noVNC.sh

# Install terminal emulator for tornado (webconf)
#$ZYNTHIAN_RECIPE_DIR/install_terminado.sh

# Install web filebrowser
$ZYNTHIAN_RECIPE_DIR/install_filebrowser.sh
systemctl daemon-relaod
systemctl enable filebrowser
systemctl start filebrowser

#------------------------------------------------
# Build & Install Synthesis Software
#------------------------------------------------

# Install ZynAddSubFX => from Bookworm repository instead of KXStudio
#$ZYNTHIAN_RECIPE_DIR/install_zynaddsubfx.sh
apt-get -y install -t trixie zynaddsubfx
apt-get -y install -t trixie zynaddsubfx-lv2
apt-mark hold zynaddsubfx
apt-mark hold zynaddsubfx-lv2

# Install Fluidsynth & SF2 SondFonts
apt-get -y install libinstpatch-dev
apt-get -y install fluidsynth libfluidsynth-dev fluid-soundfont-gm fluid-soundfont-gs timgm6mb-soundfont
# Stop & disable systemd fluidsynth service
#systemctl stop --user fluidsynth.service
#systemctl mask --user fluidsynth.service
# Create SF2 soft links
# System GM soundfonts are linked by migrate_sf2_collection.sh (called from update_zynthian_data.sh)
"$ZYNTHIAN_SYS_DIR/scripts/migrate_sf2_collection.sh"

# Install Squishbox SF2 soundfonts
#$ZYNTHIAN_RECIPE_DIR/install_squishbox_sf2.sh
# Not Found!

# Install Polyphone (SF2 editor)
#$ZYNTHIAN_RECIPE_DIR/install_polyphone.sh

# Install Sfizz (SFZ player)
#apt-get -y install sfizz  # repo version segfaults!!!
$ZYNTHIAN_RECIPE_DIR/install_sfizz.sh

# Install Linuxsampler
#$ZYNTHIAN_RECIPE_DIR/install_linuxsampler_stable.sh
apt-get -y install linuxsampler gigtools

# Install Fantasia (linuxsampler Java GUI)
#$ZYNTHIAN_RECIPE_DIR/install_fantasia.sh

# Install setBfree (Hammond B3 Emulator)
$ZYNTHIAN_RECIPE_DIR/install_setbfree.sh
# Setup user config directories
cd $ZYNTHIAN_CONFIG_DIR
mkdir setbfree
ln -s /usr/local/share/setBfree/cfg/default.cfg ./setbfree
cp -a $ZYNTHIAN_DATA_DIR/setbfree/cfg/zynthian_my.cfg ./setbfree/zynthian.cfg

# Install Aeolus (Pipe Organ Emulator)
#apt-get -y install aeolus
$ZYNTHIAN_RECIPE_DIR/install_aeolus.sh

# Install Pianoteq Demo (Piano Physical Emulation)
$ZYNTHIAN_RECIPE_DIR/install_pianoteq_demo.sh

# Install SooperLooper backend
#apt-get -y install sooperlooper
# TODO It has been dropped from trixie (temporary)

# Install AIDA-X neural network loader
$ZYNTHIAN_RECIPE_DIR/install_aidax.sh

# Install Mididings (MIDI route & filter)
#apt-get -y install mididings
# TODO find a deb repo

# Install Pure Data stuff
apt-get -y install puredata puredata-core puredata-utils puredata-import python3-yaml \
pd-lua pd-moonlib pd-pdstring pd-markex pd-iemnet pd-plugin pd-ekext pd-bassemu pd-readanysf pd-pddp \
pd-zexy pd-list-abs pd-flite pd-windowing pd-fftease pd-bsaylor pd-osc pd-sigpack pd-hcs pd-pdogg pd-purepd \
pd-beatpipe pd-freeverb pd-iemlib pd-smlib pd-hid pd-csound pd-earplug pd-wiimote pd-pmpd pd-motex \
pd-arraysize pd-ggee pd-chaos pd-iemmatrix pd-comport pd-libdir pd-vbap pd-cxc pd-lyonpotpourri pd-iemambi \
pd-pdp pd-mjlib pd-cyclone pd-jmmmp pd-3dp pd-boids pd-mapping pd-maxlib
apt-get -y install pd-ambix pd-autopreset pd-cmos pd-creb pd-deken pd-deken-apt pd-extendedview pd-flext-dev pd-flext-doc pd-gil \
pd-hexloader pd-iem pd-jsusfx pd-kollabs pd-lib-builder pd-log pd-mediasettings pd-mrpeach-net pd-nusmuk pd-pan \
pd-pduino pd-pool pd-puremapping pd-purest-json pd-rtclib pd-slip pd-syslog pd-tclpd pd-testtools pd-unauthorized \
pd-upp pd-xbee pd-xsample

mkdir /root/Pd
mkdir /root/Pd/externals

#------------------------------------------------
# Install MOD stuff
#------------------------------------------------

# Install MOD-HOST
# Requires libjackd-jackd2-1.9.19 (JackTickDouble)
export MOD_HOST_GITSHA="0d1cb5484f5432cdf7fa297e0bfcc353d8a47e6b"
$ZYNTHIAN_RECIPE_DIR/install_mod-host.sh

# Install browsepy => Now it's installed with mod-ui
# $ZYNTHIAN_RECIPE_DIR/install_mod-browsepy.sh

#Install MOD-UI
$ZYNTHIAN_RECIPE_DIR/install_mod-ui.sh

#Install MOD-SDK
#$ZYNTHIAN_RECIPE_DIR/install_mod-sdk.sh

#------------------------------------------------
# Install Plugins
#------------------------------------------------
cd "$ZYNTHIAN_SYS_DIR/scripts"
./setup_plugins_rbpi.sh

#------------------------------------------------
# Build and Install Plugins for x86_64
#------------------------------------------------
$ZYNTHIAN_RECIPE_DIR/install_fabla_prebuilt.sh
$ZYNTHIAN_RECIPE_DIR/install_vaporizer2.sh
$ZYNTHIAN_RECIPE_DIR/install_Ultramaster_KR-106_prebuilt.sh
$ZYNTHIAN_RECIPE_DIR/install_ripplerx_prebuilt.sh
#$ZYNTHIAN_RECIPE_DIR/install_resonarium_prebuilt.sh
$ZYNTHIAN_RECIPE_DIR/install_odin2_prebuilt.sh
$ZYNTHIAN_RECIPE_DIR/install_OB-Xf_prebuilt.sh
$ZYNTHIAN_RECIPE_DIR/install_monique_monosynth_prebuilt.sh
$ZYNTHIAN_RECIPE_DIR/install_mimid_prebuilt.sh
$ZYNTHIAN_RECIPE_DIR/install_qmidiarp_prebuilt.sh
$ZYNTHIAN_RECIPE_DIR/install_aether_reverb_prebuilt.sh

$ZYNTHIAN_RECIPE_DIR/install_jc303.sh
$ZYNTHIAN_RECIPE_DIR/install_string-machine.sh
$ZYNTHIAN_RECIPE_DIR/install_dexed_lv2.sh
$ZYNTHIAN_RECIPE_DIR/install_darc_lv2.sh
$ZYNTHIAN_RECIPE_DIR/install_.sh
$ZYNTHIAN_RECIPE_DIR/install_.sh

#------------------------------------------------
# Install Ableton Link Support
#------------------------------------------------
$ZYNTHIAN_RECIPE_DIR/install_hylia.sh
$ZYNTHIAN_RECIPE_DIR/install_pd_extra_abl_link.sh

#------------------------------------------------
# Install Packages
#------------------------------------------------
export ZYNTHIAN_PACKAGES_DIR="$ZYNTHIAN_DIR/zynthian-packages"

sf_packages=("DrawbarOrgan" "Hydrogen Drumkits" "jRhodes3d" "Salamander Drumkit" "Stevie Clavinet" "TR808-fischer" "Zynthian Factory SF2s" "Zynthian Factory SFZs" "Zynthian Salamander Grand")
for sf_package in "${sf_packages[@]}"; do
	zynpack_tool.py INSTALL "Soundfonts" "$sf_package"
done

smp_packages=("Blood Money" "GLOOM BAP" "EDM-TECH-128BPM" "EDM-TECH-140BPM")
for smp_package in "${smp_packages[@]}"; do
	zynpack_tool.py INSTALL "Samples" "$smp_package"
done

ir_packages=("X42 IRs")
for ir_package in "${ir_packages[@]}"; do
	zynpack_tool.py INSTALL "IRs" "$ir_package"
done

#------------------------------------------------
# Zynthian specific packages (from zynthian repo)
#------------------------------------------------

#apt-get -y remove libfluidsynth-dev libinstpatch-dev
#apt-get -y install zynbluez jamulus

#------------------------------------------------
# Final configuration
#------------------------------------------------

# Create flags to avoid running unneeded recipes.update when updating zynthian software
#if [ ! -d "$ZYNTHIAN_CONFIG_DIR/updates" ]; then
#	mkdir "$ZYNTHIAN_CONFIG_DIR/updates"
#fi

# Run configuration script before ending
$ZYNTHIAN_SYS_DIR/scripts/update_zynthian_sys.sh

# Regenerate certificates
$ZYNTHIAN_SYS_DIR/sbin/regenerate_keys.sh

# Regenerate LV2 cache
regenerate_engines_db.sh
regenerate_lv2_presets.sh

#------------------------------------------------
# End & Cleanup
#------------------------------------------------

#Block MS repo from being installed
#apt-mark hold raspberrypi-sys-mods
#touch /etc/apt/trusted.gpg.d/microsoft.gpg

# Clean
apt-get -y autoremove # Remove unneeded packages
if [[ "$ZYNTHIAN_SETUP_APT_CLEAN" == "yes" ]]; then # Clean apt cache (if instructed via zynthian_envars.sh)
    apt-get clean
fi

#------------------------------------------------



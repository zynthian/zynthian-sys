#!/bin/bash
#******************************************************************************
# ZYNTHIAN PROJECT: Update Zynthian Data
#
# + Update the Zynthian Data from repositories.
# + Perform some extra fixes
#
# Copyright (C) 2015-2017 Fernando Moyano <jofemodo@zynthian.org>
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
source "$ZYNTHIAN_SYS_DIR/scripts/delayed_action_flags.sh"

pull_errors=0

#------------------------------------------------------------------------------
# Pull from repositories ...
#------------------------------------------------------------------------------

echo "Updating zynthian-data..."
cd "$ZYNTHIAN_DATA_DIR"
branch=$(git branch | sed -n -e 's/^\* \(.*\)/\1/p')
git checkout .
git clean -f
if [ "$RESET_ZYNTHIAN_REPOSITORIES" == "1" ]; then
	git merge --abort
	git fetch
	git reset --hard origin/$branch
elif [[ $branch == $ZYNTHIAN_STABLE_BRANCH-* ]]; then
	echo -e "Repository 'zynthian-data' frozen in tag release '$branch'!"
else
	git pull || pull_errors=$((pull_errors + 1))
fi

echo "Updating zynthian-packages..."
cd "$ZYNTHIAN_DIR/zynthian-packages"
git checkout .
git clean -f
git pull || pull_errors=$((pull_errors + 1))

#------------------------------------------------------------------------------
# Fixing some paths & locations ...
#------------------------------------------------------------------------------

# Migrate user widgets to new location, as LV2 bundles
lv2_widgets_dir="$ZYNTHIAN_PLUGINS_DIR/lv2-widgets"
if [[ ! -d "$lv2_widgets_dir" ]]; then
	mkdir -p "$lv2_widgets_dir"
	migrate_user_widgets.py --dest "$lv2_widgets_dir"
fi

# Adding soundfont & collections softlinks to FileBrowser
sf_media_dir="$ZYNTHIAN_SW_DIR/filebrowser/root/media"
if [[ ! -L "$sf_media_dir" ]]; then
	ln -s "/media" "$sf_media_dir"
fi
sf_col_dir="$ZYNTHIAN_SW_DIR/filebrowser/root/soundfonts"
if [[ ! -L "$sf_col_dir" ]]; then
	ln -s "$ZYNTHIAN_DATA_DIR/soundfonts" "$sf_col_dir"
fi
fb_col_dir="$ZYNTHIAN_SW_DIR/filebrowser/root/collections"
if [[ ! -L "$fb_col_dir" ]]; then
	ln -s "$ZYNTHIAN_DATA_DIR/collections" "$fb_col_dir"
fi

# Updating demo snapshots
mkdir -p $ZYNTHIAN_MY_DATA_DIR/snapshots/000-Factory
rm -f $ZYNTHIAN_MY_DATA_DIR/snapshots/000-Factory/009-Zynesthesia_barsync.zss
cp -au $ZYNTHIAN_DATA_DIR/snapshots/* $ZYNTHIAN_MY_DATA_DIR/snapshots/000-Factory

# Moving generated LV2 presets from my-data:
old_lv2_preset_dir="$ZYNTHIAN_MY_DATA_DIR/presets/lv2"
lv2_preset_dir="$ZYNTHIAN_PLUGINS_DIR/lv2-presets"
regenerate_lv2_presets=""
regenerate_performix_presets="0"

if [[ ! -d "$lv2_preset_dir" ]]; then
	mkdir -p "$lv2_preset_dir"
fi
if [[ -d "$old_lv2_preset_dir/dexed-DCDCollection.lv2" ]]; then
	mv "$old_lv2_preset_dir/dexed-DCDCollection.lv2" "$lv2_preset_dir"
	export regenerate_lv2_presets="https://github.com/dcoredump/dexed.lv2"
fi
if [[ -d "$old_lv2_preset_dir/DrMr_Sampler_presets.lv2" ]]; then
	mv "$old_lv2_preset_dir/DrMr_Sampler_presets.lv2" "$lv2_preset_dir"
	export regenerate_lv2_presets="$regenerate_lv2_presets http://github.com/nicklan/drmr"
fi
if [[ -d "$old_lv2_preset_dir/fabla_hydrogen_presets.lv2" ]]; then
	mv "$old_lv2_preset_dir/fabla_hydrogen_presets.lv2" "$lv2_preset_dir"
	export regenerate_lv2_presets="$regenerate_lv2_presets http://www.openavproductions.com/fabla"
fi
if [[ -d "$old_lv2_preset_dir/Perfomix_Default.preset.lv2" ]]; then
	if [[ -d "$lv2_preset_dir/Perfomix_Default.preset.lv2" ]]; then
		rm -rf "$old_lv2_preset_dir/Perfomix_Default.preset.lv2"
	else
		mv "$old_lv2_preset_dir/Perfomix_Default.preset.lv2" "$lv2_preset_dir"
	fi
	export regenerate_lv2_presets="$regenerate_lv2_presets lv2://nobisoft.de/Perfomix"
	export regenerate_performix_presets=1
fi
if [[ -d "$old_lv2_preset_dir/vaporizer2-presets.lv2" ]]; then
	mv "$old_lv2_preset_dir/vaporizer2-presets.lv2" "$lv2_preset_dir"
	export regenerate_lv2_presets="$regenerate_lv2_presets https://www.vast-dynamics.com/plugins/VASTvaporizer2"
fi
moved=""
shopt -s nullglob
for fpath in $lv2_preset_dir/*.ttl; do
	if grep -q "Perfomix" "$fpath"; then
		mkdir -p "$lv2_preset_dir/Perfomix_Default.preset.lv2"
		mv "$fpath" "$lv2_preset_dir/Perfomix_Default.preset.lv2"
		moved="1"
	fi
done
if [[ "$regenerate_performix_presets" == "0" && "$moved" == "1" ]]; then
	export regenerate_lv2_presets="$regenerate_lv2_presets lv2://nobisoft.de/Perfomix"
fi
if [[ "$regenerate_lv2_presets" ]]; then
	cd $ZYNTHIAN_UI_DIR/zyngine
	./zynthian_lv2.py presets $regenerate_lv2_presets
fi

# Create user's ctrldev directory
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/ctrldev" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/ctrldev"
	cp "$ZYNTHIAN_UI_DIR/zyngine/ctrldev/__init__.py" "$ZYNTHIAN_MY_DATA_DIR/ctrldev"
	ln -s "$ZYNTHIAN_MY_DATA_DIR/ctrldev" "$ZYNTHIAN_UI_DIR/zyngine/ctrldev_user"
fi

# Move collections from my_data to data
if [ -d "$ZYNTHIAN_MY_DATA_DIR/collections" ]; then
	mv "$ZYNTHIAN_MY_DATA_DIR/collections" "$ZYNTHIAN_DATA_DIR"
fi

# Create collections directory if it doesn't exist
if [ ! -d "$ZYNTHIAN_DATA_DIR/collections" ]; then
	mkdir "$ZYNTHIAN_DATA_DIR/collections"
fi

# Create installed packages directory with the installed packages inside
if [ ! -d "$ZYNTHIAN_CONFIG_DIR/packages" ]; then
	create_installed_packages.sh
fi

# Create directories and symlinks for Hydrogen soundfonts
if [ ! -d "$ZYNTHIAN_DATA_DIR/soundfonts/hydrogen" ]; then
	mkdir "$ZYNTHIAN_DATA_DIR/soundfonts/hydrogen"
fi
if [ ! -d "/usr/share/drmr" ]; then
	mkdir "/usr/share/drmr"
fi
if [ ! -L "/usr/share/drmr/drumkits" ]; then
	ln -s "$ZYNTHIAN_DATA_DIR/soundfonts/hydrogen" "/usr/share/drmr/drumkits"
fi
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/soundfonts/hydrogen" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/soundfonts/hydrogen"
fi
if [ ! -d "/usr/local/share/drmr" ]; then
	mkdir "/usr/local/share/drmr"
fi
if [ ! -L "/usr/local/share/drmr/drumkits" ]; then
	ln -s "$ZYNTHIAN_MY_DATA_DIR/soundfonts/hydrogen" "/usr/local/share/drmr/drumkits"
fi

# Move VPO3 soundfonts to own bank.
# This will break snapshots depending on these soundfonts,
# but it's "needed" to avoid too nested SFZ files.
if [ -d "$ZYNTHIAN_DATA_DIR/soundfonts/sfz/Other/VPO3-perf" ]; then
	mv "$ZYNTHIAN_DATA_DIR/soundfonts/sfz/Other/VPO3-perf" "$ZYNTHIAN_DATA_DIR/soundfonts/sfz/"
fi

# Create dir structure for UI file selector
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/files" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files"
fi
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/files/IRs" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/IRs"
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/Neural Models"
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/Tuning"
	if [ -d "$ZYNTHIAN_MY_DATA_DIR/files/mod-ui/" ]; then
		mv $ZYNTHIAN_MY_DATA_DIR/files/mod-ui/* $ZYNTHIAN_MY_DATA_DIR/files/IRs
		rm -rf "$ZYNTHIAN_MY_DATA_DIR/files/mod-ui"
	fi
fi
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/files/IRs/deconvolved" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/IRs/deconvolved"
fi
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/files/Samples" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/Samples"
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/Samples/Percussion"
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/Samples/One-Shot"
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/Samples/Loops"
fi
if [ -L "$ZYNTHIAN_MY_DATA_DIR/files/Samples/capture" ]; then
	rm "$ZYNTHIAN_MY_DATA_DIR/files/Samples/capture"
fi
# Create audio data dir and soft-link capture as a subdir inside
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/files/Audio" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/Audio"
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/Audio/Tracks"
	ln -s "$ZYNTHIAN_MY_DATA_DIR/capture" "$ZYNTHIAN_MY_DATA_DIR/files/Audio/capture"
fi
# Manage old audio folder
if [ -d "$ZYNTHIAN_MY_DATA_DIR/audio" ]; then
	if [ -L "$ZYNTHIAN_MY_DATA_DIR/audio/capture" ]; then
		rm -rf "$ZYNTHIAN_MY_DATA_DIR/audio/capture"
	fi
	mv $ZYNTHIAN_MY_DATA_DIR/audio/* "$ZYNTHIAN_MY_DATA_DIR/files/Audio"
	rm -rf "$ZYNTHIAN_MY_DATA_DIR/audio"
fi
# Create my-data MIDI folder
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/files/Midi" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/Midi"
fi
# Remove factory mid files from my-data folder
if [ -f "$ZYNTHIAN_MY_DATA_DIR/files/Midi/Bladerunner-1.mid" ]; then
	rm -f "$ZYNTHIAN_MY_DATA_DIR/files/Midi/Bladerunner-1.mid"
	rm -f "$ZYNTHIAN_MY_DATA_DIR/files/Midi/House In RTP.mid"
	rm -f "$ZYNTHIAN_MY_DATA_DIR/files/Midi/Money_for_nothing.mid"
	rm -f "$ZYNTHIAN_MY_DATA_DIR/files/Midi/roland_take5.mid"
	rm -f "$ZYNTHIAN_MY_DATA_DIR/files/Midi/useless.mid"
fi

# Create Midi Capture soft link
if [ ! -L "$ZYNTHIAN_MY_DATA_DIR/files/Midi/capture" ]; then
	ln -s "$ZYNTHIAN_MY_DATA_DIR/capture" "$ZYNTHIAN_MY_DATA_DIR/files/Midi/capture"
fi
# Create Midi patterns subdir
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/files/Midi/patterns" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/Midi/patterns"
fi

# Create soft links for puredata and SFZ samples
if [ ! -L "$ZYNTHIAN_MY_DATA_DIR/files/Samples/puredata" ]; then
	ln -s $ZYNTHIAN_MY_DATA_DIR/presets/puredata $ZYNTHIAN_MY_DATA_DIR/files/Samples
fi
if [ ! -L "$ZYNTHIAN_MY_DATA_DIR/files/Samples/sfz" ]; then
	ln -s $ZYNTHIAN_MY_DATA_DIR/soundfonts/sfz $ZYNTHIAN_MY_DATA_DIR/files/Samples
fi
if [ ! -L "$ZYNTHIAN_MY_DATA_DIR/files/Samples/hydrogen" ]; then
	ln -s $ZYNTHIAN_MY_DATA_DIR/soundfonts/hydrogen $ZYNTHIAN_MY_DATA_DIR/files/Samples/hydrogen
fi

# Move zynseq patterns to files
if [ -d "$ZYNTHIAN_MY_DATA_DIR/zynseq/patterns" ]; then
	mv "$ZYNTHIAN_MY_DATA_DIR/zynseq/patterns" "$ZYNTHIAN_MY_DATA_DIR/files/Patterns"
	#rm -rf "$ZYNTHIAN_MY_DATA_DIR/zynseq"
fi
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/files/Patterns" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/files/Patterns"
fi

# Create preset-favorites if needed
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/preset-favorites" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/preset-favorites"
fi

# Create presets directory for SysEx if needed
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/presets/sysex" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/presets/sysex"
fi

# Create presets directory symlink for TAL-U-NO-LX if needed
if [ ! -L "$ZYNTHIAN_MY_DATA_DIR/presets/TAL-U-No-LX" ]; then
	ln -s "/root/.toguaudioline/TAL-U-No-LX/presets" "$ZYNTHIAN_MY_DATA_DIR/presets/TAL-U-No-LX"
fi

# Create directory for JV880 emulator (ROM firmware & presets)
if [ ! -d "/root/.config/JV880" ]; then
  mkdir "/root/.config/JV880"
fi

# Ensure Odin2 banks directory does exist
sbdir="/root/.local/share/odin2/Soundbanks"
if [ ! -d "$sbdir" ]; then
	mkdir -p "$sbdir"
fi

# Fix Helm config
if [ ! -d "/root/.helm" ]; then
	mkdir "/root/.helm"
fi
if [ ! -f "/root/.helm/Helm.config" ]; then
echo '{
	"synth_version": "0.9.0",
	"day_asked_for_payment": 19989,
	"should_ask_for_payment": false,
	"animate_widgets": false
}' > "/root/.helm/Helm.config"
fi

# Fix ZynAddSubFX config & presets directories
if [ -L "/usr/local/share/zynaddsubfx" ]; then
	rm -f "/usr/local/share/zynaddsubfx"
fi
if [ -L "$ZYNTHIAN_MY_DATA_DIR/zynbanks" ]; then
	rm -f "$ZYNTHIAN_MY_DATA_DIR/zynbanks"
fi
if [ -d "$ZYNTHIAN_MY_DATA_DIR/presets/zynaddsubfx/XMZ" ]; then
	rm -rf "$ZYNTHIAN_MY_DATA_DIR/presets/zynaddsubfx/XMZ"
fi
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/presets/zynaddsubfx/banks" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/presets/zynaddsubfx/banks"
fi
if [ ! -d "$ZYNTHIAN_MY_DATA_DIR/presets/zynaddsubfx/presets" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/presets/zynaddsubfx/presets"
fi
# Update presets from zynthian-data repository
cp -nr $ZYNTHIAN_DATA_DIR/presets/zynaddsubfx/banks/* /usr/share/zynaddsubfx/banks

# Fix/Setup MOD-UI pedalboards directory: create dirs & symlinks, copy pedalboards ...
if [ -d "$ZYNTHIAN_MY_DATA_DIR/mod-pedalboards" ]; then
	mkdir "$ZYNTHIAN_MY_DATA_DIR/presets/mod-ui"
	mv "$ZYNTHIAN_MY_DATA_DIR/mod-pedalboards" "$ZYNTHIAN_MY_DATA_DIR/presets/mod-ui/pedalboards"
fi
cp -na $ZYNTHIAN_DATA_DIR/presets/mod-ui/pedalboards/*.pedalboard $ZYNTHIAN_MY_DATA_DIR/presets/mod-ui/pedalboards
rm -f "/root/.pedalboards"
ln -s "$ZYNTHIAN_MY_DATA_DIR/presets/mod-ui/pedalboards" "/root/.pedalboards"

# Fix/Setup MOD-UI lv2 presets directory
if [ -d "/root/.lv2" ] && [ ! -L "/root/.lv2" ]; then
	mv /root/.lv2/* $ZYNTHIAN_PLUGINS_DIR/lv2-presets 2>/dev/null; true
	rm -rf "/root/.lv2"
	ln -s "$ZYNTHIAN_PLUGINS_DIR/lv2-presets" "/root/.lv2"
fi

# Fix/Setup setbfree user config directory
if [ -d "$ZYNTHIAN_MY_DATA_DIR/setbfree" ]; then
	mv "$ZYNTHIAN_MY_DATA_DIR/setbfree" $ZYNTHIAN_CONFIG_DIR
fi

# Fix LV2 Plugins
if [ -d "$ZYNTHIAN_PLUGINS_DIR/lv2/b_whirl" ]; then
	rm -rf "$ZYNTHIAN_PLUGINS_DIR/lv2/b_whirl.lv2"
	mv "$ZYNTHIAN_PLUGINS_DIR/lv2/b_whirl" "$ZYNTHIAN_PLUGINS_DIR/lv2/b_whirl.lv2"
fi
if [ -d "$ZYNTHIAN_PLUGINS_DIR/lv2/b_synth" ]; then
	rm -rf "$ZYNTHIAN_PLUGINS_DIR/lv2/b_synth.lv2"
	mv "$ZYNTHIAN_PLUGINS_DIR/lv2/b_synth" "$ZYNTHIAN_PLUGINS_DIR/lv2/b_synth.lv2"
fi

# Fix LV2 Presets
if [ -d "$ZYNTHIAN_PLUGINS_DIR/lv2/amsynth.lv2" ]; then
	sed -i -- 's/a pset\:bank/a pset\:Bank/g' $ZYNTHIAN_PLUGINS_DIR/lv2/amsynth.lv2/*.ttl
fi
if [ -d "$ZYNTHIAN_PLUGINS_DIR/lv2/dexed.lv2" ]; then
	sed -i -- 's/a pset\:bank/a pset\:Bank/g' $ZYNTHIAN_PLUGINS_DIR/lv2/dexed.lv2/*.ttl
fi
sed -i -- 's/a pset\:bank/a pset\:Bank/g' $ZYNTHIAN_PLUGINS_DIR/lv2-presets/*/*.ttl

# Link system installed SF2 fonts
ln -s "/usr/share/sounds/sf2/FluidR3_GM.sf2" "$ZYNTHIAN_DATA_DIR/soundfonts/sf2" 2>/dev/null || true
ln -s "/usr/share/sounds/sf2/FluidR3_GS.sf2" "$ZYNTHIAN_DATA_DIR/soundfonts/sf2" 2>/dev/null || true
ln -s "/usr/share/sounds/sf2/TimGM6mb.sf2" "$ZYNTHIAN_DATA_DIR/soundfonts/sf2" 2>/dev/null || true

# Link FluidPlug SF2s for using normally with FluidSynth
cd $ZYNTHIAN_PLUGINS_DIR/lv2
for d in AirFont320* AVL_Drumkits_Perc* Black_Pearl* Fluid* Red_Zeppelin*; do
	name=${d%.*}
	dest=$ZYNTHIAN_DATA_DIR/soundfonts/sf2/$name.sf2
	if [[ ( ! -L "$dest") && ( $name != "FluidGM" ) ]]; then
		echo "Linking $name.sf2 ..."
		ln -s "$ZYNTHIAN_PLUGINS_DIR/lv2/$d/FluidPlug.sf2" "$dest"
	fi
done

# Create and link emulator ROM directories
roms_dir="$ZYNTHIAN_SW_DIR/filebrowser/root/roms"
tus_dir="/root/.local/share/The Usual Suspects"
if [ ! -d "/root/.config/JV880" ]; then
	mkdir -p "/root/.config/JV880"
fi
if [ ! -d "$tus_dir/Osirus/roms" ]; then
	mkdir -p "$tus_dir/Osirus/roms"
fi
if [ ! -d "$tus_dir/OsTIrus/roms" ]; then
	mkdir -p "$tus_dir/OsTIrus/roms"
fi
if [ ! -d "$tus_dir/Vavra/roms" ]; then
	mkdir -p "$tus_dir/Vavra/roms"
fi
if [ ! -d "$tus_dir/Xenia/roms" ]; then
	mkdir -p "$tus_dir/Xenia/roms"
fi
if [ ! -d "$roms_dir" ]; then
	mkdir -p "$roms_dir"
fi
if [ ! -L "$roms_dir/JV880" ]; then
	ln -s "/root/.config/JV880" "$roms_dir/JV880"
fi
if [ ! -L "$roms_dir/Osirus" ]; then
	ln -s "$tus_dir/Osirus/roms" "$roms_dir/Osirus"
fi
if [ ! -L "$roms_dir/OsTIrus" ]; then
	ln -s "$tus_dir/OsTIrus/roms" "$roms_dir/OsTIrus"
fi
if [ ! -L "$roms_dir/Vavra" ]; then
	ln -s "$tus_dir/Vavra/roms" "$roms_dir/Vavra"
fi
if [ ! -L "$roms_dir/Xenia" ]; then
	ln -s "$tus_dir/Xenia/roms" "$roms_dir/Xenia"
fi

# Copy PD binary libraries
cp -a $ZYNTHIAN_DATA_DIR/puredata/pd-externals-arm64/* /usr/local/lib/pd-externals

# Copy custom TTL files
cd "$ZYNTHIAN_DATA_DIR/lv2-custom"
for d in */; do
	cd "$ZYNTHIAN_DATA_DIR/lv2-custom/$d"
	if [ -d "/usr/lib/lv2/$d" ]; then
		cp -a * "/usr/lib/lv2/$d"
	elif [ -d "/usr/local/lib/lv2/$d" ]; then
		cp -a * "/usr/local/lib/lv2/$d"
	elif [ -d "$ZYNTHIAN_PLUGINS_DIR/lv2/$d" ]; then
		cp -a * "$ZYNTHIAN_PLUGINS_DIR/lv2/$d"
	fi
done

run_flag_actions

#------------------------------------------------------------------------------

if [[ $pull_errors -gt 0 ]]; then
	echo "ERROR: Can't pull $pull_errors repositories!"
	exit 1
fi

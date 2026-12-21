#!/bin/bash
#******************************************************************************
# ZYNTHIAN PROJECT: Migrate SF2 collection to category folders
#
# + Moves the "Zynthian Factory SF2s" files (old flat layout) to category folders
# + Moves the soundfonts from the FluidPlug & AVL drums LV2 plugins to category
#   folders and removes the plugins. FluidSynth plays these soundfonts.
# + Links the system GM soundfonts in the "General MIDI" folder
#
# It's done on the device, so users don't need to update the (big) SF2 package.
# It can be run many times: it only does what is still pending.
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

sf2_dir="$ZYNTHIAN_DATA_DIR/soundfonts/sf2"
lv2_dir="$ZYNTHIAN_PLUGINS_DIR/lv2"

# Move a file to a category folder, if it's in the source path and not yet in the destination
# $1 => Source path, $2 => Destination path, relative to the SF2 folder
move_sf2() {
	local dest="$sf2_dir/$2"
	if [[ -f "$1" && ! -L "$1" && ! -e "$dest" ]]; then
		echo "Moving soundfont '$1' => '$dest' ..."
		mkdir -p "$(dirname "$dest")"
		mv "$1" "$dest"
	fi
}

mkdir -p "$sf2_dir"

#------------------------------------------------------------------------------
# Factory SF2s: flat layout => category folders
#------------------------------------------------------------------------------

factory_sf2s=(
	"Bass:ACBass.sf2" "Bass:Bassguitars.sf2" "Bass:Bindo_FingeredBass.sf2" "Bass:BluesBzz.sf2"
	"Bass:BuenosBassSlides.sf2" "Bass:d10 TEK bass.sf2" "Bass:Dirty Sub.sf2" "Bass:Dx7 velobass - VS.sf2"
	"Bass:JAzz BAzz.sf2" "Bass:Juno FilterBass .sf2" "Bass:Moogbazz.sf2" "Bass:Naturally Decaying B-Guitars.sf2"
	"Bass:Roland Novation Bass.sf2" "Bass:Squierbass.sf2"
	"Guitars:Acoustic Guitars.sf2" "Guitars:Djents.sf2" "Guitars:Expressive Acoustic Guitar.sf2"
	"Guitars:Funky Guitars.sf2" "Guitars:Guitars Universal 1.4.sf2" "Guitars:Heavy Guitars.sf2"
	"Guitars:Jazz Guitars.sf2" "Guitars:Nylon Guitar.sf2" "Guitars:Stratocaster.sf2" "Guitars:Valve OD Guitar.sf2"
	"Pianos:Dsix Magic.sf2" "Pianos:DX7 Wurlitzer.sf2" "Pianos:Fazioli Grand.sf2" "Pianos:FM Piano.sf2"
	"Pianos:Full Grands.sf2" "Pianos:Giga Piano.sf2" "Pianos:jRhodes4.sf2" "Pianos:Kawai Upright Piano.sf2"
	"Organs:BookerT.sf2" "Organs:Dance Organs.sf2" "Organs:Oberheim OB-3.sf2" "Organs:Pipe Organ.sf2"
	"Synths:Acid SQ Neutral.sf2" "Synths:Analog Saw.sf2" "Synths:Beeper.sf2" "Synths:Dance Trance.sf2"
	"Synths:FM Modulator.sf2" "Synths:ModSynth_R1.sf2" "Synths:ModSynth_R1.yml" "Synths:Perfect Sine.sf2"
	"Synths:Prophet Killer.sf2" "Synths:Super Saw 1.sf2" "Synths:Super Saw 2.sf2" "Synths:Super Saw 3.sf2"
	"Synths:Synth Samples.sf2" "Synths:VintageDreamsWaves-v2.sf2"
	"Drums:Hip Hop Combo.sf2"
)
for item in "${factory_sf2s[@]}"; do
	fname="${item#*:}"
	move_sf2 "$sf2_dir/$fname" "${item%%:*}/$fname"
done

#------------------------------------------------------------------------------
# Soundfonts from LV2 plugins => category folders. The plugins are removed.
#------------------------------------------------------------------------------

# FluidPlug => "bundle:destination". FluidGM is the system's FluidR3_GM.sf2 (linked below).
fluidplug_sf2s=(
	"AirFont320:General MIDI/AirFont320.sf2"
	"FluidBass:Bass/FluidBass.sf2"
	"FluidBrass:Brass/FluidBrass.sf2"
	"FluidChromPerc:Percussion/FluidChromPerc.sf2"
	"FluidDrums:Drums/FluidDrums.sf2"
	"FluidEnsemble:Strings/FluidEnsemble.sf2"
	"FluidEthnic:Ethnic/FluidEthnic.sf2"
	"FluidGuitars:Guitars/FluidGuitars.sf2"
	"FluidOrgans:Organs/FluidOrgans.sf2"
	"FluidPercussion:Percussion/FluidPercussion.sf2"
	"FluidPianos:Pianos/FluidPianos.sf2"
	"FluidPipes:Woodwinds/FluidPipes.sf2"
	"FluidReeds:Woodwinds/FluidReeds.sf2"
	"FluidSoundFX:Sound FX/FluidSoundFX.sf2"
	"FluidStrings:Strings/FluidStrings.sf2"
	"FluidSynthFX:Synths/FluidSynthFX.sf2"
	"FluidSynthLeads:Synths/FluidSynthLeads.sf2"
	"FluidSynthPads:Synths/FluidSynthPads.sf2"
	"AVL_Drumkits_Perc:Percussion/AVL_Drumkits_Perc.sf2"
	"Black_Pearl_4A:Drums/Black_Pearl_4A.sf2"
	"Black_Pearl_4B:Drums/Black_Pearl_4B.sf2"
	"Black_Pearl_5:Drums/Black_Pearl_5.sf2"
	"Red_Zeppelin_4:Drums/Red_Zeppelin_4.sf2"
	"Red_Zeppelin_5:Drums/Red_Zeppelin_5.sf2"
)
for item in "${fluidplug_sf2s[@]}"; do
	bundle="${item%%:*}"
	move_sf2 "$lv2_dir/$bundle.lv2/FluidPlug.sf2" "${item#*:}"
	# Old link to the plugin's soundfont
	if [[ -L "$sf2_dir/$bundle.sf2" ]]; then
		rm -f "$sf2_dir/$bundle.sf2"
	fi
done

# AVL drums => "soundfont in bundle:destination". Black Pearl & Red Zeppelin kits are in FluidPlug too.
avldrums_sf2s=(
	"Blonde_Bop_LV2.sf2:Drums/Blonde_Bop.sf2"
	"Blonde_Bop_HR_LV2.sf2:Drums/Blonde_Bop_HotRod.sf2"
	"Buskmans_Holiday_LV2.sf2:Percussion/Buskmans_Holiday.sf2"
)
for item in "${avldrums_sf2s[@]}"; do
	move_sf2 "$lv2_dir/avldrums.lv2/${item%%:*}" "${item#*:}"
done

# Remove the plugins, but only after their soundfonts are in place
for item in "${fluidplug_sf2s[@]}"; do
	bundle="${item%%:*}"
	if [[ -d "$lv2_dir/$bundle.lv2" && -f "$sf2_dir/${item#*:}" ]]; then
		echo "Removing plugin $bundle.lv2 ..."
		rm -rf "$lv2_dir/$bundle.lv2"
	fi
done
if [[ -d "$lv2_dir/FluidGM.lv2" && -f "/usr/share/sounds/sf2/FluidR3_GM.sf2" ]]; then
	echo "Removing plugin FluidGM.lv2 ..."
	rm -rf "$lv2_dir/FluidGM.lv2"
fi
avldrums_ok="yes"
for item in "${avldrums_sf2s[@]}"; do
	[[ -f "$sf2_dir/${item#*:}" ]] || avldrums_ok="no"
done
if [[ -d "$lv2_dir/avldrums.lv2" && "$avldrums_ok" == "yes" ]]; then
	echo "Removing plugin avldrums.lv2 ..."
	rm -rf "$lv2_dir/avldrums.lv2"
fi

#------------------------------------------------------------------------------
# System GM soundfonts => "General MIDI" folder
#------------------------------------------------------------------------------

mkdir -p "$sf2_dir/General MIDI"
for fname in FluidR3_GM.sf2 FluidR3_GS.sf2 TimGM6mb.sf2; do
	sf2_fpath="/usr/share/sounds/sf2/$fname"
	[[ -f "$sf2_fpath" ]] || continue
	if [[ -L "$sf2_dir/$fname" ]]; then
		rm -f "$sf2_dir/$fname"
	fi
	if [[ ! -e "$sf2_dir/General MIDI/$fname" ]]; then
		ln -s "$sf2_fpath" "$sf2_dir/General MIDI/$fname"
	fi
done

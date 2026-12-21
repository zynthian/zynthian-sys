#!/bin/bash
#******************************************************************************
# ZYNTHIAN PROJECT: Migrate Hydrogen drumkits to category folders
#
# + Moves the "Hydrogen Drumkits" package kits (old flat layout) to category
#   folders: Drum Machines, Drums, Percussion.
# + Regenerates the Fabla & DrMr LV2 presets, as they hold the kit paths.
#
# It's done on the device, so users don't need to update the (big) Hydrogen
# Drumkits package. It can be run many times: it only does what is still pending.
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

hydrogen_dir="$ZYNTHIAN_DATA_DIR/soundfonts/hydrogen"

# Package kits => "Category:Kit dir"
package_kits=(
	"Drums:Audiophob" "Drums:BJA_Pacific" "Drums:ColomboAcousticDrumkit" "Drums:DeathMetal"
	"Drums:Ensoniq_ASRX_Acoustic_fullKit" "Drums:GMkit" "Drums:GMRock 4 Alesis Nitromesh" "Drums:GMRockKit"
	"Drums:Ianhall_SampleSetKit" "Drums:K-27_Trash_Kit" "Percussion:circAfrique v4"
	"Percussion:Drumkit excepcional" "Percussion:ErnysPercussion" "Percussion:Gimme A Hand 1.0"
	"Drum Machines:3355606kit" "Drum Machines:Ace-Tone_Rhythm_AceKit" "Drum Machines:Ace-Tone_Rhythm_PlusKit"
	"Drum Machines:Akai_MPC-XKit" "Drum Machines:Akai_XE8Kit" "Drum Machines:Akai_XR10_LatinyKit"
	"Drum Machines:Akai_XR10Kit" "Drum Machines:Alesis_D4FX_fullKit" "Drum Machines:Alesis_DM5_circle_fullKit"
	"Drum Machines:Alesis_DM5_eclecticKit" "Drum Machines:Alesis_DM5_future_fullKit"
	"Drum Machines:Alesis_DM5_ghazal_fullKit" "Drum Machines:Alesis_DM5_space_fullKit"
	"Drum Machines:Alesis_HR16_chaserKit" "Drum Machines:Alesis_HR16_power_fullKit"
	"Drum Machines:Alesis_HR16_skins_fullKit" "Drum Machines:Alesis_HR16_wimpyKit"
	"Drum Machines:Alesis_SR16Kit" "Drum Machines:Altemark_gameboy-lsdjKit" "Drum Machines:Bdu_Roland_TR606Kit"
	"Drum Machines:Blackie666_8bitKit" "Drum Machines:Boss DR-110" "Drum Machines:Boss_DR-660_taxman_fullKit"
	"Drum Machines:Boss_DR-660_zapman_fullKit" "Drum Machines:Boss_DR110_fullKit"
	"Drum Machines:Boss_DR202_altaira_fullKit" "Drum Machines:Boss_DR202_sainthoodKit"
	"Drum Machines:Boss_DR202_zaphod_fullKit" "Drum Machines:Boss_DR220CKit"
	"Drum Machines:Boss_DR550_cymbaleKit" "Drum Machines:Boss_DR550_djKit" "Drum Machines:Casio_MT500Kit"
	"Drum Machines:Casio_MT800Kit" "Drum Machines:Casio_PT30Kit" "Drum Machines:Casio_PT80Kit"
	"Drum Machines:Casio_RAP1Kit" "Drum Machines:Casio_RZ3Kit" "Drum Machines:Cheetah_MD16_fullKit"
	"Drum Machines:Classic-626" "Drum Machines:Denon CRB-90" "Drum Machines:EasternHop-1"
	"Drum Machines:EKO_RhythmboxKit" "Drum Machines:ElectricEmpireKit"
	"Drum Machines:Electro_Harmonix_Drm15-32Kit" "Drum Machines:Emu_Drumulator-altKit"
	"Drum Machines:Emu_DrumulatorKit" "Drum Machines:Emu_E-drumKit" "Drum Machines:Emu_Sp12Kit"
	"Drum Machines:Ensoniq_ASRX_Electro_fullKit" "Drum Machines:Fairlight_CMI-iix_fullKit"
	"Drum Machines:FarfisaKit" "Drum Machines:Fricke_MFB5x2Kit" "Drum Machines:Hammond_Autovari22Kit"
	"Drum Machines:Hammond_DPM48Kit" "Drum Machines:HardElectro1" "Drum Machines:HipHop-1"
	"Drum Machines:HipHop-2" "Drum Machines:Jovica_Tonic_fullKit" "Drum Machines:Kawai_R100Kit"
	"Drum Machines:Kawai_R50_fullKit" "Drum Machines:Kawai_XD5Kit" "Drum Machines:Korg_DDD1Kit"
	"Drum Machines:Korg_DDD5Kit" "Drum Machines:Korg_DDM110Kit" "Drum Machines:Korg_KPR77Kit"
	"Drum Machines:Korg_M1Kit" "Drum Machines:Korg_Minipops35Kit" "Drum Machines:Korg_Minipops7Kit"
	"Drum Machines:Korg_MS20+EMS_VCS3Kit" "Drum Machines:Korg_SR120Kit" "Drum Machines:Korg_TXKit"
	"Drum Machines:Korg_WavestationKit" "Drum Machines:Korg_x5_fullKit" "Drum Machines:TR808EmulationKit"
)

[[ -d "$hydrogen_dir" ]] || exit 0

moved=0
for item in "${package_kits[@]}"; do
	src="$hydrogen_dir/${item#*:}"
	dest="$hydrogen_dir/${item%%:*}/${item#*:}"
	if [[ -d "$src" && ! -L "$src" && ! -e "$dest" ]]; then
		echo "Moving drumkit '$src' => '$dest' ..."
		mkdir -p "$(dirname "$dest")"
		mv "$src" "$dest"
		moved=$((moved + 1))
	fi
done

# Fabla & DrMr presets point to the kit paths => regenerate them
if [[ $moved -gt 0 ]]; then
	"$ZYNTHIAN_SYS_DIR/sbin/generate_lv2_presets_hydrogen2fabla.py"
	"$ZYNTHIAN_SYS_DIR/sbin/generate_lv2_presets_DrMr.py"
	pushd "$ZYNTHIAN_UI_DIR/zyngine" > /dev/null
	./zynthian_lv2.py presets "http://www.openavproductions.com/fabla" "http://github.com/nicklan/drmr"
	popd > /dev/null
fi

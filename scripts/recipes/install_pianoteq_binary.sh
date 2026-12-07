#!/bin/bash

# This script is designed to work with the different
# versions of Pianoteq binary packages. It tries to be
# as general as possible, not relying on fixed dir/filenames.
# It should work with Stage,Standard and Pro versions 6.X and
# i hope 7.X too, when available ;-)

pack_fpath=$1

cd $ZYNTHIAN_SW_DIR

# Save current version, deleting the older one
if [ -f pianoteq/pianoteq ]; then
	rm -rf pianoteq.old
	mv pianoteq pianoteq.old
else
	rm -rf pianoteq
fi

if [ ${MACHINE_HW_NAME} = "armv7l" ]; then
	bindir="arm-32bit"
elif [ ${MACHINE_HW_NAME} = "aarch64" ]; then
	bindir="arm-64bit"
elif [ ${MACHINE_HW_NAME} = "x86_64" ]; then
	bindir="x86-64bit"
fi

# Uncompress new binary package and delete unused files
if [[ "$pack_fpath" == *.tar.xz ]]; then
    tar -xJf "$pack_fpath" --wildcards \*/$bindir \*/Documentation \*/README_LINUX.txt \*/Licence.rtf
else
	7z x "$pack_fpath" \*/$bindir \*/Documentation \*/README_LINUX.txt \*/Licence.rtf
fi
mv Pianoteq* pianoteq

# Create symlink to binary
cd pianoteq
ln -s "$(find $bindir -type f -path "*/Pianoteq*" ! -name "*.*" -print -quit)" pianoteq

# Delete old LV2 plugin
rm -rf $ZYNTHIAN_PLUGINS_DIR/lv2/Pianoteq*.lv2

# Zynthian's order for Pianoteq 9's LV2 parameters (the rows and order of the native engine's pt_ctrl_map), as data
# beside Modartt's bundle, which stays as shipped: a bundle that names the plugin and declares none of its own, so no
# menu lists anything more. plugin-hostd (the daemon's LV2_PATH holds Zynthian's directory) merges it into the plugin.
rm -rf "$ZYNTHIAN_PLUGINS_DIR/lv2/zynthian-pianoteq-layout.lv2"
cp -a "$ZYNTHIAN_SYS_DIR/config/lv2/zynthian-pianoteq-layout.lv2" "$ZYNTHIAN_PLUGINS_DIR/lv2/"

# Check installation result:
if [ -L "$ZYNTHIAN_SW_DIR/pianoteq/pianoteq" ]; then
	echo "Pianoteq Installed Successfully!"
else
	echo "Pianoteq Installation Failed!"
fi

exit

#----------------------------------------------------------
# Don't install Pianoteq LV2 to avoid confusion
#----------------------------------------------------------

# Create symlink to LV2 plugin directory.
ln -s $ZYNTHIAN_SW_DIR/pianoteq/$armdir/*.lv2 $ZYNTHIAN_PLUGINS_DIR/lv2

# Generate LV2 presets (Pianoteq >= v7.2.1)
if [[ "$VIRTUALIZATION" == "none" ]]; then
	version=$(./pianoteq --version | cut -d' ' -f4)
	if [[ $version > "7.2.0" ]]; then
		rm -rf $ZYNTHIAN_MY_DATA_DIR/presets/lv2/"Pianoteq 7 "*"-factory-presets"*.lv2
		./pianoteq --export-lv2-presets $ZYNTHIAN_MY_DATA_DIR/presets/lv2
	fi
fi

#----------------------------------------------------------

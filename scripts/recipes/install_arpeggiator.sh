#!/bin/bash

# MOD Arpeggiator (LV2) => /usr/local/lib/lv2/mod-arpeggiator.lv2

cd $ZYNTHIAN_PLUGINS_SRC_DIR
rm -rf "mod-arpeggiator-lv2" "arpeggiator_LV2"

# Old Bram Giesen arpeggiator (same "Arpeggiator" name, buggy MIDI input) => remove it
rm -rf "$ZYNTHIAN_PLUGINS_DIR/lv2/bg-arpeggiator.lv2"

git clone https://github.com/mod-audio/mod-arpeggiator-lv2
cd mod-arpeggiator-lv2
make -j3
make install
cd ..

rm -rf "mod-arpeggiator-lv2"

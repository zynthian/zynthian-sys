# Jack2

cd $ZYNTHIAN_SW_DIR

SW_DIR="jack2"
if [ -d "$SW_DIR" ]; then
	rm -rf "$SW_DIR"
fi

git clone --branch v1.9.22 https://github.com/jackaudio/jack2.git $SW_DIR
# Python 3.13 (trixie) has no 'imp' module and jack2's bundled waf (2.0.12) imports it. Use the module that replaces
# it; the line does nothing on a jack2 whose waf no longer imports imp (the waf in jack2 develop does not).
sed -i 's/^import os, re, imp, sys/import os, re, sys, types/; s/imp\.new_module(WSCRIPT_FILE)/types.ModuleType(WSCRIPT_FILE)/' $SW_DIR/waflib/Context.py
cd jack2
# jack2#1030: a client that dies without jack_client_close() leaves its mutexes in the metadata store until
# every client fails with "BDB2034 unable to allocate memory for mutex". Applied only to a source that does not
# have it yet, so a jack2 release that contains it builds as it is.
if git apply --check "$ZYNTHIAN_RECIPE_DIR/patches/jack2-metadata-reclaim-dead-clients.patch" 2>/dev/null; then
	git apply "$ZYNTHIAN_RECIPE_DIR/patches/jack2-metadata-reclaim-dead-clients.patch" || exit 1
fi
./waf configure
./waf build
./waf install 
./waf clean

cd ..
rm -rf "$SW_DIR"

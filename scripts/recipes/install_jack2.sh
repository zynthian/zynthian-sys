# Jack2

cd $ZYNTHIAN_SW_DIR

SW_DIR="jack2"
if [ -d "$SW_DIR" ]; then
	rm -rf "$SW_DIR"
fi

git clone --branch v1.9.21 https://github.com/jackaudio/jack2.git $SW_DIR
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

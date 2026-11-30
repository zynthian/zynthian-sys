#!/bin/bash

# File Browser listens on localhost only: webconf serves it at /filebrowser/, behind its login.
# "proxy" authentication: File Browser trusts the user named in the X-Webconf-User header,
# which only webconf sets (see zynthian-webconf/lib/filebrowser_proxy.py).

cd $ZYNTHIAN_SW_DIR/filebrowser
./filebrowser config set --auth.method=proxy --auth.header=X-Webconf-User >/dev/null
exec ./filebrowser -a 127.0.0.1 -p 8099 -b /filebrowser

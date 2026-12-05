#!/bin/bash

#------------------------------------------------------------------------------
# Load Environment Variables
#------------------------------------------------------------------------------

source "$ZYNTHIAN_SYS_DIR/scripts/zynthian_envars_extended.sh"

#------------------------------------------------------------------------------

if [[ "$1" != "webconf" ]]; then
	# Regenerate System SSH keys
	echo "Removing current system SSH keys..."
	rm -f /etc/ssh/ssh_host_*
	echo "Generating new system SSH keys..."
	#DEBIAN_FRONTEND=noninteractive /usr/sbin/dpkg-reconfigure openssh-server
	ssh-keygen -N "" -t rsa -f /etc/ssh/ssh_host_rsa_key
	ssh-keygen -N "" -t dsa -f /etc/ssh/ssh_host_dsa_key
	ssh-keygen -N "" -t ecdsa -f /etc/ssh/ssh_host_ecdsa_key
	echo "Restarting SSH server ..."
	systemctl restart ssh
fi

# Delete webconf cookie secret for enforcing regeneration
echo "Removing current webconf cookie secret..."
echo "A new webconf cookie secret will be generated on next request."
rm -f "$ZYNTHIAN_CONFIG_DIR/webconf_cookie_secret.txt"

# Regenerate SSL certificate for Webconf
SSL_CERT_DIR="$ZYNTHIAN_DIR/zynthian-webconf/cert"
if [ -d "$SSL_CERT_DIR" ]; then
	echo "Removing current SSL certificate..."
	rm -f $SSL_CERT_DIR/*
else
	mkdir $SSL_CERT_DIR
fi
# New local CA + server certificate signed by it (see zynthian-webconf/lib/tls_cert.py)
TLS_CERT_SCRIPT="$ZYNTHIAN_DIR/zynthian-webconf/lib/tls_cert.py"
if [ -f "$TLS_CERT_SCRIPT" ] && python3 "$TLS_CERT_SCRIPT" --force; then
	echo "Generated new local CA & SSL certificate."
else
	echo "Generating new SSL certificate for 100 years..."
	openssl req -x509 -newkey rsa:4096 -keyout $SSL_CERT_DIR/key.pem -out $SSL_CERT_DIR/cert.pem -days 36500 -nodes \
		-subj "/CN=`hostname`.local" -addext "subjectAltName=DNS:`hostname`.local,DNS:`hostname`,DNS:localhost"
fi

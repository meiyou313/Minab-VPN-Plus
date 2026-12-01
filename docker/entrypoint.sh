#!/bin/sh
# Starts the core. The data folder is the volume /var/lib/minab-vpn-plus.
# The first start opens the panel and the proxy to the network
# (minab-vpn-plus-core -setup-server) and prints the logins.
set -eu

data=/var/lib/minab-vpn-plus
mkdir -p "$data"
if [ ! -f "$data/config.json" ]; then
  minab-vpn-plus-core -data-dir "$data" -setup-server=-
fi
exec minab-vpn-plus-core -plain -data-dir "$data"

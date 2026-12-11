#!/bin/sh
# Network of KL1/KL2, and on KL1 the Tailscale subnet router for remote access. Safe to run again.
# usage: infra/setup-kali.sh kl1|kl2   (as vmadmin, needs sudo)
set -eu
case ${1:-} in
  kl1) gw=192.168.110.4 ;;
  kl2) gw=192.168.120.4 ;;
  *) echo "usage: $0 kl1|kl2" >&2; exit 1 ;;
esac

# the course guide says .2, the template .1, LF1 really answers on .4
sudo nmcli con mod eth0 ipv4.gateway "$gw" ipv4.dns "$gw 9.9.9.9"
sudo nmcli con up eth0

[ "$1" = kl1 ] || exit 0
command -v tailscale >/dev/null || curl -fsSL https://tailscale.com/install.sh | sh
echo 'net.ipv4.ip_forward=1' | sudo tee /etc/sysctl.d/99-ts.conf >/dev/null
sudo sysctl -p /etc/sysctl.d/99-ts.conf
# first run prints a QR code to log in; approve both routes in the admin console afterwards
sudo tailscale up --ssh --qr --advertise-routes=192.168.110.0/24,192.168.120.0/24

#!/bin/sh
# Brings LM1 or LM2 to the state the project expects. Safe to run again.
# usage: infra/setup-lm.sh lm1|lm2   (as vmadmin, needs sudo)
set -eu
cd "$(dirname "$0")"

case ${1:-} in
  lm1) host=li264-vmLM1; domain=smartlearn.lan; packages="git age rsync" ;;
  lm2) host=li264-vmLM2; domain=smartlearn.dmz; packages="git make age rsync docker.io docker-compose-v2" ;;
  *) echo "usage: $0 lm1|lm2" >&2; exit 1 ;;
esac

# both VMs are clones of one template, so the address, gateway (.4 = LF1) and name have to be set per VM
changed=no
for pair in "netplan/$host.yaml:/etc/netplan/00-eth0.yaml" "netplan/01-eth1.yaml:/etc/netplan/01-eth1.yaml"; do
  src=${pair%%:*}; dst=${pair#*:}
  if ! sudo cmp -s "$src" "$dst"; then
    sudo install -m 600 "$src" "$dst"
    changed=yes
  fi
done
[ "$changed" = yes ] && sudo netplan apply

[ "$(hostname)" = "$host" ] || sudo hostnamectl set-hostname "$host"
sudo sed -i "s/^127\.0\.1\.1.*/127.0.1.1\t$host\t$host.$domain/" /etc/hosts

sudo apt-get update -qq
# shellcheck disable=SC2086
sudo apt-get install -y -qq $packages

if [ "$1" = lm1 ]; then
  # .gitmodules uses the ssh URL, LM1 has no GitHub key and only pulls
  git config --global url."https://github.com/".insteadOf git@github.com:
  [ -d ~/workspace/HF_SAII_f-ju-gothe ] || \
    git clone --recurse-submodules https://github.com/kcinay055679/HF_SAII_f-ju-gothe.git ~/workspace/HF_SAII_f-ju-gothe
else
  id -nG | grep -qw docker || sudo usermod -aG docker "$USER"
  [ -d ~/SAII_Zeiterfassung ] || git clone https://github.com/kcinay055679/SAII_Zeiterfassung.git ~/SAII_Zeiterfassung
fi
echo "$host ready"

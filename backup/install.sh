#!/bin/sh
# Installs age and the cron jobs from backup/README.md. Safe to run again.
# usage: backup/install.sh lm1              (prints LM1's pull key)
#        backup/install.sh lm2 '<pull key>'  (allows that key read-only on the backups)
set -eu
cd "$(dirname "$0")"
dir=$(pwd)

command -v age >/dev/null || { sudo apt-get update -qq && sudo apt-get install -y -qq age; }
mkdir -p ~/backups/zeiterfassung

add_cron() {
  crontab -l 2>/dev/null | grep -qF "$1" && return
  { crontab -l 2>/dev/null || true; echo "$1"; } | crontab -
}

case ${1:-} in
  lm2)
    add_cron "0 7-19,23 * * * $dir/backup-zeiterfassung.sh >> \$HOME/backups/backup.log 2>&1"
    if [ -n "${2:-}" ]; then
      line="restrict,command=\"rrsync -ro $HOME/backups/zeiterfassung\" $2"
      mkdir -p -m 700 ~/.ssh && touch ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys
      grep -qF "$2" ~/.ssh/authorized_keys || echo "$line" >> ~/.ssh/authorized_keys
    fi
    [ -s age-recipients.txt ] || echo "backup/age-recipients.txt missing, the backups fail until it's committed" >&2
    ;;
  lm1)
    mkdir -p -m 700 ~/.ssh
    [ -f ~/.ssh/backup_lm2 ] || ssh-keygen -q -t ed25519 -N '' -C backup@lm1 -f ~/.ssh/backup_lm2
    add_cron "15 7-19,23 * * * $dir/pull-backups.sh >> \$HOME/backups/pull.log 2>&1"
    echo "on LM2: backup/install.sh lm2 '$(cat ~/.ssh/backup_lm2.pub)'"
    ;;
  *) echo "usage: $0 lm1 | lm2 [pull key]" >&2; exit 1 ;;
esac
crontab -l

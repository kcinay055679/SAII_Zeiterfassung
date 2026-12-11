# infra

The VM side of the Smartlearn environment, so a fresh clone of the template ends up like ours. Network facts and why they are like this: `spec/NETWORK.md` in the project repo.

| Script | Runs on | Does |
| --- | --- | --- |
| `setup-lm.sh lm1` | LM1 | netplan (`192.168.110.60`, gateway LF1 `.4`), hostname, `git age rsync`, `insteadOf` for the ssh submodule URL, clone of the project repo |
| `setup-lm.sh lm2` | LM2 | netplan (`192.168.120.60`, gateway `.4`), hostname, `git make age rsync docker.io docker-compose-v2`, docker group, clone of this repo |
| `setup-kali.sh kl1` | KL1 | gateway and DNS `.4` via nmcli, Tailscale subnet router for both zones |
| `setup-kali.sh kl2` | KL2 | gateway and DNS `.4` via nmcli |

All scripts can run again, they only change what differs.

LM2 is a clone of LM1, so on a fresh one the address is wrong and it can't be reached over ssh. bootstrap in the Smartlearn console (no copy-paste there):

```
sudo sed -i 's/110\.1\b/120.4/;s/110/120/;s/\.lan/.dmz/' /etc/netplan/00-eth0.yaml && sudo netplan apply
```

then `git clone` and `setup-lm.sh lm2` over ssh.

Not in code, done by hand:

- Tailscale login on KL1 (QR code), approve both routes and set the tailnet ssh rule to `"action": "accept"` in the admin console
- laptop: `sudo tailscale up --accept-routes`, own ssh key into `~/.ssh/authorized_keys` on LM1, LM2, KL2
- sshd on KL2 enabled by hand
- LF1 (IPFire) is untouched, its defaults are what we need

# FirstRelay connect

FirstRelay pages volunteer firefighters and EMS from their county's dispatch radio: the tones that call them out reach
their phones in seconds. This repo is what a machine runs to join a county, published so you can read it first.

Using a coding agent? Point it at this repo and ask it to install FirstRelay: [AGENTS.md](AGENTS.md) is its step-by-step.

## Feeds and boxes

- **A box** listens to the county's paging channel (an SDR dongle, a line-in sound card, or trunk-recorder on the same
  machine) and sends the page itself. The join line below makes one.
- **A feed** is a machine already running trunk-recorder or SDRTrunk that sends its audio to its county's box over a
  WireGuard tunnel. FirstRelay sets feeds up with you by hand: install.sh takes `--as feeder`, but such an ask cannot
  be approved yet.

## Before you start

Debian 12 or 13 or Ubuntu 22.04 or 24.04, amd64 or arm64, with systemd, curl, sudo, 6 GB free under /var/lib, and the
county's FIPS code. [AGENTS.md](AGENTS.md#1-prerequisites) has a check for each.

## Join

```sh
curl -fsSL https://app.firstrelay.app/join | sh -s -- --as box --county <fips>
```

The hub serves [install.sh](install.sh) with two lines filled: `HUB` (its own address) and `COUNTIES` (the counties it
takes). Everything else is this file, byte for byte. Read it, or download it and run it with `sh`.

It makes this machine's own keys (their private halves never leave it), sends the hub the facts in
[docs/config.md](docs/config.md#join-ask) and shows a pairing code. Nothing installs until FirstRelay approves that code;
denied or unanswered for an hour, the machine is unchanged apart from the packages below. Approved, it ends with
`done: <box name> is on Status`; [AGENTS.md](AGENTS.md#3-verify) says how to check it runs, how updates work and what
each error means.

## What it installs and changes

Runs as root (it asks for `sudo`). On every machine: Debian packages from the system's own apt sources.

- **A feed** (by hand): the WireGuard config FirstRelay sends, as `/etc/wireguard/firstrelay.conf` (`wg-quick@firstrelay`).
- **A box:** `openssl curl git openssh-client cryptsetup-bin clevis clevis-luks wireguard-tools e2fsprogs`, `docker.io`
  when Docker is missing, and Debian's `tang` on a site box. Then:
  - `/usr/local/lib/firstrelay`: the release's files; `/etc/firstrelay`: its config and keys (mode 600).
  - `/var/lib/firstrelay-state.img` (4 GB, or the disk `--disk` names): an encrypted disk mounted at `/var/lib/firstrelay`,
    unlocked by the machine's TPM or the county's key servers. An already encrypted disk is refused, never wiped.
  - WireGuard tunnels `wg0` (to the hub) and `wg1` (to its feeds), in `/etc/wireguard`.
  - systemd units: `firstrelay-state.service`, `firstrelay-pager.service`, `firstrelay-bridge.service`, `firstrelay-update.service`, `firstrelay-update.timer`, `firstrelay-tang.socket`, `firstrelay-tang@.service`, and `wg-quick@wg0.service.d/firstrelay.conf`.
  - The pager and bridge run in Docker containers, pinned by digest; `firstrelay-update.timer` moves them to each
    signed release.

## Remove it

Ask FirstRelay to revoke the machine first, then:

```sh
# A box:
sudo systemctl disable --now firstrelay-state.service firstrelay-pager.service firstrelay-bridge.service firstrelay-update.service firstrelay-update.timer firstrelay-tang.socket wg-quick@wg0 wg-quick@wg1
sudo docker rm -f firstrelay-pager firstrelay-bridge
sudo rm -rf /usr/local/lib/firstrelay /etc/firstrelay /var/lib/firstrelay /var/lib/firstrelay-state.img /etc/wireguard/wg0.conf /etc/wireguard/wg1.conf
sudo rm -f /etc/systemd/system/firstrelay-state.service /etc/systemd/system/firstrelay-pager.service /etc/systemd/system/firstrelay-bridge.service /etc/systemd/system/firstrelay-update.service /etc/systemd/system/firstrelay-update.timer /etc/systemd/system/firstrelay-tang.socket /etc/systemd/system/firstrelay-tang@.service /etc/systemd/system/wg-quick@wg0.service.d/firstrelay.conf
sudo sed -i '/^firstrelay-state /d' /etc/crypttab
sudo systemctl daemon-reload
# A feed:
sudo systemctl disable --now wg-quick@firstrelay && sudo rm /etc/wireguard/firstrelay.conf
```

The packages stay; `apt remove` the ones you do not want.

## Hardware that works

- Any amd64 or arm64 machine on Debian 12 or 13 or Ubuntu 22.04 or 24.04: a Raspberry Pi 4 or 5 on 64-bit Raspberry Pi
  OS, a mini PC, a desktop beside a scanner, a VM.
- SDR dongles: RTL-SDR (install.sh also recognizes Airspy, HackRF and SDRplay).
- Line-in: a USB sound card fed the scanner's audio through an isolator.
- A feed: whatever already runs trunk-recorder or SDRTrunk.

## More

- [docs/config.md](docs/config.md): the box's config formats and the join request.
- [SECURITY.md](SECURITY.md): reporting a problem.
- Licence: [MIT](LICENSE).

This repo is generated from FirstRelay's main repo on each release; changes made here are overwritten.

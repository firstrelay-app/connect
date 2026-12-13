# AGENTS.md

Instructions for a coding agent (Claude Code, Codex, Cursor, Copilot, Gemini) asked to install FirstRelay from this repo.
Follow them in order and literally. Humans: [README.md](README.md) says the same in prose. Generated on each release
from FirstRelay's own repo: do not edit it here or open pull requests against it; email hello@firstrelay.app instead.

## What this is

FirstRelay pages volunteer firefighters and EMS from their county's dispatch radio. This repo is what a machine runs to
join a county as its **box**: it hears the paging channel, decodes the dispatch tones and sends the page to phones.

## Never

- Never paste, print, upload or commit anything under `/etc/firstrelay`, `/etc/wireguard` or `/run/firstrelay`, a key, or the
  recovery key. Nothing in this install needs you to read them.
- Never put call audio, dispatch text, unit IDs, addresses or anyone's name in an issue, a chat or an email.
- Never edit install.sh, the units or `/etc/firstrelay` by hand (section 4's one command edits trunk-recorder's config for
  you), and never rerun the install on a box that finished: ask for help.
- Never `curl | sh` a copy of install.sh from anywhere but the hub (`https://app.firstrelay.app/join`): this repo's copy names no hub and refuses to run.

## 1. Prerequisites

Run each check as written. Every one must print what it expects; fix any that does not before step 2.

### 1.1 A supported system

```sh
. /etc/os-release && echo "$ID $VERSION_ID"
```

Expect one of `debian 12`, `debian 13`, `ubuntu 22.04`, `ubuntu 24.04`. If not: this machine cannot be a box; use one that is.

### 1.2 amd64 or arm64

```sh
dpkg --print-architecture
```

Expect `amd64` or `arm64`. If not: this machine cannot be a box; use one that is.

### 1.3 systemd runs the machine

```sh
ps -p 1 -o comm=
```

Expect `systemd`. If not: a box needs systemd as PID 1; a container without it, or WSL1, will not do.

### 1.4 curl

```sh
command -v curl
```

Expect a path ending in `/curl`. If not: run `sudo apt-get install -y curl`.

### 1.5 The hub answers

```sh
curl -fsS -o /dev/null -w '%{http_code}\n' https://app.firstrelay.app/healthz
```

Expect `200`. If not: the machine's network, DNS or proxy: the box reaches the hub over HTTPS and WireGuard (UDP 51821), outbound only.

### 1.6 The packages install from apt

```sh
apt-cache policy clevis | grep Candidate
```

Expect `Candidate:` with a version, not `(none)`. If not: on Ubuntu, run `sudo add-apt-repository -y universe && sudo apt-get update`.

### 1.7 Docker, when present, is the system's

```sh
if command -v docker >/dev/null; then systemctl is-enabled docker.service; else echo absent; fi
```

Expect `enabled`, or `absent` (install.sh then installs `docker.io`). If not: Docker from snap has no `docker.service`; run `sudo snap remove docker` (install.sh then installs `docker.io`).

### 1.8 Room for the box

```sh
df --output=avail -BG /var/lib | tail -1 | tr -dc '0-9'
```

Expect a number of gigabytes, 6 or more. If not: free space on /var/lib: the state disk takes 4 GB and the release about 1.5 GB.

Also needed, which no command checks for you: `sudo` on this machine (a person may have to type its password), and the
radio: an RTL-SDR stick plugged straight into the machine (the install tunes it), a sound card fed the scanner's audio, or
trunk-recorder on this machine (it can stay: the box runs beside it). No county code: FirstRelay names the county when it
classifies the box.

## 2. Install

### 2.1 Who runs it

```sh
id -u; sudo -n true 2>/dev/null && echo sudo-ok
```

`0` (root) or `sudo-ok`: you run 2.2. Anything else: sudo wants a password, which you must never ask for or type.
Ask the person to run the 2.2 line in their own terminal and to tell you the last lines it prints; you do every other step.

### 2.2 The install line

Run it as written:

```sh
curl -fsSL https://app.firstrelay.app/join | sh -s -- --as box
```

It asks nothing, so it runs unattended. It runs up to an hour: if your tool ends commands sooner, run the same line with
` > firstrelay-install.log 2>&1 &` after it and read that file. It installs the packages (it says which), makes the
machine's own keys, joins the hub at once, sets the box up (a few minutes: the release is about 500 MB), then tunes the
radio stick, saying each step: `1. Found your radio`, `2. Finding the tower`, `3. Receiving` with the messages a
second it decodes, or that it waits for FirstRelay to name the county (it then tunes itself). It ends:

```text
  Joined as <box name>.

This box waits in intake: it pages nobody until FirstRelay classifies it to its county.
```

Exit status 0 with those lines is a finished install. Anything else: Troubleshooting.

## 3. Verify

Run each; every one must print what it expects.

### 3.1 Its units run

```sh
systemctl is-active wg-quick@fr-intake.service firstrelay-state.service firstrelay-registry.socket firstrelay-update.timer
```

Expect `active` four times.

### 3.2 The pager waits for FirstRelay

```sh
systemctl is-enabled firstrelay-pager.service
```

Expect `enabled` (it starts by itself once FirstRelay classifies the box).

### 3.3 Its state disk is encrypted

```sh
findmnt -n -o SOURCE /var/lib/firstrelay
```

Expect `/dev/mapper/firstrelay-state`.

### 3.4 Its tunnel to the hub is up

```sh
sudo wg show fr-intake latest-handshakes | awk '$2 > 0' | wc -l
```

Expect a number of 1 or more (peers it has shaken hands with).

### 3.5 The hub answers over the tunnel

```sh
curl -fsS -o /dev/null -w '%{http_code}\n' http://10.10.0.1:8784/box/plan
```

Expect `200`.

Then tell the person the box is installed and waiting, with its name: a person at FirstRelay checks what it hears and
classifies it to its county. If they have not been in touch with FirstRelay, they email hello@firstrelay.app with the box name.
Nothing pages until then, and nothing on this machine needs doing meanwhile.

## 4. After FirstRelay classifies it

Within a minute of FirstRelay classifying the box, it takes its county's keys, starts its pager and, if the install could
not yet, tunes its radio stick, all by itself. Check:

```sh
systemctl is-active firstrelay-pager.service
```

Expect `active`. `inactive`: FirstRelay has not classified it yet; check again later. The tuning's steps, as the
install prints them:

```sh
sudo journalctl -u firstrelay-receiver.service -o cat
```

It ends `3. Receiving` and a rate, or says what to fix, then the line to run again (`sudo env -C /usr/local/lib/firstrelay ./node apps/host/src/box-receiver.ts setup`).

**Only on a machine running trunk-recorder:** the box hears the county's paging talkgroup from trunk-recorder, which must
stream it to the box. Find trunk-recorder's `config.json` (the file its `--config` names, else the `config.json` in
the folder it runs from) and run this, its full path in place of `<the full path of trunk-recorder's config.json>`:

```sh
sudo env -C /usr/local/lib/firstrelay ./node tools/box-feed.ts merge <the full path of trunk-recorder's config.json>
```

It reads the box's pager config (`/etc/firstrelay/pager.json`, which you never print), turns trunk-recorder's audio streaming on and
adds one stream of every talkgroup it records to the box on this machine (`127.0.0.1`, never anywhere else; the box
keeps the paging talkgroup, only counts the others' calls so it can tell a wrong talkgroup, and drops their audio at
once), logs its decode rate, and enables a keepalive that tells the box that rate; every other setting stays, and the
file as it was is kept beside it as `config.json.bak`. It prints that the file now streams to the box, or that it
already did. Then restart
trunk-recorder the way it runs here (`sudo systemctl restart trunk-recorder` for its systemd unit). Its call uploads to
FirstRelay are not set up yet: add nothing else to its config.

Then tell the person: FirstRelay sends a test page to their phone to prove the whole path; that page reaching the phone
is the real check.

## 5. Update and roll back

Updates are automatic: `firstrelay-update.timer` takes each signed release, tests it with a synthetic tone, and puts the
one before back by itself within 60 s if that test fails. Nothing to run. To see the last update:

```sh
sudo journalctl -u firstrelay-update.service -o cat | grep '^{' | tail -1
```

It prints one JSON line: `"kind":"current"` (up to date), `"updated"`, `"deferred"` (a tone was heard just now; it
retries), `"reverted"` (the new release failed its test; the old one runs) or `"refused"` (an unsigned release, never run).
Rolling the whole fleet back is FirstRelay's, not this machine's: email hello@firstrelay.app.

## 6. Troubleshooting

install.sh stops with one line on stderr starting `install:`. Every one it can print, what it means, and what to do:

| It says | It means | Do |
| --- | --- | --- |
| `usage: …` | An argument it does not take, or one with a character outside letters, digits and `/._-` | Run the 2.2 line as written. |
| `this copy names no hub` | You ran this repo's install.sh | Run the 2.2 line: the hub serves the copy that names it. |
| `the hub … is not https: refused` | A copy naming a hub over plain HTTP | Run the 2.2 line as written. |
| `run this as root` | Not root and no sudo | 2.1. |
| `FirstRelay's radio box runs on Linux … or a Mac. This machine runs …` | Neither Linux nor macOS; nothing was installed | Run the 2.2 line on the Linux computer the scanner plugs into. |
| `this Mac …`, `turn FileVault on first …`, `a Mac box hears through your own trunk-recorder …` | A Mac that cannot be a box yet; nothing was installed | Do what it says (Apple silicon, FileVault on, the `brew install` it names, `--trunk-log` naming the running trunk-recorder's log), then run again. |
| `this machine runs …; FirstRelay installs on …` | An unsupported system | Check 1.1. |
| `this machine is …; FirstRelay runs on amd64 or arm64` | An unsupported processor | Check 1.2. |
| `this machine already joined …` or `these keys already joined` | This machine was installed before; nothing was changed | Run section 3; if a check fails, email hello@firstrelay.app. |
| `apt-get update failed` | apt cannot reach its sources | Fix the network or the apt sources; run again. |
| `apt-get install … failed` | A package was not found or would not install | Check 1.6, then run the same line again. |
| `… is already encrypted: an install never wipes a box` | This machine was installed before | Stop: email hello@firstrelay.app. |
| `the hub at … did not answer` | The network dropped mid-install | Check 1.5, then run again. |
| `the hub takes no more joins from here for now …` | Too many joins from this address | Wait the seconds it names, then run again. |
| `the hub refused the join (…)` | An answer the script does not take | Email hello@firstrelay.app with the number. |
| `the hub's answer is unsigned …`, `… does not carry the hub's signature …` or `the hub's answer has no …` | Something altered the hub's answer | Stop at once and email hello@firstrelay.app. |
| `the intake tunnel did not come up …` | WireGuard would not start | Check 1.5 (UDP 51821 outbound), then email hello@firstrelay.app with what `systemctl status wg-quick@fr-intake` prints. |
| Any other `install: …` line | A step after the join failed | Email hello@firstrelay.app with that line. |

Also seen: `Failed to enable unit: Unit file docker.service does not exist` means Docker came from snap (check 1.7).
Once it is classified, `sudo journalctl -u firstrelay-pager.service -n 50 -o cat` shows the pager's own lines (numbers
and words, no call content); quote those when asking for help. Section 4's command prints `box-feed: …` when it cannot
merge, and changes nothing.

## 7. Remove

Ask the person to have FirstRelay revoke the machine first (email hello@firstrelay.app), then run:

```sh
# A box:
sudo systemctl disable --now firstrelay-state.service firstrelay-registry.socket firstrelay-registry.service firstrelay-pager.service firstrelay-bridge.service firstrelay-update.service firstrelay-update.timer firstrelay-tang.socket wg-quick@fr-intake
sudo docker rm -f firstrelay-pager firstrelay-bridge
sudo rm -rf /usr/local/lib/firstrelay /etc/firstrelay /var/lib/firstrelay /var/lib/firstrelay-state.img /etc/wireguard/fr-intake.conf
sudo rm -f /etc/systemd/system/firstrelay-state.service /etc/systemd/system/firstrelay-registry.socket /etc/systemd/system/firstrelay-registry.service /etc/systemd/system/firstrelay-pager.service /etc/systemd/system/firstrelay-bridge.service /etc/systemd/system/firstrelay-update.service /etc/systemd/system/firstrelay-update.timer /etc/systemd/system/firstrelay-tang.socket /etc/systemd/system/firstrelay-tang@.service /etc/systemd/system/[object Object]
sudo sed -i '/^firstrelay-state /d' /etc/crypttab
sudo systemctl daemon-reload
# A feed:
sudo systemctl disable --now wg-quick@firstrelay && sudo rm /etc/wireguard/firstrelay.conf
```

The packages stay; `sudo apt remove` the ones nobody wants.

## 8. Help

Email hello@firstrelay.app with: the step, the command, the last 20 lines it printed, and what checks 1.1 and 1.2 print.
Never send keys, audio or call details (see Never).

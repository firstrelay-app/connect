# AGENTS.md

Instructions for a coding agent (Claude Code, Codex, Cursor, Copilot, Gemini) asked to install FirstRelay from this repo.
Follow them in order and literally. Humans: [README.md](README.md) says the same in prose. Generated on each release
from FirstRelay's own repo: do not edit it here or open pull requests against it; email hello@firstrelay.app instead.

## What this is

FirstRelay pages volunteer firefighters and EMS from their county's dispatch radio. This repo is what a machine runs to
join a county as its **box**: it hears the paging channel, decodes the dispatch tones and sends the page to phones.

## Never

- Never paste, print, upload or commit anything under `/etc/firstrelay`, `/etc/wireguard` or `/run/firstrelay`, a key, a
  pairing bundle, or the recovery key. Nothing in this install needs you to read them.
- Never put call audio, dispatch text, unit IDs, addresses or anyone's name in an issue, a chat or an email.
- Never pass `--disk` a disk that holds data: install.sh encrypts it. Leave `--disk` out (a 4 GB file is used).
- Never edit install.sh, the units or `/etc/firstrelay` by hand, and never rerun the install on a box that finished: ask for help.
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

Expect `200`. If not: the machine's network, DNS or proxy: the box reaches the hub over HTTPS and WireGuard (UDP), outbound only.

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

Also needed, which no command checks for you: the county's five-digit FIPS code, from the person who asked you to install
(Lowndes County, Mississippi is `28087`); `sudo` on this machine (a person may have to type its password); and the radio
audio: an SDR dongle, a sound card fed the scanner's audio, or trunk-recorder on this machine (it can stay: the box runs
beside it).

## 2. Install

### 2.1 Who runs it

```sh
id -u; sudo -n true 2>/dev/null && echo sudo-ok
```

`0` (root) or `sudo-ok`: you run 2.2. Anything else: sudo wants a password, which you must never ask for or type.
Ask the person to run the 2.2 line in their own terminal and to tell you the pairing code and the last line it prints;
you do every other step.

### 2.2 The install line

Put the county's FIPS code in place of `<fips>` and run it as written:

```sh
curl -fsSL https://app.firstrelay.app/join | sh -s -- --as box --county <fips>
```

`--as box` and `--county` make it ask nothing, so it runs unattended (without `--county` it asks on the terminal
which county, when the hub takes more than one). It runs up to an hour: if your tool ends commands sooner, run the same
line with ` > firstrelay-install.log 2>&1 &` after it and read that file. It installs the packages (it says which), makes
the machine's own keys, asks the hub to join and prints:

```text
  Pairing code: ABCD-EFGH

Waiting for approval... the owner approves this code; unanswered, the ask lapses in an hour.
```

### 2.3 The pairing code goes to a person

**Tell the person who asked you to install the pairing code, exactly as printed.** A person at FirstRelay approves it
after matching it with what this machine asked; they have one hour, after which the ask lapses and nothing is
installed. If the person has not been in touch with FirstRelay, they email hello@firstrelay.app with the code. Keep the command
running meanwhile. Approved, it prints `approved`, sets the box up (a few minutes: the release is about 500 MB) and ends:

```text
done: <box name> is on Status
```

Exit status 0 with that last line is a finished install. Anything else: Troubleshooting.

## 3. Verify

Run each; every one must print what it expects.

### 3.1 Its units run

```sh
systemctl is-active firstrelay-state.service firstrelay-pager.service firstrelay-update.timer
```

Expect `active` three times.

### 3.2 The pager runs

```sh
sudo docker ps --format '{{.Names}}' | grep -x firstrelay-pager
```

Expect `firstrelay-pager`.

### 3.3 Its state disk is encrypted

```sh
findmnt -n -o SOURCE /var/lib/firstrelay
```

Expect `/dev/mapper/firstrelay-state`.

### 3.4 Its tunnel to the hub is up

```sh
sudo wg show wg0 latest-handshakes | awk '$2 > 0' | wc -l
```

Expect a number of 1 or more (peers it has shaken hands with).

Then tell the person it is done. FirstRelay sends a test page to their phone to prove the whole path; that page reaching
the phone is the real check.

## 4. Update and roll back

Updates are automatic: `firstrelay-update.timer` takes each signed release, tests it with a synthetic tone, and puts the
one before back by itself within 60 s if that test fails. Nothing to run. To see the last update:

```sh
sudo journalctl -u firstrelay-update.service -o cat | grep '^{' | tail -1
```

It prints one JSON line: `"kind":"current"` (up to date), `"updated"`, `"deferred"` (a tone was heard just now; it
retries), `"reverted"` (the new release failed its test; the old one runs) or `"refused"` (an unsigned release, never run).
Rolling the whole fleet back is FirstRelay's, not this machine's: email hello@firstrelay.app.

## 5. Troubleshooting

install.sh stops with one line on stderr starting `install:`. Every one it can print, what it means, and what to do:

| It says | It means | Do |
| --- | --- | --- |
| `usage: …` | An argument it does not take, or one with a character outside letters, digits and `/._-` | Run the 2.2 line as written. |
| `this copy names no hub` | You ran this repo's install.sh | Run the 2.2 line: the hub serves the copy that names it. |
| `run this as root` | Not root and no sudo | 2.1. |
| `FirstRelay's radio box runs on Linux … This is a Mac …` or `… This machine runs …` | Not a Linux computer; nothing was asked or installed | Run the 2.2 line on the Linux computer the scanner plugs into. |
| `this machine runs …; FirstRelay installs on …` | An unsupported system | Check 1.1. |
| `this machine is …; FirstRelay runs on amd64 or arm64` | An unsupported processor | Check 1.2. |
| `no answer` or `… is no number from the list` | It asked which county and got no usable answer | Pass `--county <fips>`. |
| `this hub takes no county <fips>` | The hub does not take that county yet | Stop and tell the person: FirstRelay opens the county first. |
| `apt-get update failed` | apt cannot reach its sources | Fix the network or the apt sources; run again. |
| `apt-get install … failed` | A package was not found or would not install | Check 1.6, then run the same line again. |
| `… does not exist` | `--disk` named a device that is not there | Leave `--disk` out. |
| `… is already encrypted: an install never wipes a box` | This machine was installed before | Stop: email hello@firstrelay.app. |
| `the hub at … did not answer` | The network dropped mid-install | Check 1.5, then run again. |
| `the hub refused the ask (…)` | `400`: a malformed ask; `429`: too many asks from this address (wait an hour); `503`: the county has twenty asks waiting | Wait, or email hello@firstrelay.app with the number. |
| `the hub's pairing code is not this machine's` | Something altered the hub's answer | Stop at once and email hello@firstrelay.app. |
| `the owner denied this ask` | FirstRelay refused this machine | Nothing was installed. Ask the person why before running again. |
| `the ask lapsed unanswered` | Nobody approved it within the hour | Nothing was installed. Run the same line again for a new code. |
| `the hub answered …` | An answer the script does not know | Email hello@firstrelay.app with the number. |
| `the hub's answer is no sealed bundle` or `the bundle does not open here` | The approval did not match this machine's key | Stop: email hello@firstrelay.app. |
| `installed, but the hub did not take this machine's done` | The box is installed; only the last report failed | Run section 3, then tell the person. |

Also seen: `Failed to enable unit: Unit file docker.service does not exist` means Docker came from snap (check 1.7).
After an install, `sudo journalctl -u firstrelay-pager.service -n 50 -o cat` shows the pager's own lines (numbers and
words, no call content); quote those when asking for help.

## 6. Remove

Ask the person to have FirstRelay revoke the machine first (email hello@firstrelay.app), then run:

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

The packages stay; `sudo apt remove` the ones nobody wants.

## 7. Help

Email hello@firstrelay.app with: the step, the command, the last 20 lines it printed, and what checks 1.1 and 1.2 print.
Never send keys, audio or call details (see Never).

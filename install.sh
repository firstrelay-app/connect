#!/bin/sh
# FirstRelay's one install, on Debian 12 or 13 or Ubuntu 22.04 or 24.04, amd64 or arm64 (a Raspberry Pi's 64-bit OS
# too); curl is its only prerequisite (apt install curl):
#   curl -fsSL <hub>/join | sh
# It is published whole in github.com/firstrelay-app/connect, so these comments cite no internal decision numbers.
# The hub serving it writes its address into HUB and the counties it takes into COUNTIES below (GET /join). It checks
# the system first (Linux, its os-release, its architecture: none needs root, so a wrong machine is refused before any
# password is asked), reruns itself through sudo when not root, looks at the machine (its architecture, a Pi,
# trunk-recorder, SDRTrunk, sound cards, SDR dongles, its LAN address) for the owner to see, and joins as a box unless `--as feeder` says (a box may run
# trunk-recorder beside FirstRelay). It asks one question, which county, only when the hub takes more than one
# (`--county <fips>` answers it). It installs the packages the role needs and, for a box, refuses a state disk already
# encrypted (an install never wipes a box). Then it makes its own X25519 key in /run and, as a box, its own Ed25519 signing key (the
# private halves never leave), asks the hub (POST /join) with both public halves
# and shows the pairing code, worked out here as the hub does, and waits (POST /join/poll every POLL_S). The owner
# approves that code in HQ; the bundle comes sealed to this key. Denied or lapsed (an hour), nothing installs.
# It checks the bundle's MAC, opens it and runs its payload: a box's brings up the
# tunnel and the release (its images pulled, its tree unpacked), then the release's own site-install.ts runs; the state
# disk is a LUKS file, /var/lib/firstrelay-state.img, unless --disk names one. Done, a join tells the hub
# (POST /join/done). Everything the bundle held stays in /run and goes when this exits; site-install.ts keeps box.key.
set -eu
TREE=/usr/local/lib/firstrelay
RUN=/run/firstrelay
POLL_S=5
OS_RELEASE=/etc/os-release
CROCKFORD=0123456789ABCDEFGHJKMNPQRSTVWXYZ

HUB=''
COUNTIES=''

die() { echo "install: $*" >&2; exit 1; }
usage() { die "usage: curl -fsSL <hub>/join | sh [-s -- [--as box|feeder] [--county <fips>] [--disk <disk or file>]]"; }

# Everything runs from main, so a download cut short runs nothing.
main() {
[ -n "$HUB" ] || die "this copy names no hub: run curl -fsSL <hub>/join | sh"
disk=/var/lib/firstrelay-state.img as='' county=''
for a in "$@"; do printf %s "$a" | grep -Eqx '[A-Za-z0-9/._-]+' || usage; done
args="$*"
while [ $# -gt 0 ]; do
  case $1 in
    --disk) [ $# -ge 2 ] || usage; disk=$2; shift 2 ;;
    --as) [ $# -ge 2 ] && { [ "$2" = box ] || [ "$2" = feeder ]; } || usage; as=$2; shift 2 ;;
    --county) [ $# -ge 2 ] || usage; county=$2; shift 2 ;;
    *) usage ;;
  esac
done

# The system, checked before sudo: none of it needs root.
kernel=$(uname -s)
linux="FirstRelay's radio box runs on Linux (Debian 12/13 or Ubuntu 22.04/24.04)"
case $kernel in
  Linux) ;;
  Darwin) die "$linux. This is a Mac: run it on the Linux computer the scanner plugs into." ;;
  *) die "$linux. This machine runs $kernel: run it on the Linux computer the scanner plugs into." ;;
esac
[ -r "$OS_RELEASE" ] || die "this machine runs a Linux with no $OS_RELEASE; FirstRelay installs on Debian 12 or 13, or Ubuntu 22.04 or 24.04"
# shellcheck disable=SC1090
. "$OS_RELEASE"
# Debian 12 or 13 (Raspberry Pi OS is 13-based), or the Ubuntu LTS that ships the same packages under the same names:
# 22.04 Debian 12's, 24.04 Debian 13's. `base` is that Debian release.
case "${ID:-} ${VERSION_ID:-}" in
  'debian 12' | 'ubuntu 22.04') base=12 ;;
  'debian 13' | 'ubuntu 24.04') base=13 ;;
  *) die "this machine runs ${PRETTY_NAME:-an unknown system}; FirstRelay installs on Debian 12 or 13, or Ubuntu 22.04 or 24.04" ;;
esac
arch=$(dpkg --print-architecture)
case $arch in amd64 | arm64) ;; *) die "this machine is $arch; FirstRelay runs on amd64 or arm64" ;; esac

if [ "$(id -u)" != 0 ]; then
  command -v sudo >/dev/null || die "run this as root"
  echo "FirstRelay installs as root: sudo may ask for this machine's password"
  # shellcheck disable=SC2086
  exec sudo sh -c "curl -fsSL '$HUB/join' | sh -s -- $args"
fi

# What the machine is: shown to the owner beside the pairing code.
pi=false tr=false sdrt=false
grep -qs 'Raspberry Pi' /proc/device-tree/model && pi=true
{ command -v trunk-recorder || [ -d /etc/trunk-recorder ] || systemctl list-unit-files 'trunk-recorder*' | grep -q trunk-recorder; } >/dev/null 2>&1 && tr=true
ls -d /opt/sdrtrunk* /root/SDRTrunk /home/*/SDRTrunk >/dev/null 2>&1 && sdrt=true
cards=$(find /proc/asound -maxdepth 1 -name 'card[0-9]*' 2>/dev/null | wc -l | tr -d ' ')
dongles=$(cat /sys/bus/usb/devices/*/product 2>/dev/null | grep -Eci 'rtl28|airspy|hackrf|sdrplay' || true)
[ "$cards" -le 99 ] || cards=99
[ "$dongles" -le 99 ] || dongles=99
lan=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')
host=$(hostname | tr A-Z a-z | tr -c 'a-z0-9-' - | cut -c1-32)
[ -n "$as" ] || as=box

if [ -z "$county" ] && [ "$(printf '%s\n' "$COUNTIES" | grep -c .)" = 1 ]; then county=${COUNTIES%% *}; fi
if [ -z "$county" ]; then
  echo "Which county will this $as serve?"
  printf '%s\n' "$COUNTIES" | awk '{ fips = $1; $1 = ""; printf "  %d)%s (%s)\n", NR, $0, fips }'
  printf 'Its number: '
  read -r pick < /dev/tty || die "no answer"
  case $pick in '' | *[!0-9]*) die "$pick is no number from the list" ;; esac
  county=$(printf '%s\n' "$COUNTIES" | sed -n "${pick}p" | cut -d' ' -f1)
fi
printf '%s\n' "$COUNTIES" | cut -d' ' -f1 | grep -qx "$county" || die "this hub takes no county $county"

echo "installing the packages a $as needs"
export DEBIAN_FRONTEND=noninteractive
if [ "$as" = box ]; then
  # openssh-client: the updater checks each fleet commit's signature with ssh-keygen.
  packages='openssl curl git openssh-client cryptsetup-bin clevis clevis-luks wireguard-tools e2fsprogs'
  command -v docker >/dev/null || packages="$packages docker.io"
  # A TPM unlocks the state disk through systemd-cryptenroll, which loads these.
  # Debian 13 renamed them for 64-bit time (t64).
  if [ -e /dev/tpmrm0 ]; then
    if [ "$base" = 12 ]; then packages="$packages libtss2-esys-3.0.2-0 libtss2-rc0 libtss2-mu0 libtss2-tctildr0 libtss2-tcti-device0"
    else packages="$packages libtss2-esys-3.0.2-0t64 libtss2-rc0t64 libtss2-mu-4.0.1-0t64 libtss2-tctildr0t64 libtss2-tcti-device0t64"; fi
  fi
else
  packages='openssl curl wireguard-tools socat jq'
fi
apt-get -o Acquire::Retries=3 update -qq || die "apt-get update failed (check the machine's network and apt sources)"
# shellcheck disable=SC2086
apt-get -o Acquire::Retries=3 install -y -qq --no-install-recommends $packages >/dev/null || die "apt-get install $packages failed"
if [ "$as" = box ]; then
  systemctl enable -q --now docker.service
  if [ ! -e "$disk" ]; then
    case $disk in /dev/*) die "$disk does not exist" ;; esac
    truncate -s 4G "$disk"
  fi
  if cryptsetup isLuks "$disk"; then die "$disk is already encrypted: an install never wipes a box"; fi
fi

mkdir -p -m 700 "$RUN"
trap 'rm -rf "$RUN"' EXIT
hex() { od -An -v -tx1 | tr -d ' \n'; }
b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
post() { curl -sS -o "$RUN/$1" -w '%{http_code}' -X POST -H 'content-type: application/json' --data "$2" "$HUB$3"; }
# A join's pairing code: 40 bits of SHA-256 over its id and public key, eight Crockford letters.
joincode() {
  n=$((0x$(printf 'firstrelay join code\n%s\n%s' "$1" "$2" | openssl dgst -sha256 -r | cut -c1-10))) out='' i=0
  while [ $i -lt 8 ]; do out=$(printf %s "$CROCKFORD" | cut -c$((n % 32 + 1)))$out n=$((n / 32)) i=$((i + 1)); done
  echo "$(printf %s "$out" | cut -c1-4)-$(printf %s "$out" | cut -c5-8)"
}
# The X25519 secret $RUN/join.key shares with the one-time key whose public half heads $RUN/sealed, in hex.
shared() {
  printf '\060\052\060\005\006\003\053\145\156\003\041\000' > "$RUN/peer.der"
  head -c 32 "$RUN/sealed" >> "$RUN/peer.der"
  openssl pkeyutl -derive -inkey "$RUN/join.key" -peerkey "$RUN/peer.der" -peerform DER | hex
}
# $RUN/sealed opened into $RUN/payload.sh under the keys key() derives, $1 bytes of head before its IV: its MAC is
# checked before anything is decrypted.
unseal() {
  n=$(wc -c < "$RUN/sealed")
  [ "$n" -ge $(($1 + 48)) ] || die "the hub's answer is no sealed bundle"
  head -c $((n - 32)) "$RUN/sealed" > "$RUN/body"
  [ "$(openssl dgst -sha256 -mac HMAC -macopt "hexkey:$(key mac)" -r < "$RUN/body" | cut -c1-64)" = "$(tail -c 32 "$RUN/sealed" | hex)" ] || die "the bundle does not open here"
  iv=$(tail -c +$(($1 + 1)) "$RUN/body" | head -c 16 | hex)
  tail -c +$(($1 + 17)) "$RUN/body" | openssl enc -d -aes-256-ctr -K "$(key enc)" -iv "$iv" > "$RUN/payload.sh"
}

openssl genpkey -algorithm X25519 -out "$RUN/join.key"
pub=$(openssl pkey -in "$RUN/join.key" -pubout -outform DER | tail -c 32 | b64url)
# A box signs with its own key: its PKCS#8 DER in base64url, the public half's SPKI asked with.
spki=''
if [ "$as" = box ]; then
  openssl genpkey -algorithm ED25519 -outform DER -out "$RUN/box.der"
  { b64url < "$RUN/box.der"; echo; } > "$RUN/box.key"
  spki=",\"box_spki\":\"$(openssl pkey -inform DER -in "$RUN/box.der" -pubout -outform DER | b64url)\""
  rm -f "$RUN/box.der"
fi
gear="{\"arch\":\"$arch\",\"pi\":$pi${lan:+,\"lan\":\"$lan\"},\"trunk_recorder\":$tr,\"sdrtrunk\":$sdrt,\"sound_cards\":$cards,\"sdr_dongles\":$dongles}"
status=$(post asked "{\"v\":1,\"county_id\":\"$county\",\"host\":\"${host:-machine}\",\"role\":\"$as\",\"gear\":$gear,\"public_key\":\"$pub\"$spki}" /join) || die "the hub at $HUB did not answer"
[ "$status" = 200 ] || die "the hub refused the ask ($status): $(cat "$RUN/asked")"
id=$(sed -n 's/.*"id":"\([A-Za-z0-9_-]*\)".*/\1/p' "$RUN/asked")
pairing=$(sed -n 's/.*"code":"\([0-9A-Z-]*\)".*/\1/p' "$RUN/asked")
[ "$(joincode "$id" "$pub")" = "$pairing" ] || die "the hub's pairing code is not this machine's: stop, and tell the owner"
printf '\n  Pairing code: %s\n\nWaiting for approval... the owner approves this code in FirstRelay HQ; unanswered, the ask lapses in an hour.\n' "$pairing"
while :; do
  status=$(post sealed "{\"v\":1,\"id\":\"$id\"}" /join/poll) || die "the hub at $HUB did not answer"
  case $status in
    202) sleep "$POLL_S" ;;
    429) sleep 60 ;;
    200) break ;;
    410) die "the owner denied this ask: nothing was installed" ;;
    404) die "the ask lapsed unanswered: nothing was installed; run this again to ask anew" ;;
    *) die "the hub answered $status" ;;
  esac
done
echo "approved"
# The bundle's keys: each SHA-256 of its label line and the secret shared with its one-time key.
secret=$(shared)
key() { printf 'firstrelay join %s\n%s' "$1" "$secret" | openssl dgst -sha256 -r | cut -c1-64; }
unseal 32

if [ "$as" = box ]; then
  echo "bringing up the tunnel and the release"
  sh "$RUN/payload.sh"
  echo "installing the box"
  "$TREE/node" "$TREE/apps/host/src/site-install.ts" "$RUN/bundle.json" "$disk"
else
  sh "$RUN/payload.sh"
fi
if [ "$(post done "{\"v\":1,\"id\":\"$id\"}" /join/done)" != 204 ]; then
  die "installed, but the hub did not take this machine's done (the owner's #status will not say it joined)"
fi
}
main "$@"

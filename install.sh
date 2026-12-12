#!/bin/sh
# FirstRelay's one install, on Debian 12 or 13 or Ubuntu 22.04 or 24.04, amd64 or arm64 (a Raspberry Pi's 64-bit OS
# too); curl is its only prerequisite (apt install curl):
#   curl -fsSL <hub>/join | sh
# It is published whole in github.com/firstrelay-app/connect, so these comments cite no internal decision numbers.
# The hub serving it writes its https address into HUB and its signing key's public half into HUB_SPKI below (GET /join).
# A Mac with Apple silicon and FileVault on joins as a box too, beside its owner's own trunk-recorder, named by its log:
#   curl -fsSL <hub>/join | sh -s -- --trunk-log /path/to/trunk-recorder.log
# It installs nothing from Homebrew itself (it names what is missing), keeps its keys on the FileVault disk rather than a
# LUKS one, runs the box under launchd rather than systemd, and takes the release from the pager image's layers over the
# tunnel rather than through Docker.
# It checks the system first (Linux, its os-release, its architecture: none needs root, so a wrong machine is refused
# before any password is asked), reruns itself through sudo when not root, looks at the machine (its architecture, a Pi,
# trunk-recorder, SDRTrunk, sound cards, SDR dongles, its LAN address) for the owner to see, and joins as a box unless
# `--as feeder` says (a box may run trunk-recorder beside FirstRelay). It asks nothing. It installs the packages the
# role needs and, for a box, refuses a state disk already encrypted (an install never wipes a box); the state disk is a
# file, /var/lib/firstrelay-state.img, unless --disk names one. It makes the machine's own keys in /etc/firstrelay
# (WireGuard, and as a box its Ed25519 signing key and the X25519 key its county keys come sealed to; no private half
# ever leaves), and joins (POST /join) with their public halves. The hub answers at once with the machine's name and its
# peer on the hub's intake network, signed with the hub's key: that signature is checked against HUB_SPKI before
# anything is written, and the answer holds no secret and nothing to run. The tunnel comes up.
# A box then installs over the tunnel: the hub's install plan, signed and checked the same way, names the fleet repo,
# its release signers, the registry and the Tang its disk binds to. The channel's last release is taken only from a
# commit the release signers signed; its images are pulled by digest through a proxy on this machine's loopback (Docker
# trusts a loopback registry as it is: its config is never edited and it is never restarted), and its tree is unpacked.
# The release's own installer then makes the encrypted state disk (its recovery key sealed to FirstRelay's offline key)
# and installs the units. Last, the receiver step finds the radio stick and asks the hub how to tune it for the county
# the line named (`?c=`): on a trunked radio system it measures which tower it hears best, runs trunk-recorder on it
# and says how many control-channel messages a second it decodes; it can be run again alone, as it says. The machine
# waits in intake, paging nobody, until FirstRelay classifies it to its county; a line FirstRelay gave for one county
# carries its join code (`--code`, one use, a week), and the hub classifies the machine there as it joins.
set -eu
ETC=/etc/firstrelay
RUN=/run/firstrelay
TREE=/usr/local/lib/firstrelay
OS_RELEASE=/etc/os-release
# The intake listener's port and the loopback registry proxy's on the box; the hub's registry's on the intake network.
INTAKE_PORT=8784
PROXY=127.0.0.1:58500
REGISTRY_PORT=5000

HUB=''
HUB_SPKI=''

die() { echo "install: $*" >&2; exit 1; }
usage() { die "usage: curl -fsSL <hub>/join | sh [-s -- [--as box|feeder] [--disk <disk or file>] [--trunk-log <file>] [--code <join code>]]"; }

# $1's bytes carry the hub's signature (base64 DER, in the headers file $2), checked against the key this script came with.
signed() {
  sig=$(tr -d '\r' < "$2" | sed -n 's/^[Xx]-[Ff][Rr]-[Jj][Oo][Ii][Nn]-[Ss][Ii][Gg]: *\([A-Za-z0-9+/=]*\)$/\1/p')
  [ -n "$sig" ] || die "the hub's answer is unsigned: stop, and tell FirstRelay"
  printf '%s' "$sig" | openssl base64 -d -A > "$RUN/sig.der"
  { echo '-----BEGIN PUBLIC KEY-----'; printf '%s\n' "$HUB_SPKI" | fold -w 64; echo '-----END PUBLIC KEY-----'; } > "$RUN/hub.pem"
  openssl dgst -sha256 -verify "$RUN/hub.pem" -signature "$RUN/sig.der" "$1" >/dev/null 2>&1 \
    || die "the hub's answer does not carry the hub's signature: stop, and tell FirstRelay"
}

# A Mac's release, from the pager image's layers on the hub's registry over the tunnel (it has no Docker): mac_stage
# fetches the manifest and each layer by digest, checks each, and unpacks the tree and the Mac's decoder; mac_release
# puts them in place.
mac_get() {
  curl -sSf -m 900 -H 'accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
    -o "$_to.new/.get/$3" "http://$_reg/v2/$_name/$1/$2" || return 1
  [ "sha256:$(shasum -a 256 "$_to.new/.get/$3" | cut -d ' ' -f 1)" = "$2" ] || { echo "$_reg $1 $2 does not match its digest" >&2; return 1; }
}
mac_stage() {
  _to=$2 _reg=${1%%/*} _name=${1#*/}
  _name=${_name%@*}
  [ ! -d "$_to" ] || return 0
  rm -rf "$_to.new"
  mkdir -p "$_to.new/.get"
  mac_get manifests "${1##*@}" m || return 1
  _sub=$(jq -r 'if .manifests then ([.manifests[] | select(.platform.os == "linux")][0].digest // "none") else "" end' "$_to.new/.get/m")
  [ "$_sub" != none ] || { echo "$1 holds no linux image" >&2; return 1; }
  if [ -n "$_sub" ]; then mac_get manifests "$_sub" m || return 1; fi
  for _l in $(jq -r '.layers[].digest' "$_to.new/.get/m"); do
    mac_get blobs "$_l" l || return 1
    _list=$(tar -tf "$_to.new/.get/l") || return 1
    _inc=''
    for _p in srv/firstrelay opt/firstrelay; do
      if printf '%s\n' "$_list" | grep -Eq "^(\./)?$_p(/|\$)"; then _inc="$_inc --include $_p"; fi
    done
    if [ -n "$_inc" ]; then tar -xf "$_to.new/.get/l" -C "$_to.new" --no-same-owner $_inc || return 1; fi
    if [ -n "$(find "$_to.new/srv" "$_to.new/opt" -name '.wh..wh..opq' 2>/dev/null)" ]; then echo "$1 has an opaque whiteout" >&2; return 1; fi
    for _w in $(find "$_to.new/srv" "$_to.new/opt" -name '.wh.*' 2>/dev/null); do rm -rf "${_w%/*}/${_w##*/.wh.}" "$_w"; done
  done
  rm -rf "$_to.new/.get"
  [ -f "$_to.new/srv/firstrelay/package.json" ] && [ -x "$_to.new/opt/firstrelay/decoder-darwin-arm64" ] \
    || { echo "$1 carries no release tree or no darwin-arm64 decoder" >&2; return 1; }
  ln -s /etc/firstrelay/node "$_to.new/srv/firstrelay/node"
  mv "$_to.new" "$_to"
}
mac_release() {
  mkdir -p /usr/local/lib /opt/firstrelay || return 1
  ln -sfn "$1/srv/firstrelay" /usr/local/lib/firstrelay.new || return 1
  mv -fh /usr/local/lib/firstrelay.new /usr/local/lib/firstrelay || return 1
  ln -sfn "$1/opt/firstrelay/decoder-darwin-arm64" /opt/firstrelay/decoder.new || return 1
  mv -fh /opt/firstrelay/decoder.new /opt/firstrelay/decoder
}

# Everything runs from main, so a download cut short runs nothing.
main() {
[ -n "$HUB" ] && [ -n "$HUB_SPKI" ] || die "this copy names no hub: run curl -fsSL <hub>/join | sh"
case $HUB in https://*) ;; *) die "the hub $HUB is not https: refused" ;; esac
as='' disk=/var/lib/firstrelay-state.img trunk_log='' code=''
for a in "$@"; do printf %s "$a" | grep -Eqx '[A-Za-z0-9/._-]+' || usage; done
args="$*"
while [ $# -gt 0 ]; do
  case $1 in
    --as) [ $# -ge 2 ] && { [ "$2" = box ] || [ "$2" = feeder ]; } || usage; as=$2; shift 2 ;;
    --disk) [ $# -ge 2 ] || usage; disk=$2; shift 2 ;;
    --trunk-log) [ $# -ge 2 ] || usage; trunk_log=$2; shift 2 ;;
    --code) [ $# -ge 2 ] && printf %s "$2" | grep -Eqx '[A-Za-z0-9_-]{43}' || usage; code=$2; shift 2 ;;
    *) usage ;;
  esac
done

# The system, checked before sudo: none of it needs root.
kernel=$(uname -s)
case $kernel in
  Linux) mac=false ;;
  Darwin) mac=true ;;
  *) die "FirstRelay's radio box runs on Linux (Debian 12/13 or Ubuntu 22.04/24.04) or a Mac. This machine runs $kernel." ;;
esac
if [ "$mac" = true ]; then
  # A Mac joins as a box beside its owner's own trunk-recorder, on Homebrew's tools (Apple's openssl has no Ed25519),
  # its keys and state on FileVault's disk; it installs no package itself. /run is read-only on macOS.
  RUN=/var/run/firstrelay
  PATH=/opt/homebrew/bin:/opt/homebrew/sbin:$PATH
  export PATH
  [ "$as" != feeder ] || die "a Mac joins as a box only"
  arch=$(uname -m)
  [ "$arch" = arm64 ] || die "this Mac is $arch; FirstRelay's Mac box runs on Apple silicon (arm64)"
  [ "$(fdesetup status)" = 'FileVault is On.' ] \
    || die "turn FileVault on first (System Settings, Privacy & Security, FileVault): a Mac box keeps its keys on the encrypted disk"
  case $trunk_log in
    /*) [ -f "$trunk_log" ] || die "$trunk_log is not a file: name your trunk-recorder's log with --trunk-log" ;;
    *) die "a Mac box hears through your own trunk-recorder: name its log file, curl -fsSL <hub>/join | sh -s -- --trunk-log /path/to/its.log" ;;
  esac
  for t in node:node@22 wg:wireguard-tools wg-quick:wireguard-tools socat:socat ffmpeg:ffmpeg rtl_test:librtlsdr jq:jq git:git; do
    command -v "${t%%:*}" >/dev/null || die "this Mac has no ${t%%:*}: brew install ${t#*:}, then run this again"
  done
  node -e 'const [a, b] = process.versions.node.split(".").map(Number); process.exit(a > 22 || (a === 22 && b >= 18) ? 0 : 1)' \
    || die "this Mac's node is $(node --version): FirstRelay needs 22.18 or later (brew install node@22)"
  openssl genpkey -algorithm ED25519 >/dev/null 2>&1 || die "this Mac's openssl has no Ed25519 (Apple's is LibreSSL): brew install openssl"
else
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
fi

if [ "$(id -u)" != 0 ]; then
  command -v sudo >/dev/null || die "run this as root"
  echo "FirstRelay installs as root: sudo may ask for this machine's password"
  # A Mac's root keeps the PATH its tools were found on (a keg-only node@22 is on no other).
  # shellcheck disable=SC2086
  if [ "$mac" = true ]; then exec sudo env "PATH=$PATH" sh -c "curl -fsSL --proto =https '$HUB/join' | sh -s -- $args"; fi
  # shellcheck disable=SC2086
  exec sudo sh -c "curl -fsSL --proto =https '$HUB/join' | sh -s -- $args"
fi
[ ! -e "$ETC/joined.json" ] || die "this machine already joined ($ETC/joined.json): nothing was changed"

# What the machine is: shown to the owner on its intake row.
pi=false tr=false sdrt=false
if [ "$mac" = true ]; then
  tr=true
  ls -d /Applications/sdr-trunk* >/dev/null 2>&1 && sdrt=true
  cards=0
  dongles=$(ioreg -p IOUSB -l -w0 | grep '"USB Product Name"' | grep -Eci 'rtl28|airspy|hackrf|sdrplay' || true)
else
grep -qs 'Raspberry Pi' /proc/device-tree/model && pi=true
{ command -v trunk-recorder || [ -d /etc/trunk-recorder ] || systemctl list-unit-files 'trunk-recorder*' | grep -q trunk-recorder; } >/dev/null 2>&1 && tr=true
ls -d /opt/sdrtrunk* /root/SDRTrunk /home/*/SDRTrunk >/dev/null 2>&1 && sdrt=true
cards=$(find /proc/asound -maxdepth 1 -name 'card[0-9]*' 2>/dev/null | wc -l | tr -d ' ')
dongles=$(cat /sys/bus/usb/devices/*/product 2>/dev/null | grep -Eci 'rtl28|airspy|hackrf|sdrplay' || true)
fi
[ "$cards" -le 99 ] || cards=99
[ "$dongles" -le 99 ] || dongles=99
if [ "$dongles" -gt 0 ]; then echo "found your radio stick"; else echo "no radio stick plugged in: the install goes on, and its last step looks again"; fi
if [ "$mac" = true ]; then
  lan=$(ipconfig getifaddr "$(route -n get 1.1.1.1 2>/dev/null | sed -n 's/.*interface: //p')" 2>/dev/null || true)
  host=$(hostname -s | tr A-Z a-z | tr -c 'a-z0-9\n-' - | cut -c1-32 | sed 's/-*$//')
else
lan=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')
host=$(hostname | tr A-Z a-z | tr -c 'a-z0-9\n-' - | cut -c1-32 | sed 's/-*$//')
fi
[ -n "$as" ] || as=box

if [ "$mac" = false ]; then
echo "installing the packages a $as needs"
export DEBIAN_FRONTEND=noninteractive
packages='openssl curl wireguard-tools'
if [ "$as" = box ]; then
  # git and openssh-client: the release is taken only from a commit the release signers signed (ssh signatures); jq
  # reads the hub's plan; cryptsetup, clevis and e2fsprogs make the encrypted state disk; rtl-sdr's rtl_test checks an
  # RTL-SDR stick (the pager's image carries its own rtl_fm).
  packages="$packages jq git openssh-client cryptsetup-bin clevis clevis-luks e2fsprogs rtl-sdr"
  command -v docker >/dev/null || packages="$packages docker.io"
  # A TPM unlocks the state disk through systemd-cryptenroll, which loads these.
  # Debian 13 renamed them for 64-bit time (t64).
  if [ -e /dev/tpmrm0 ]; then
    if [ "$base" = 12 ]; then packages="$packages libtss2-esys-3.0.2-0 libtss2-rc0 libtss2-mu0 libtss2-tctildr0 libtss2-tcti-device0"
    else packages="$packages libtss2-esys-3.0.2-0t64 libtss2-rc0t64 libtss2-mu-4.0.1-0t64 libtss2-tctildr0t64 libtss2-tcti-device0t64"; fi
  fi
fi
apt-get -o Acquire::Retries=3 update -qq || die "apt-get update failed (check the machine's network and apt sources)"
# shellcheck disable=SC2086
apt-get -o Acquire::Retries=3 install -y -qq --no-install-recommends $packages >/dev/null || die "apt-get install $packages failed"
if [ "$as" = box ]; then
  # Started when it is not running; a Docker already running is never restarted.
  systemctl is-active -q docker.service || systemctl enable -q --now docker.service
  if [ ! -e "$disk" ]; then
    case $disk in /dev/*) die "$disk does not exist" ;; esac
    truncate -s 4G "$disk"
  fi
  if cryptsetup isLuks "$disk"; then die "$disk is already encrypted: an install never wipes a box"; fi
  # An RTL-SDR stick on the paging channel: its DVB-T driver kept off (and unloaded) so rtl_fm can claim it, and the stick
  # given to the audio group, as the sound cards already are, which the pager's container joins.
  mkdir -p /etc/modprobe.d /etc/udev/rules.d
  echo 'blacklist dvb_usb_rtl28xxu' > /etc/modprobe.d/firstrelay-receiver.conf
  if grep -qs '^dvb_usb_rtl28xxu ' /proc/modules; then rmmod dvb_usb_rtl28xxu; fi
  echo 'SUBSYSTEM=="usb", ATTRS{idVendor}=="0bda", ATTRS{idProduct}=="2832|2838", GROUP="audio", MODE="0660"' > /etc/udev/rules.d/60-firstrelay-receiver.rules
  if [ -S /run/udev/control ]; then udevadm control --reload; udevadm trigger --subsystem-match=usb; fi
fi
fi

umask 077
# $ETC is 755, each secret in it 600: the pager runs as its own user in a container mounting $ETC, so it must traverse it.
mkdir -p "$RUN"
install -d -m 755 "$ETC"
# The proxy's units exist only once the plan is taken; under `set -e` a failed stop here would end the shell with its own
# status, in place of the one the install exits with, and leave $RUN behind.
if [ "$mac" = true ]; then trap 'rm -rf "$RUN"' EXIT
else trap 'systemctl stop -q fr-install-registry.socket fr-install-registry.service 2>/dev/null || :; rm -rf "$RUN"' EXIT; fi
b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
wg genkey > "$ETC/wg.key"
wg_key=$(wg pubkey < "$ETC/wg.key" | tr '+/' '-_' | tr -d '=')
keys=''
if [ "$as" = box ]; then
  # Its signing key (PKCS#8 DER, base64url), and the X25519 key its county keys come sealed to once it is classified.
  openssl genpkey -algorithm ED25519 -outform DER -out "$RUN/box.der"
  { b64url < "$RUN/box.der"; echo; } > "$ETC/box.key"
  spki=$(openssl pkey -inform DER -in "$RUN/box.der" -pubout -outform DER | b64url)
  openssl genpkey -algorithm X25519 -out "$ETC/join.key"
  seal=$(openssl pkey -in "$ETC/join.key" -pubout -outform DER | tail -c 32 | b64url)
  keys=",\"seal_key\":\"$seal\",\"box_spki\":\"$spki\""
fi
gear="{\"arch\":\"$arch\",\"pi\":$pi${lan:+,\"lan\":\"$lan\"},\"trunk_recorder\":$tr,\"sdrtrunk\":$sdrt,\"sound_cards\":$cards,\"sdr_dongles\":$dongles}"
status=$(curl -sS --proto =https -D "$RUN/headers" -o "$RUN/bundle.json" -w '%{http_code}' -X POST -H 'content-type: application/json' \
  --data "{\"v\":2,\"host\":\"${host:-machine}\",\"role\":\"$as\",\"gear\":$gear,\"wg_key\":\"$wg_key\"$keys${code:+,\"code\":\"$code\"}}" "$HUB/join") || die "the hub at $HUB did not answer"
case $status in
  200) ;;
  409) die "these keys already joined: nothing was changed" ;;
  429) die "the hub takes no more joins from here for now: run this again in $(sed -n 's/.*"retry_after_s":\([0-9]*\).*/\1/p' "$RUN/bundle.json") seconds" ;;
  *) die "the hub refused the join ($status): $(cat "$RUN/bundle.json")" ;;
esac
signed "$RUN/bundle.json" "$RUN/headers"
# Each field taken only in exactly the shape it must have.
field() { sed -n "s/.*$1.*/\\1/p" "$RUN/bundle.json" | grep -Ex "$2" || die "the hub's answer has no $3"; }
source=$(field '"source":"\([^"]*\)"' '[a-z0-9-]{1,32}' source)
address=$(field '"role":"[a-z]*","address":"\([^"]*\)"' '10\.10\.[0-9]{1,3}\.[0-9]{1,3}' address)
hub_address=$(field '"hub":{"address":"\([^"]*\)"' '10\.10\.[0-9]{1,3}\.[0-9]{1,3}' 'hub address')
hub_key=$(field '"wg_key":"\([^"]*\)"' '[A-Za-z0-9_-]{43}' 'hub key' | tr -- '-_' '+/')
endpoint=$(field '"endpoint":"\([^"]*\)"' '[A-Za-z0-9.-]+:[0-9]{1,5}' endpoint)
county=$(sed -n 's/.*"county":"\([0-9]\{5\}\)".*/\1/p' "$RUN/bundle.json")

if [ -n "$county" ]; then echo "joined as $source, added to county $county by its join code: bringing up the tunnel"
elif [ -n "$code" ]; then echo "joined as $source; the join code was not taken (used, past its week, or the county is full), so it waits for FirstRelay to add it: bringing up the tunnel"
else echo "joined as $source: bringing up the tunnel"; fi
mkdir -p /etc/wireguard
{
  printf '[Interface]\nPrivateKey = %s\nAddress = %s/32\n\n' "$(cat "$ETC/wg.key")" "$address"
  printf '[Peer]\nPublicKey = %s=\nEndpoint = %s\nAllowedIPs = %s/32\nPersistentKeepalive = 25\n' "$hub_key" "$endpoint" "$hub_address"
} > /etc/wireguard/fr-intake.conf
cp "$RUN/bundle.json" "$ETC/joined.json"
if [ "$mac" = true ]; then
  wg-quick up /etc/wireguard/fr-intake.conf || die "the intake tunnel did not come up (sudo wg-quick up /etc/wireguard/fr-intake.conf says why)"
else
  systemctl enable -q --now wg-quick@fr-intake.service || die "the intake tunnel did not come up (systemctl status wg-quick@fr-intake)"
fi

if [ "$as" = box ]; then
  intake="http://$hub_address:$INTAKE_PORT"
  echo "reading the install plan over the tunnel"
  curl -sS -f -m 10 --retry 30 --retry-delay 2 --retry-all-errors -D "$RUN/plan.headers" -o "$RUN/plan.json" "$intake/box/plan" \
    || die "the hub's install plan never came over the tunnel ($intake/box/plan)"
  signed "$RUN/plan.json" "$RUN/plan.headers"
  plan() { jq -er "$1" "$RUN/plan.json" | grep -Ex "$2" || die "the hub's install plan has no $1"; }
  registry=$(plan .registry '[a-z0-9.-]+(:[0-9]{1,5})?')
  url=$(plan .fleet.url '(git://|/)[A-Za-z0-9./:_-]+')
  branch=$(plan .fleet.branch '[A-Za-z0-9._/-]+')
  channel=$(plan .fleet.channel 'everyone|test_phones')
  jq -er .allowed_signers "$RUN/plan.json" > "$RUN/allowed_signers" || die "the hub's install plan has no release signers"

  # The channel's last release, from a commit the release signers signed.
  echo "taking the $channel release"
  git clone -q --branch "$branch" "$url" "$RUN/fleet" || die "the fleet repo $url did not clone"
  commit=$(git -C "$RUN/fleet" log -1 --format=%H -- "pointers/$channel.json")
  [ -n "$commit" ] || die "the $channel channel runs no release yet: run this again once FirstRelay ships one"
  git -C "$RUN/fleet" -c gpg.format=ssh -c "gpg.ssh.allowedSignersFile=$RUN/allowed_signers" verify-commit "$commit" >/dev/null 2>&1 \
    || die "the $channel release's commit $commit is not signed by a release signer: stop, and tell FirstRelay"
  git -C "$RUN/fleet" show "$commit:pointers/$channel.json" > "$RUN/pointer.json"
  # Each image by digest, the fleet's registry swapped for the loopback proxy to the hub's.
  image() {
    ref=$(jq -er ".images.$1" "$RUN/pointer.json" | grep -Ex '[A-Za-z0-9./:_-]+@sha256:[0-9a-f]{64}') || die "the release names no $1 image"
    case $ref in "$registry"/*) ref="$PROXY/${ref#"$registry"/}" ;; esac
    echo "$ref"
  }
  if [ "$mac" = true ]; then
    # A Mac has no Docker: the pager image's tree and the Mac's decoder from its layers, over the tunnel.
    ref=$(jq -er ".images.pager" "$RUN/pointer.json" | grep -Ex '[A-Za-z0-9./:_-]+@sha256:[0-9a-f]{64}') || die "the release names no pager image"
    case $ref in "$registry"/*) ref="$hub_address:$REGISTRY_PORT/${ref#"$registry"/}" ;; *) die "the release's pager image $ref is not on the hub's registry" ;; esac
    stage=/var/db/firstrelay/release/$(printf %s "${ref##*@sha256:}" | cut -c1-16)
    mkdir -p /var/db/firstrelay/release
    ln -sfn "$(command -v node)" "$ETC/node"
    mac_stage "$ref" "$stage" || die "the release's image $ref did not come over the tunnel"
    mac_release "$stage" || die "the release's tree did not go in place"
    printf '%s\n' "$trunk_log" > "$ETC/trunk-log"
    cp "$RUN/plan.json" "$ETC/plan.json"
    echo "installing the box"
    "$TREE/node" "$TREE/apps/host/src/site-install.ts" - "$HUB_SPKI"
  else
  pager=$(image pager)
  bridge=$(image bridge)
  for ref in "$pager" "$bridge"; do
    docker image inspect "$ref" >/dev/null 2>&1 && continue
    if ! systemctl is-active -q fr-install-registry.socket; then
      systemd-run -q --unit fr-install-registry --socket-property=ListenStream=$PROXY /usr/lib/systemd/systemd-socket-proxyd "$hub_address:5000" \
        || die "the registry proxy on $PROXY did not start (is something else listening there?)"
    fi
    docker pull -q "$ref" >/dev/null || die "the release's image $ref did not pull"
  done
  # The box's own proxy takes the port from here on.
  systemctl stop -q fr-install-registry.socket fr-install-registry.service 2>/dev/null || true
  # Its tree and Node, copied out of the pager's image.
  c=$(docker create "$pager")
  rm -rf "$TREE.new"
  docker cp "$c:/srv/firstrelay" "$TREE.new"
  docker cp "$c:/usr/local/bin/node" "$TREE.new/node"
  docker rm "$c" >/dev/null
  rm -rf "$TREE"
  mv "$TREE.new" "$TREE"
  cp "$RUN/plan.json" "$ETC/plan.json"
  echo "installing the box"
  "$TREE/node" "$TREE/apps/host/src/site-install.ts" "$disk" "$HUB_SPKI"
  fi
  echo "setting up the receiver"
  "$TREE/node" "$TREE/apps/host/src/box-receiver.ts" setup \
    || die "joined as $source, but the receiver is not set up yet (above); once fixed: sudo $TREE/node $TREE/apps/host/src/box-receiver.ts setup"
fi
printf '\n  Joined as %s.\n\nThis %s waits in intake: it pages nobody until FirstRelay classifies it to its county.\n' "$source" "$as"
}
main "$@"

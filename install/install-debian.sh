#!/bin/sh
# Set up linux-klp, a livepatchable kernel, on Debian 12 or 13. GPL-2.0-only.
set -eu

CANARY_URL=https://canary.nuvoletta.net/debian
REPO_URL=https://repo.nuvoletta.net
CONF=/etc/default/klp
KEYRING=/usr/share/keyrings/klp.asc
LIST=/etc/apt/sources.list.d/klp.list
AUTH=/etc/apt/auth.conf.d/klp.conf

die() { echo "klp-install: $*" >&2; exit 1; }
say() { echo "klp-install: $*"; }

usage() {
  cat <<EOF
usage: install-debian.sh [options]
  -c, --channel NAME   canary (default), testing or stable
  -u, --user NAME      account for testing and stable
  -p, --password PASS
  -r, --repo URL       use this repository instead of the channel's
      --remove         undo the setup and remove linux-klp
Settings are saved in $CONF and reused when the script runs again.
EOF
  exit "${1:-0}"
}

key() {
  cat <<'EOF'
-----BEGIN PGP PUBLIC KEY BLOCK-----

xv8AAAINBGsrVVABEACcBoraaO3wJt4HV6JVqzNLsHrozNN6on5OOR43VSB6zK3R
zbWvSg6l3V3/ocAk+gcrYEP52RSE3D/i75KhaDZQYb5ZRejfOgyxyQhD39O2X8K+
WF3B2MpVCOtlrcQfPYy9E2UnpyoIx3+1cX6YCP3MwPvIps/KoZtuhylRwop97p+P
qlFeSWrKinCL3zGPK+1JUpt43qS8AQfpMoT+p4BJ+TSY/lueQpCXh0oIwNC7073Q
lecGoqrMRihcFmcRsvCpJXIA8TsPXHD7eJ2fjjKiuH2Cq1Rdhq4/Y/ZA9RA4qOk7
TCxVUphcevveJs0iyrk/VUraH4V3lOCFk2F09yvlJolXkVb5cttnwkl6lZ55Y0ZK
OcfpgEE3xY0k0bdpSCj4+6wtEpzIbL2DQ8IFQIPcgjjpPVtkaPTQMRCULsZiNTJ+
1xFwdgNKU9F7oKCV0EEOOLi1+dznSaiLFqaOTyM42zCrST026pZ4n9y6WQlwLsYE
RTTvvIG+5gRmRgIZJBd86HwV8p2fyij1M5qYnTLpgkvRww2NFTrNbuWK6nVJjB2t
84Z2m82ZY/hLIwF/K0B6JNugPVbsG/jg0FrTWq5gXhL4DKc1ykHg36IIVrRaJgkL
Js2jGy0dJc4CcpvfG5i80vlhF1PwvcGbPSuaAOMZ46nGq0z69enc/D4OZRMCjQAR
AQABzf8AAAAnTnV2b2xldHRhIGtlcm5lbCA8a2VybmVsQG51dm9sZXR0YS5uZXQ+
wv8AAAI2BBMBCgAgBQJrK1VQFiEEmSgHR4Uz1wEY34aW+ceCkqBYYugCGwMACgkQ
+ceCkqBYYuhZZA//QgHoZJhWVJfm/2ytxFdh2xu1JyvMsAFR6vZH1ItGXI1XEKBB
vJ/mHkSFyy+rck5PFgK1DHacGsAOVyVmH7ilOKTXC0Mp5Z2kVKZKcJZIS5Z7/ASe
CiAAqKSpeK90Uzjx4mxq2opkaOfsUddgg6PUc0+SZruux+hjmycA4GpS/XvNVrwh
wU29XZ1jQuTnYnKEHmrBYqzjxopcpRULeqZFPJ6eAz6NsJQ+zHhARemSB7SyY3E7
a/by6QEDlJeE0F4rrEzwJNZ+5z8g6ylJNOo43uRWMxRiVWCT2qwwblEq+l9YW4jp
PLwzHvFoegV0rNOvjdc5Z7KSABs/iCXgadzqsTeAQv+VjQ2pbUo4AEP9XBunIMPK
+GTFUw6CNyFCNp4oeAM4rC2E3q54dIN113qeBGgy1B8BoHZqs7rGQzYJaxULM6bf
C4KP5+FYkKkA8IJ9hwhP3EYXK1qo4XHzfY2tBl0BTrbqfNOFgUJvml9LFDO77SXa
+9eTeMJbmQ5295jwNN9SGqkWHfhDmWTvmRTxl1McD79m8IEF+cIBn7IdtzAA931w
q9NPCgu38W6NZsAcfY4eRnj2YOU88wG2GT/H9ZsSCU/yjhkMw8JEO+AGqSQN78cj
6TLwkri/F+oZKUUEFKf16x/d9ta7HNUfu02WlAr/0ZGEKyhd1aVzmnorpuA=
=1zvv
-----END PGP PUBLIC KEY BLOCK-----
EOF
}

repo_url() {
  case $KLP_REPO$KLP_CHANNEL in
    canary) echo "$CANARY_URL" ;;
    testing|stable) echo "$REPO_URL/$KLP_CHANNEL/debian" ;;
    *) [ -n "$KLP_REPO" ] || die "unknown channel: $KLP_CHANNEL"; echo "$KLP_REPO" ;;
  esac
}

save_conf() {
  (umask 077; cat > "$CONF" <<EOF
# Written by the klp installer, which reads it again on the next run.
KLP_CHANNEL='$KLP_CHANNEL'
KLP_REPO='$KLP_REPO'
KLP_USER='$KLP_USER'
KLP_PASSWORD='$KLP_PASSWORD'
EOF
  )
}

needs_cloud() {
  case $(systemd-detect-virt) in amazon|google|microsoft|vmware|xen) return 0 ;; esac
  [ -n "$(ls /sys/class/nvme 2>/dev/null)" ]
}

do_install() {
  url=$(repo_url)
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  key > "$KEYRING"
  chmod 644 "$KEYRING"
  echo "deb [arch=amd64 signed-by=$KEYRING] $url ./" > "$tmp/klp.list"
  (umask 077; [ -z "$KLP_USER" ] || echo "machine $url login $KLP_USER password $KLP_PASSWORD" > "$tmp/auth")
  apt-get update -qq -o Dir::Etc::sourcelist="$tmp/klp.list" -o Dir::Etc::sourceparts=/dev/null \
    -o Dir::Etc::netrc="$tmp/auth" -o Dir::Etc::netrcparts=/dev/null -o APT::Update::Error-Mode=any ||
    die "cannot read the klp repository; check the channel, user and password"
  cat "$tmp/klp.list" > "$LIST"
  rm -f "$AUTH"
  [ ! -f "$tmp/auth" ] || (umask 077; cat "$tmp/auth" > "$AUTH")
  save_conf
  apt-get update -qq
  pkgs=linux-klp
  ! needs_cloud || pkgs="$pkgs linux-klp-cloud-modules"
  # shellcheck disable=SC2086
  apt-get install -y $pkgs
  installed=$(cat /usr/share/kernel/klp/kernel.release)
  if [ "$(uname -r)" = "$installed" ]; then
    klp status || :
    return 0
  fi
  grep -m1 '^[[:space:]]*linux' /boot/grub/grub.cfg 2>/dev/null | grep -q "$installed" ||
    say "warning: GRUB does not start $installed by default"
  say "installed $installed; reboot to start it (running $(uname -r))"
  ! mokutil --sb-state 2>/dev/null | grep -q enabled ||
    say "Secure Boot is on: before the reboot, run mokutil --import /usr/share/klp/secure-boot.der"
}

do_remove() {
  dpkg-query -W -f '${db:Status-Abbrev}${Package}\n' 'linux-image-*' | grep '^ii' | grep -vq -e '-klp$' ||
    die "install linux-image-amd64 first: without it there is no kernel left to boot"
  pkgs=$(dpkg-query -W -f '${Package}\n' | grep -E '^(linux-klp.*|linux-image-.*-klp|klp-tools|klp-mitigations)$' || :)
  # shellcheck disable=SC2086
  [ -z "$pkgs" ] || apt-get purge -y $pkgs
  rm -f "$LIST" "$AUTH" "$KEYRING" "$CONF"
  case $(uname -r) in
    *-klp) say "removed; reboot to leave the klp kernel" ;;
    *) say "removed" ;;
  esac
}

# Everything runs from main, so a partly downloaded script does nothing.
main() {
  KLP_CHANNEL=canary KLP_REPO='' KLP_USER='' KLP_PASSWORD=''
  # shellcheck disable=SC1090
  [ ! -r "$CONF" ] || . "$CONF"
  action=install
  while [ $# -gt 0 ]; do
    case $1 in
      -c|--channel|-u|--user|-p|--password|-r|--repo) [ $# -ge 2 ] || die "$1 needs a value" ;;
    esac
    case $1 in
      -c|--channel) KLP_CHANNEL=$2; KLP_REPO=''; shift ;;
      -u|--user) KLP_USER=$2; shift ;;
      -p|--password) KLP_PASSWORD=$2; shift ;;
      -r|--repo) KLP_REPO=$2; shift ;;
      --remove) action=remove ;;
      -h|--help) usage ;;
      *) usage 2 >&2 ;;
    esac
    shift
  done

  [ "$(id -u)" = 0 ] || die "run as root"
  . /etc/os-release
  case $ID$VERSION_ID in debian12|debian13) ;; *) die "Debian 12 or 13 is needed" ;; esac
  [ "$(uname -m)" = x86_64 ] || die "only x86_64 is supported"
  ! systemd-detect-virt -cq || die "this is a container, which runs its host's kernel"
  case $KLP_USER$KLP_PASSWORD in
    *[!A-Za-z0-9._~-]*) die "user and password may only use letters, digits and . _ ~ -" ;;
  esac
  case $KLP_REPO in
    *[!A-Za-z0-9.:/_~%+-]*) die "unexpected characters in repository URL" ;;
  esac
  [ -z "$KLP_USER" ] || [ -n "$KLP_PASSWORD" ] || die "--user needs --password"
  case $KLP_CHANNEL in
    testing|stable) [ -n "$KLP_USER" ] || [ -n "$KLP_REPO" ] || die "the $KLP_CHANNEL channel needs --user and --password" ;;
  esac
  "do_$action"
}

main "$@"

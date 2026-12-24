#!/bin/sh
# Set up linux-klp, a livepatchable Alpine linux-virt kernel. GPL-2.0-only.
# shellcheck disable=SC2086,SC2046,SC2329
set -eu

CANARY_URL=https://canary.nuvoletta.net
TESTING_URL=https://repo.nuvoletta.net/testing
STABLE_URL=https://repo.nuvoletta.net/stable
KEYS="kernel@terriertech.net-2026.rsa.pub kernel@nuvoletta.net-2027.rsa.pub"
MIN_ALPINE=3.22
CONF=/etc/conf.d/klp
REPOS=/etc/apk/repositories
GRUB=/etc/default/grub
EXTLINUX=/etc/update-extlinux.conf

die() { echo "klp-install: $*" >&2; exit 1; }
say() { echo "klp-install: $*"; }

usage() {
  cat <<EOF
usage: install.sh [options]
  -c, --channel NAME   canary (default), testing or stable
  -u, --user NAME      account for testing and stable
  -p, --password PASS
  -r, --repo URL       use this repository instead of the channel's
      --no-bootloader  leave the boot loader (grub or extlinux) alone
      --remove         undo the setup and remove linux-klp
Settings are saved in $CONF and reused when the script runs again.
EOF
  exit "${1:-0}"
}

key() {
  case $1 in
    kernel@terriertech.net-2026.rsa.pub) cat <<'EOF' ;;
-----BEGIN PUBLIC KEY-----
MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAnAaK2mjt8CbeB1eiVasz
S7B66MzTeqJ+TjkeN1Ugesyt0c21r0oOpd1d/6HAJPoHK2BD+dkUhNw/4u+SoWg2
UGG+WUXo3zoMsckIQ9/Ttl/CvlhdwdjKVQjrZa3EHz2MvRNlJ6cqCMd/tXF+mAj9
zMD7yKbPyqGbbocpUcKKfe6fj6pRXklqyopwi98xjyvtSVKbeN6kvAEH6TKE/qeA
Sfk0mP5bnkKQl4dKCMDQu9O90JXnBqKqzEYoXBZnEbLwqSVyAPE7D1xw+3idn44y
orh9gqtUXYauP2P2QPUQOKjpO0wsVVKYXHr73ibNIsq5P1VK2h+Fd5TghZNhdPcr
5SaJV5FW+XLbZ8JJepWeeWNGSjnH6YBBN8WNJNG3aUgo+PusLRKcyGy9g0PCBUCD
3II46T1bZGj00DEQlC7GYjUyftcRcHYDSlPRe6CgldBBDji4tfnc50moixamjk8j
ONswq0k9NuqWeJ/culkJcC7GBEU077yBvuYEZkYCGSQXfOh8FfKdn8oo9TOamJ0y
6YJL0cMNjRU6zW7liup1SYwdrfOGdpvNmWP4SyMBfytAeiTboD1W7Bv44NBa01qu
YF4S+AynNcpB4N+iCFa0WiYJCybNoxstHSXOAnKb3xuYvNL5YRdT8L3Bmz0rmgDj
GeOpxqtM+vXp3Pw+DmUTAo0CAwEAAQ==
-----END PUBLIC KEY-----
EOF
    kernel@nuvoletta.net-2027.rsa.pub) cat <<'EOF' ;;
-----BEGIN PUBLIC KEY-----
MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEA5r7sAP2ZmEYvdiL9ImCL
ZfmkdwM0zYLZ56wpBh/jFZdfKND2vUapYUcvLo4+5bBI3m1J8fyQcenCqaPmKToc
XRno/r8zhc9ysfaflwoQD8ke8BJ45whSPo8aBq3MvZbqHrg7FKTwDsE+1gM7jpgz
b0k5w8a6bti8976oP9w3gATd+C0Rsoi8Q4YDGC5QDxEcMLxKTSmR0R/V+b6e4Ntj
p6F/oGK9EH9QNOfbiSmIV/5R72Z+nJiZFFsGEFxBYjeInafEKx8kY2uKtySICooY
2IY0rQWuDKTAJZ+KeXnuTFyLrYKBihrciC056m/LS9bH6OlYdsMR7TY+jN0aLc3k
Fxmri9/5ma45ibxPApta9R/gg9SCzG/H1nP+jos4xMWCUVJ4gEykknprplgOGF8T
/jlqW8RsXkrlgKX8NFsCEfsDYWW0UsMfkf2h+7NZi/1ZC063VLmj7qk+aizuKr/4
h95o6MxM3e+j3cmXNwtFKdcgGmFaJ138Sy+BiJnFjz5600K4DcxsxpBST8LXpfP+
CAUFVnE6AK7j1U4i0uwJzcBrgI5INafgtt4GloKXJ47oSGfblyAYsWplK6DCr1Oy
TM/bpK3xIx8YJE1rQ3XXt+dzw8FlwH0WBdt584QbnCQevw/WVxPtuzwWxxM8TDNR
uN7HB3catowLcvktTtEACXcCAwEAAQ==
-----END PUBLIC KEY-----
EOF
  esac
}

repo_line() {
  url=$KLP_REPO
  if [ -z "$url" ]; then
    case $KLP_CHANNEL in
      canary) url=$CANARY_URL ;;
      testing) url=$TESTING_URL ;;
      stable) url=$STABLE_URL ;;
      *) die "unknown channel: $KLP_CHANNEL" ;;
    esac
  fi
  # Canary is open, so it never gets the account.
  [ -z "$KLP_USER" ] || [ "$url" = "$CANARY_URL" ] || url="${url%%://*}://$KLP_USER:$KLP_PASSWORD@${url#*://}"
  echo "$url"
}

in_container() {
  [ -e /.dockerenv ] || [ -e /run/.containerenv ] && return 0
  [ -d /proc/vz ] && [ ! -d /proc/bc ] && return 0
  tr '\0' '\n' < /proc/1/environ 2>/dev/null | grep -q '^container='
}

conf_set() {
  if grep -q "^$2=" "$1"; then
    sed -i "s|^$2=.*|$2=$3|" "$1"
  else
    echo "$2=$3" >> "$1"
  fi
}

find_bootloader() {
  found=''
  [ ! -f /boot/grub/grub.cfg ] || ! command -v grub-mkconfig >/dev/null || found="$found grub"
  [ ! -f /boot/extlinux.conf ] || ! command -v update-extlinux >/dev/null || found="$found extlinux"
  for d in /boot /efi /boot/efi; do
    [ ! -f "$d/loader/loader.conf" ] || found="$found systemd-boot"
  done
  set -- $found
  [ $# -gt 0 ] || die "found neither grub nor extlinux; --no-bootloader installs anyway"
  [ $# -eq 1 ] || die "found more than one boot loader:$found; --no-bootloader installs anyway"
  [ "$1" != systemd-boot ] || die "systemd-boot is not supported yet; --no-bootloader installs anyway"
  echo "$1"
}

update_grub() {
  grub-mkconfig -o /boot/grub/grub.cfg 2>&1 | grep -iE 'error|warn' | grep -v os-prober >&2 || :
}

grub_on() {
  conf_set "$GRUB" GRUB_TOP_LEVEL '"/boot/vmlinuz-klp"'
  conf_set "$GRUB" GRUB_DEFAULT 0
  update_grub
}

grub_off() {
  sed -i '/^GRUB_TOP_LEVEL="\/boot\/vmlinuz-klp"$/d' "$GRUB"
  update_grub
}

grub_entry() {
  awk '$1 == "linux" {l = $2} $1 == "initrd" {print l, $NF; exit}' /boot/grub/grub.cfg
}

extlinux_on() {
  conf_set "$EXTLINUX" default klp
  update-extlinux 2>&1 | grep -v "^/boot is device" >&2 || :
}

stock_kernel() {
  apk info -e linux-virt linux-lts linux-edge 2>/dev/null | head -n 1
}

extlinux_off() {
  flavor=$(stock_kernel)
  [ -n "$flavor" ] || { say "no stock kernel: extlinux's default left as it is"; return 0; }
  conf_set "$EXTLINUX" default "${flavor#linux-}"
  update-extlinux 2>&1 | grep -v "^/boot is device" >&2 || :
}

extlinux_entry() {
  awk '$1 == "LABEL" {d = 0} $1 == "MENU" && $2 == "DEFAULT" {d = 1}
    d && $1 == "LINUX" {l = $2} d && $1 == "INITRD" {print l, $NF; exit}' /boot/extlinux.conf
}

# Removes every klp repository except $1, edited lines and other channels included.
drop_repos() {
  awk -v keep="$1" -v old="$old_line" '
    $0 == keep || /^[ \t]*#/ {print; next}
    old != "" && $0 == old {next}
    /:\/\/([^\/@]*@)?(canary|repo)\.nuvoletta\.net(\/|[ \t]|$)/ {next}
    {print}' "$REPOS" > "$REPOS.klp"
  cat "$REPOS.klp" > "$REPOS"
  rm -f "$REPOS.klp"
}

update_grub() {
  grub-mkconfig -o /boot/grub/grub.cfg 2>&1 | grep -iE 'error|warn' | grep -v os-prober >&2 || :
}

# Channels have different klp-mitigations with the same version, so apk alone keeps the old one.
swap_mitigations() {
  tmp=$(mktemp -d)
  apk fetch -q --repositories-file /dev/null --repository "$new_line" -o "$tmp" klp-mitigations &&
    apk add -q "$tmp"/klp-mitigations-*.apk && apk del -q klp-mitigations && rc=0 || rc=1
  rm -r "$tmp"
  return $rc
}

save_conf() {
  (umask 077; cat > "$CONF" <<EOF
# Written by the klp installer, which reads it again on the next run.
KLP_CHANNEL='$KLP_CHANNEL'
KLP_REPO='$KLP_REPO'
KLP_USER='$KLP_USER'
KLP_PASSWORD='$KLP_PASSWORD'
KLP_BOOTLOADER='$KLP_BOOTLOADER'
EOF
  )
}

do_install() {
  [ -n "$(stock_kernel)" ] ||
    say "warning: no stock kernel (linux-virt, -lts or -edge), so none to boot if linux-klp fails"
  boot=none
  [ "$KLP_BOOTLOADER" = no ] || boot=$(find_bootloader)
  for k in $KEYS; do key "$k" > "/etc/apk/keys/$k"; done
  apk update -q --repositories-file /dev/null --repository "$new_line" >/dev/null ||
    die "cannot read the klp repository; check the channel, user and password"
  drop_repos "$new_line"
  grep -qxF "$new_line" "$REPOS" || echo "$new_line" >> "$REPOS"
  save_conf
  apk add -U --upgrade linux-klp linux-klp-livepatch klp-tools-openrc
  swap_mitigations || say "warning: klp-mitigations may still be the previous channel's"
  # Some cloud images lose the install scripts of their packages, so triggers never run.
  if [ ! -s /boot/initramfs-klp ]; then
    say "apk triggers did not run; reinstalling the packages that own them"
    apk fix mkinitfs kmod $(apk info -e grub syslinux 2>/dev/null || :)
  fi
  [ -s /boot/initramfs-klp ] || die "no /boot/initramfs-klp, so linux-klp cannot boot; the boot loader was left alone"
  rc-update show boot | grep -qw klp || rc-update add klp boot
  if [ "$boot" != none ]; then
    "${boot}_on"
    entry=$("${boot}_entry")
    case $entry in
      *vmlinuz-klp\ *initramfs-klp) ;;
      *)
        "${boot}_off"
        die "$boot's default entry is not the klp kernel ($entry); the old default was restored"
        ;;
    esac
  fi
  running=$(uname -r)
  installed=$(cat /usr/share/kernel/klp/kernel.release)
  if [ "$running" = "$installed" ]; then
    klp status || :
  else
    say "installed $installed; reboot to start it (running $running)"
    say "after the reboot, uname -r should end in -klp"
    say "if it does not, the VM ignored the on-disk kernel"
  fi
}

do_remove() {
  [ -n "$(stock_kernel)" ] ||
    die "add linux-virt first: without it there is no kernel left to boot"
  boot=none
  [ "$KLP_BOOTLOADER" = no ] || boot=$(find_bootloader)
  ! rc-update show boot | grep -qw klp || rc-update del klp boot
  pkgs=$(grep -xE 'linux-klp(-[a-z-]+)?|klp-tools(-openrc)?' /etc/apk/world || :)
  [ -z "$pkgs" ] || apk del $pkgs
  drop_repos ''
  for k in $KEYS; do rm -f "/etc/apk/keys/$k"; done
  rm -f "$CONF"
  [ "$boot" = none ] || "${boot}_off"
  case $(uname -r) in
    *-klp) say "removed; reboot to leave the klp kernel" ;;
    *) say "removed" ;;
  esac
}

# Everything runs from main, so a partly downloaded script does nothing.
main() {
  KLP_CHANNEL=canary KLP_REPO='' KLP_USER='' KLP_PASSWORD='' KLP_BOOTLOADER=yes
  old_line=''
  if [ -r "$CONF" ]; then
    # shellcheck disable=SC1090
    . "$CONF"
    old_line=$(repo_line)
  fi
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
      --no-bootloader) KLP_BOOTLOADER=no ;;
      --remove) action=remove ;;
      -h|--help) usage ;;
      *) usage 2 >&2 ;;
    esac
    shift
  done

  [ "$(id -u)" = 0 ] || die "run as root"
  [ -r /etc/alpine-release ] || die "not Alpine Linux"
  [ "$(uname -m)" = x86_64 ] || die "only x86_64 is supported"
  ! in_container || die "this is a container, which runs its host's kernel"
  awk -v a="$(cat /etc/alpine-release)" -v b="$MIN_ALPINE" 'BEGIN {
    split(a, x, "."); split(b, y, "."); exit !(x[1] > y[1] || x[1] == y[1] && x[2] + 0 >= y[2])
  }' || die "Alpine $MIN_ALPINE or newer is needed"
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

  new_line=$(repo_line)
  "do_$action"
}

main "$@"

#!/bin/bash
# Turn extracted .apk contents into .deb packages; build-repo.sh runs this in its tool root.
# usage: build-debs.sh <kernel|common> <extracted dir> <pool dir>
set -euo pipefail
what=$1 x=$2 pool=$3
rev=~deb1
maint="Nuvoletta kernel <kernel@nuvoletta.net>"
w=$(mktemp -d)
trap 'rm -rf "$w"' EXIT
umask 022

pkgver() { sed -n 's/^pkgver = \(.*\)-r\([0-9]*\)$/\1-\2/p' "$x/$1/.PKGINFO"; }

deb() { # <name> <version> <arch> <description> [control lines]
  local r=$w/$1 file=$pool/${1}_${2}_$3.deb
  if [ -e "$file" ]; then echo "kept  $(basename "$file")"; return; fi
  mkdir -p "$r/DEBIAN" "$r/usr/share/doc/$1"
  printf '%s\n' 'Source and build kit: https://github.com/reedah/linux-klp' \
    'License: GPL-2.0-only, see /usr/share/common-licenses/GPL-2' > "$r/usr/share/doc/$1/copyright"
  {
    printf '%s\n' "Package: $1" "Version: $2" "Architecture: $3" "Maintainer: $maint" \
      'Section: kernel' 'Priority: optional' 'Homepage: https://kernel.nuvoletta.net' \
      "Installed-Size: $(du -sk --exclude=DEBIAN "$r" | cut -f1)"
    [ -z "${5:-}" ] || printf '%s\n' "$5"
    echo "Description: $4"
  } > "$r/DEBIAN/control"
  (cd "$r" && find . -path ./DEBIAN -prune -o -type f -printf '%P\0' | sort -z | xargs -0 md5sum) > "$r/DEBIAN/md5sums"
  for s in preinst postinst prerm postrm; do
    [ ! -f "$r/DEBIAN/$s" ] || chmod 755 "$r/DEBIAN/$s"
  done
  dpkg-deb --root-owner-group -Zxz -b "$r" "$file.new" > /dev/null
  mv "$file.new" "$file"
  echo "built $(basename "$file")"
}

modules() { # <main|cloud|extras> <package root>
  local d=$2/usr/lib/modules/$rel g f
  while IFS=$'\t' read -r _ g f; do
    [ "$g" = "$1" ] && [ -e "$all/kernel/$f.ko.gz" ] || continue
    mkdir -p "$d/kernel/$(dirname "$f")"
    cp "$all/kernel/$f.ko.gz" "$d/kernel/$f.ko.gz"
  done < <(grep -v '^#' "$split")
  # Debian's kmod reads xz, not gzip; the modules inside stay byte for byte the same.
  find "$d" -name '*.ko.gz' -print0 | xargs -0 -P "$(nproc)" -n 8 bash -c 'set -eo pipefail; for f; do
    gzip -dc "$f" | xz --check=crc32 --lzma2=dict=2MiB > "${f%.gz}.xz"
    cmp <(gzip -dc "$f") <(xz -dc "${f%.gz}.xz") || exit 1
    rm "$f"; done' bash
  [ -z "$(find "$d" -name '*.ko.gz')" ] || { echo "$1: modules left unconverted" >&2; exit 1; }
  echo "$1: $(find "$d" -name '*.ko.xz' | wc -l) modules"
}

optional() { # <group> <package> <description>
  local r=$w/$2-$rel
  mkdir -p "$r/DEBIAN"
  modules "$1" "$r"
  cat > "$r/DEBIAN/postinst" <<EOF
#!/bin/sh
set -e
[ "\$1" = configure ] || exit 0
depmod $rel
[ ! -e /boot/initrd.img-$rel ] || update-initramfs -u -k $rel
EOF
  cat > "$r/DEBIAN/postrm" <<EOF
#!/bin/sh
set -e
[ "\$1" = remove ] && [ -e /lib/modules/$rel/modules.order ] || exit 0
depmod $rel
[ ! -e /boot/initrd.img-$rel ] || update-initramfs -u -k $rel
EOF
  deb "$2-$rel" "$kver" amd64 "$3" "Depends: linux-image-$rel (= $kver)"
  # The unversioned package follows the newest kernel, so an upgrade brings the matching modules.
  mkdir -p "$w/$2"
  deb "$2" "$kver" amd64 "$3, newest kernel" "Depends: linux-klp (= $kver), $2-$rel (= $kver)"
}

kernel() {
  rel=$(cat "$x/linux-klp/usr/share/kernel/klp/kernel.release")
  kver=$(pkgver linux-klp)$rev
  if [ -e "$pool/linux-klp_${kver}_amd64.deb" ]; then echo "kept  kernel $rel"; return; fi
  split=$x/module-groups.list all=$w/all
  mkdir -p "$all"
  cp -a "$x/linux-klp/lib/modules/$rel/kernel" "$x/linux-klp-extra-modules/lib/modules/$rel/kernel" "$all/"
  (cd "$all/kernel" && find . -name '*.ko.gz' | sed 's|^\./||; s|\.ko\.gz$||' | sort) > "$w/shipped"
  grep -v '^#' "$split" | cut -f3 | sort > "$w/listed"
  comm -13 "$w/shipped" "$w/listed" | sed 's/^/listed, not in this kernel: /'
  comm -23 "$w/shipped" "$w/listed" | sed 's/^/not in module-groups.list: /' > "$w/unlisted"
  [ ! -s "$w/unlisted" ] || { cat "$w/unlisted" >&2; exit 1; }

  p=linux-image-$rel r=$w/linux-image-$rel
  mkdir -p "$r/boot" "$r/DEBIAN"
  modules main "$r"
  cp "$x/linux-klp/lib/modules/$rel"/modules.{order,builtin,builtin.modinfo} "$r/usr/lib/modules/$rel/"
  sed -i 's/\.ko\.gz$/.ko.xz/' "$r/usr/lib/modules/$rel/modules.order"
  cp "$x/linux-klp/boot/config-$rel" "$x/linux-klp/boot/System.map-$rel" "$r/boot/"
  openssl x509 -in "$MODULE_KEY" -out "$w/cert.pem"
  sbsign --key "$MODULE_KEY" --cert "$w/cert.pem" --output "$r/boot/vmlinuz-$rel" "$x/linux-klp/boot/vmlinuz-klp"
  sbverify --cert "$w/cert.pem" "$r/boot/vmlinuz-$rel"
  chmod 644 "$r/boot/vmlinuz-$rel"
for h in preinst postinst prerm postrm; do cat > "$r/DEBIAN/$h" <<E
#!/bin/sh
set -e
version=$rel
image=/boot/vmlinuz-\$version
E
done
cat >> "$r/DEBIAN/postinst" <<'E'
[ "$1" = configure ] || exit 0
depmod "$version"
linux-run-hooks image postinst "$version" "$image" -- "$@"
E
cat >> "$r/DEBIAN/preinst" <<'E'
[ "$1" != abort-upgrade ] || exit 0
linux-run-hooks image preinst "$version" "$image" -- "$@"
E
cat >> "$r/DEBIAN/prerm" <<'E'
[ "$1" = remove ] || exit 0
linux-check-removal "$version"
linux-run-hooks image prerm "$version" "$image" -- "$@"
E
cat >> "$r/DEBIAN/postrm" <<'E'
if command -v linux-run-hooks >/dev/null; then
  linux-run-hooks image postrm "$version" "$image" -- "$@"
fi
case $1 in remove | purge)
  rm -f /lib/modules/"$version"/modules.*
  rmdir /lib/modules/"$version" 2>/dev/null || :
esac
E
  deb "$p" "$kver" amd64 "Livepatchable kernel $rel for VMs" "Pre-Depends: linux-base (>= 4.12~)
Depends: kmod, initramfs-tools | linux-initramfs-tool
Recommends: apparmor"
  optional cloud linux-klp-cloud-modules "AWS, Azure, Google, VMware, Xen and NVMe drivers for klp kernels"
  optional extras linux-klp-extra-modules "Less common modules for klp kernels (CVEs not reviewed)"

  r=$w/linux-klp
  mkdir -p "$r/DEBIAN" "$r/etc/default/grub.d" "$r/usr/share/kernel/klp" "$r/usr/share/klp"
  echo "$rel" > "$r/usr/share/kernel/klp/kernel.release"
  openssl x509 -in "$w/cert.pem" -outform DER -out "$r/usr/share/klp/secure-boot.der"
  cat > "$r/etc/default/grub.d/klp.cfg" <<'EOF'
# The klp kernel's built-in LSM list leaves out AppArmor; Debian's kernels are unaffected.
GRUB_CMDLINE_LINUX="$GRUB_CMDLINE_LINUX security=apparmor"
EOF
  echo /etc/default/grub.d/klp.cfg > "$r/DEBIAN/conffiles"
  for s in postinst:configure postrm:remove; do
    cat > "$r/DEBIAN/${s%:*}" <<EOF
#!/bin/sh
set -e
[ "\$1" = ${s#*:} ] || exit 0
[ ! -e /boot/grub/grub.cfg ] || ! command -v update-grub >/dev/null || update-grub
EOF
  done
  deb linux-klp "$kver" amd64 "Livepatched kernel for VMs (newest kernel and its livepatches)" \
    "Depends: linux-image-$rel (= $kver), linux-klp-livepatch"
}

common() {
  toolver=$(pkgver klp-tools)$rev lpver=$(pkgver linux-klp-livepatch)$rev mitver=$(pkgver klp-mitigations)$rev
  p=klp-tools r=$w/$p; mkdir -p "$r/DEBIAN" "$r/usr/sbin" "$r/usr/lib/systemd/system"
  sed -e "s/^VERSION=.*/VERSION=$toolver/" \
      -e 's/\[ "$(apk version -t "$a" "$b")" = "<" \]/dpkg --compare-versions "$a" lt "$b"/' \
      -e 's/for apk version -t/for dpkg --compare-versions/' "$x/klp-tools/usr/sbin/klp" > "$r/usr/sbin/klp"
  if grep -q 'apk version' "$r/usr/sbin/klp"; then echo "klp still calls apk" >&2; exit 1; fi
  grep -q 'dpkg --compare-versions "$a" lt "$b"' "$r/usr/sbin/klp"
  chmod 755 "$r/usr/sbin/klp"
  cat > "$r/usr/lib/systemd/system/klp.service" <<'E'
[Unit]
Description=Apply livepatches for the running kernel
ConditionPathIsDirectory=/sys/kernel/livepatch
ConditionVirtualization=!container
After=local-fs.target systemd-modules-load.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/klp apply

[Install]
WantedBy=multi-user.target
E
  echo 'interest-noawait /usr/lib/klp' > "$r/DEBIAN/triggers"
  cat > "$r/DEBIAN/postinst" <<'E'
#!/bin/sh
set -e
case $1 in
configure)
  if command -v deb-systemd-helper >/dev/null; then
    deb-systemd-helper enable klp.service >/dev/null || :
    [ ! -d /run/systemd/system ] || systemctl daemon-reload || :
  fi
  /usr/sbin/klp apply || echo "klp: livepatch not applied, see 'klp status'" >&2
  ;;
triggered)
  /usr/sbin/klp apply || echo "klp: livepatch not applied, see 'klp status'" >&2
  ;;
esac
E
  cat > "$r/DEBIAN/postrm" <<'E'
#!/bin/sh
set -e
if [ "$1" = purge ]; then
  ! command -v deb-systemd-helper >/dev/null || deb-systemd-helper purge klp.service >/dev/null || :
  rm -rf /var/lib/klp
fi
[ ! -d /run/systemd/system ] || systemctl daemon-reload || :
E
  deb "$p" "$toolver" all "Apply and report livepatches for klp kernels" "Depends: kmod, util-linux, bsdutils, klp-mitigations"

  p=linux-klp-livepatch r=$w/$p; mkdir -p "$r/usr/lib"; cp -a "$x"/linux-klp-livepatch/usr/lib/klp "$r/usr/lib/"
  deb "$p" "$lpver" amd64 "Livepatches for running klp kernels" "Depends: klp-tools"
  p=klp-mitigations r=$w/$p; mkdir -p "$r/usr/share"; cp -a "$x"/klp-mitigations/usr/share/klp "$r/usr/share/"
  deb "$p" "$mitver" all "Workarounds for kernel CVEs awaiting a reboot"
}

mkdir -p "$pool"
"$what"

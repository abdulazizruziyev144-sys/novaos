#!/usr/bin/env bash
# Prepare, add logo assets, resolve packages, build, gate, and only then promote the headless v0.2 ISO.
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
export LC_ALL=C TZ=UTC
umask 022
HERE=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
# shellcheck source=lib-v0.2.sh
. "$HERE/scripts/lib-v0.2.sh"
P=$HERE/profile-v0.2 W=$HERE/work-v0.2 PART=$HERE/out-v0.2.partial OUT=$HERE/out-v0.2
ISO=novaos-0.2-x86_64.iso
MKARCHISO=${MKARCHISO:-mkarchiso}
MIN_FREE_GIB=${MIN_FREE_GIB:-15}

gate() { # an exit status of 0 from mkarchiso is not evidence
    local A=$W/x86_64/airootfs init f entry lines list path want mode u
    [[ -s $PART/$ISO ]] || die "no $ISO produced"
    if grep -nE '==> ERROR|command failed to execute correctly|errors were encountered during the build|Cannot change permissions|boot mode is deprecated' \
        "$HERE/build-v0.2.log"; then die "the build log contains the failures above"; fi
    (cd "$W/iso/arch/x86_64" && sha512sum -c --quiet airootfs.sha512) || die "squashfs hash mismatch"
    [[ -s $W/iso/arch/boot/x86_64/vmlinuz-linux ]] || die "no kernel on the ISO"
    init=$(lsinitcpio "$W/iso/arch/boot/x86_64/initramfs-linux.img")
    for f in hooks/archiso hooks/plymouth hooks/novaos_shell themes/novaos-splash/novaos-splash.script themes/novaos-splash/logo.png; do
        grep -q "$f\$" <<<"$init" || die "live initramfs lacks $f"
    done
    entry=$(find "$W/iso" -path '*loader/entries/01-archiso-linux.conf')
    grep -q '^options .*quiet splash' "$entry" || die "default UEFI entry is not silent"
    entry=$(find "$W/iso" -path '*loader/entries/05-novaos-rescue.conf')
    ! grep -qE '^options .*(quiet|splash)' "$entry" || die "rescue entry is not verbose"
    grep -qx 'timeout 0' "$(find "$W/iso" -path '*loader/loader.conf')" || die "boot menu is not hidden"
    lines=$(grep -rh 'archisobasedir=' "$W/iso" --include='*.conf' --include='*.cfg' --exclude='archiso_pxe*')
    ! grep -qv 'checksum=y copytoram=n' <<<"$lines" || die "a boot entry skips squashfs verification"
    list=$("${SUDO[@]}" unsquashfs -lln "$W/iso/arch/x86_64/airootfs.sfs")
    ! grep -q 'squashfs-root/etc/ssh/ssh_host_' <<<"$list" || die "SSH host keys are baked into the image"
    ! grep -qE 'squashfs-root/usr/bin/(plasmashell|sddm)$' <<<"$list" || die "a desktop stack is in the headless image"
    while read -r path want; do
        mode=$(awk -v p="squashfs-root$path" '$NF == p { print $1 }' <<<"$list")
        [[ $mode == "$want" ]] || die "image $path is '${mode:-missing}', expected $want"
    done <<'MODES'
/usr/local/bin/novaos-install -rwxr-xr-x
/usr/local/bin/novaos-doctor -rwxr-xr-x
/usr/local/bin/novaos-health -rwxr-xr-x
/usr/local/bin/novaos-channel -rwxr-xr-x
/usr/local/lib/novaos/firstboot -rwxr-xr-x
/etc/sudoers.d/10-novaos-wheel -r--r-----
/usr/share/novaos/logo.txt -rw-r--r--
MODES
    "${SUDO[@]}" grep -qx 'PRETTY_NAME="NovaOS 0.2"' "$A/etc/os-release" || die "wrong os-release"
    for u in novaos-net novaos-boot-guard novaos-firstboot NetworkManager-wait-online; do
        [[ $("${SUDO[@]}" systemctl --root="$A" is-enabled "$u.service" 2>/dev/null) == enabled ]] || die "$u is not enabled"
    done
    for u in systemd-networkd.service iwd.service systemd-resolved.service; do
        [[ $("${SUDO[@]}" systemctl --root="$A" is-enabled "$u" 2>/dev/null) == masked ]] || die "$u is not masked"
    done
    dangling_in_image "$A" || die "image has dangling unit symlinks"
    log "image gate passed"
}

promote() {
    "${SUDO[@]}" chown "$(id -u):$(id -g)" "$PART" "$PART/$ISO"
    (cd "$PART" && sha256sum "$ISO" >"$ISO.sha256")
    python3 - "$PART" "$ISO" "$W/iso/arch" "$SOURCE_DATE_EPOCH" "$snapshot" "$V01_SHA256" <<'PY'
import datetime, json, os, sys
part, iso, arch, epoch, snapshot, baseline = sys.argv[1:7]
pkgs = [l.split() for l in open(f'{arch}/pkglist.x86_64.txt') if l.strip()]
manifest = {
    'iso': iso,
    'sha256': open(f'{part}/{iso}.sha256').read().split()[0],
    'size_bytes': os.path.getsize(f'{part}/{iso}'),
    'profile': 'profile-v0.2',
    'variant': 'headless',
    'archive_date': snapshot,
    'kernel': next((p[1] for p in pkgs if p[0] == 'linux'), None),
    'package_count': len(pkgs),
    'squashfs_sha512': open(f'{arch}/x86_64/airootfs.sha512').read().split()[0],
    'source_date_epoch': int(epoch),
    'built_at': datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
    'baseline_v01_sha256': baseline,
}
with open(f'{part}/{iso}.manifest.json', 'w') as fh:
    json.dump(manifest, fh, indent=2)
    fh.write('\n')
PY
    mkdir -p "$OUT"
    mv -f -- "$PART/$ISO" "$PART/$ISO.sha256" "$PART/$ISO.manifest.json" "$OUT/"
    rmdir "$PART"
    (cd "$OUT" && sha256sum -c --quiet "$ISO.sha256")
}

for c in "$MKARCHISO" pacman unsquashfs lsinitcpio findmnt python3 systemctl; do
    command -v "$c" >/dev/null || die "missing host command: $c"
done
"$HERE/scripts/prepare-v0.2.sh"
"$HERE/scripts/install-logo-assets.sh"
audit_profile "$P"

mounts=$(findmnt -rno TARGET || true)
! grep -qF "$W/" <<<"$mounts" || die "mounts are still active under $W; unmount them first"
"${SUDO[@]}" rm -rf -- "$W" "$PART" # a reused work dir makes mkarchiso skip steps
(($(df -Pk "$HERE" | awk 'NR == 2 { print $4 }') > MIN_FREE_GIB * 1024 * 1024)) || die "need $MIN_FREE_GIB GiB free"
mkdir -p "$PART"
snapshot=$(sed -n 's/^ARCHIVE_DATE=//p' "$P/airootfs/etc/novaos/archive.conf")
SOURCE_DATE_EPOCH=$(date -u -d "${snapshot//\//-}" +%s)

log "resolving packages against the $snapshot archive"
db=$(mktemp -d)
chmod 755 "$db" # pacman downloads as an unprivileged user
"${SUDO[@]}" pacman --config "$P/pacman.conf" --dbpath "$db" --logfile /dev/null -Sy >/dev/null || die "cannot sync the archive"
"${SUDO[@]}" pacman --config "$P/pacman.conf" --dbpath "$db" --logfile /dev/null --noconfirm -Sp - <"$P/packages.x86_64" >/dev/null ||
    die "package resolution failed; nothing was built"
"${SUDO[@]}" rm -rf -- "$db"

"${SUDO[@]}" env SOURCE_DATE_EPOCH="$SOURCE_DATE_EPOCH" "$MKARCHISO" -v -w "$W" -o "$PART" "$P" 2>&1 |
    tee "$HERE/build-v0.2.log" || die "mkarchiso failed; see $HERE/build-v0.2.log"
gate
promote
verify_v01
log "ISO:      $OUT/$ISO"
log "checksum: $OUT/$ISO.sha256"
log "manifest: $OUT/$ISO.manifest.json"

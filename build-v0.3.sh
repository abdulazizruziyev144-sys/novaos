#!/usr/bin/env bash
# Build NovaOS 0.3: archiso v92 releng + v0.2 files from the released ISO + v0.3/.
# Usage: sudo ./build-v0.3.sh          (PROFILE_ONLY=1 stops after assembling the profile)
set -Eeuo pipefail
shopt -s inherit_errexit
export LC_ALL=C TZ=UTC
umask 022

HERE=$(dirname "$(readlink -f "$0")")
B=$HERE/build-v0.3 P=$HERE/build-v0.3/profile W=$HERE/build-v0.3/work OUT=$HERE/out-v0.3
R=$P/airootfs
BASE_URL=https://github.com/mvpzcs2/novaos/releases/download/v0.2/novaos-0.2-x86_64.iso
BASE_SHA=83dc4b7a4835475834d3f96141d02650b032a9afc00ac1053ba2a4126d50c6b3
ARCHISO_COMMIT=8e3ead17e1e5cfde503534d23be918b8787d3dd3
BASE_ISO=${BASE_ISO:-$HERE/novaos-0.2-x86_64.iso}
ISO=novaos-0.3-x86_64.iso
QUIET='quiet splash loglevel=3 rd.udev.log_level=3 udev.log_level=3 systemd.show_status=false'
RESCUE='systemd.unit=multi-user.target systemd.show_status=true plymouth.enable=0 disablehooks=plymouth'
LIVE='checksum=y copytoram=n cow_spacesize=2G zswap.enabled=0'

die() { printf '[v0.3] ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '[v0.3] %s\n' "$*"; }

prepare() {
    local path f c entries sys head block
    [[ -f $BASE_ISO ]] || curl -fL -o "$BASE_ISO" "$BASE_URL"
    echo "$BASE_SHA  $BASE_ISO" | sha256sum -c --quiet || die "base ISO checksum mismatch"
    rm -rf -- "$B"
    mkdir -p "$B/iso"
    git clone -q --depth 1 --branch v92 https://github.com/archlinux/archiso "$B/archiso"
    [[ $(git -C "$B/archiso" rev-parse HEAD) == "$ARCHISO_COMMIT" ]] || die "archiso v92 moved"
    cp -a "$B/archiso/configs/releng" "$P"

    bsdtar -xf "$BASE_ISO" -C "$B/iso" arch/x86_64/airootfs.sfs
    mapfile -t paths <"$HERE/v0.3/baseline.files"
    unsquashfs -q -n -no-xattrs -d "$B/base" "$B/iso/arch/x86_64/airootfs.sfs" "${paths[@]}" >/dev/null
    rm -rf -- "$R/etc/systemd/system" # the v0.2 copy is the complete, final unit set
    for path in "${paths[@]}"; do
        [[ -e $B/base/$path || -L $B/base/$path ]] || die "base ISO lacks $path"
    done
    cp -a --remove-destination "$B/base/." "$R/"
    cp -a --remove-destination "$HERE/v0.3/airootfs/." "$R/"
    cp "$HERE/v0.3/packages.x86_64" "$P/packages.x86_64"

    # installed slots: keep zswap from sitting in front of zram
    sed -i 's/rw panic=10 novaos.slot=%s/rw panic=10 zswap.enabled=0 novaos.slot=%s/' "$R/usr/local/bin/novaos-install"
    grep -q 'zswap.enabled=0 novaos.slot=' "$R/usr/local/bin/novaos-install" || die "installer zswap patch failed"

    # identity and versions
    sed -i 's/0\.2/0.3/g' "$R/etc/os-release" "$R/etc/motd" "$R/etc/tmpfiles.d/novaos-issue.conf"
    sed -i 's/NovaOS 0\.2/NovaOS 0.3/g' "$R/usr/local/bin/novaos-install"
    local snapshot
    snapshot=$(sed -n 's/^ARCHIVE_DATE=//p' "$R/etc/novaos/archive.conf")
    [[ $snapshot =~ ^[0-9]{4}/[0-9]{2}/[0-9]{2}$ ]] || die "bad archive date"
    sed -i "s|^Include = /etc/pacman.d/mirrorlist|Server = https://archive.archlinux.org/repos/$snapshot/\$repo/os/\$arch|" "$P/pacman.conf"

    cat >>"$P/profiledef.sh" <<'PROFILE'
iso_name="novaos"
iso_label="NOVAOS_03"
iso_publisher="NovaOS"
iso_application="NovaOS 0.3 Live"
iso_version="0.3"
file_permissions+=(
  ["/etc/sudoers.d/10-novaos-wheel"]="0:0:440"
  ["/usr/local/bin/novaos-install"]="0:0:755"
  ["/usr/local/bin/novaos-doctor"]="0:0:755"
  ["/usr/local/bin/novaos-health"]="0:0:755"
  ["/usr/local/bin/novaos-channel"]="0:0:755"
  ["/usr/local/bin/novaos-faults"]="0:0:755"
  ["/usr/local/bin/nova"]="0:0:755"
  ["/usr/local/bin/novaos-welcome"]="0:0:755"
  ["/usr/local/lib/novaos/firstboot"]="0:0:755"
  ["/usr/local/lib/novaos/boot-guard"]="0:0:755"
  ["/usr/local/lib/novaos/sync-kernel"]="0:0:755"
  ["/usr/local/lib/novaos/live-session"]="0:0:755"
  ["/usr/local/lib/novaos/wallpaper-once"]="0:0:755"
)
PROFILE

    # boot menus: silent by default, verbose rescue entry
    for f in "$P"/efiboot/loader/entries/*.conf "$P/syslinux/archiso_sys-linux.cfg" "$P"/grub/{grub,loopback}.cfg; do
        sed -i "/archisobasedir=/s/\$/ $LIVE/" "$f"
    done
    entries=$P/efiboot/loader/entries sys=$P/syslinux/archiso_sys-linux.cfg head=$P/syslinux/archiso_head.cfg
    sed -e 's/^title .*/title    NovaOS 0.3 rescue (verbose TTY)/' -e 's/^sort-key .*/sort-key 01z/' \
        -e "/^options /s/\$/ $RESCUE/" "$entries/01-archiso-linux.conf" >"$entries/05-novaos-rescue.conf"
    sed -i -e 's/^title .*/title    NovaOS 0.3/' -e "/^options /s/\$/ $QUIET/" "$entries/01-archiso-linux.conf"
    sed -i 's/^title .*/title    NovaOS 0.3 with speech (verbose)/' "$entries"/02-*speech*.conf
    printf 'timeout 0\ndefault 01-archiso-linux.conf\nbeep off\n' >"$P/efiboot/loader/loader.conf"

    block=$(awk '$1 == "LABEL" { on = ($2 ~ /^arch(64)?$/) } on && ($1 == "LINUX" || $1 == "INITRD" || $1 == "APPEND")' "$sys")
    [[ $(grep -c '^APPEND' <<<"$block") == 1 ]] || die "unexpected syslinux layout"
    sed -i "0,/^APPEND /s/^APPEND .*/& $QUIET/" "$sys"
    printf '\nLABEL novaosrescue\nMENU LABEL NovaOS 0.3 ^rescue (verbose TTY)\n%s %s\n' "$block" "$RESCUE" >>"$sys"
    sed -i 's/^MENU TITLE .*/MENU TITLE NovaOS/' "$head"
    sed -i 's/^MENU LABEL Arch Linux install medium (%ARCH%, BIOS)\(.*\)/MENU LABEL NovaOS 0.3\1/' "$sys"
    printf 'MENU HIDDEN\nMENU AUTOBOOT  \n' >>"$head"
    sed -i 's/^TIMEOUT .*/TIMEOUT 30/' "$P/syslinux/archiso_sys.cfg"

    c=$R/etc/mkinitcpio.conf.d/archiso.conf
    sed -i '/^HOOKS=/s/ udev / udev plymouth novaos_shell /' "$c"
    grep -q 'udev plymouth novaos_shell ' "$c" || die "could not add splash hooks"

    for f in "$R"/usr/local/bin/* "$R/usr/local/lib/novaos/live-session"; do [[ -f $f ]] || die "missing $f"; done
    [[ $(readlink "$R/etc/systemd/system/display-manager.service") == */lightdm.service ]] || die "LightDM not enabled"
    SOURCE_DATE_EPOCH=$(date -u -d "${snapshot//\//-}" +%s)
    export SOURCE_DATE_EPOCH
}

gate() { # exit status 0 from mkarchiso is not evidence
    local A=$W/x86_64/airootfs list path mode init p entry
    [[ -s $OUT/$ISO ]] || die "no ISO produced"
    ! grep -nE '==> ERROR|command failed to execute correctly|errors were encountered' "$B/build.log" || die "errors in build log"
    (cd "$W/iso/arch/x86_64" && sha512sum -c --quiet airootfs.sha512) || die "squashfs hash mismatch"
    list=$(unsquashfs -lln "$W/iso/arch/x86_64/airootfs.sfs")
    while read -r path mode; do
        [[ $(awk -v p="squashfs-root$path" '$NF == p { print $1 }' <<<"$list") == "$mode" ]] || die "$path: missing or not $mode"
    done <<'MODES'
/usr/local/bin/novaos-install -rwxr-xr-x
/usr/local/bin/novaos-doctor -rwxr-xr-x
/usr/local/bin/novaos-health -rwxr-xr-x
/usr/local/bin/novaos-channel -rwxr-xr-x
/usr/local/bin/nova -rwxr-xr-x
/usr/local/bin/novaos-welcome -rwxr-xr-x
/usr/local/lib/novaos/live-session -rwxr-xr-x
/usr/local/lib/novaos/wallpaper-once -rwxr-xr-x
/etc/sudoers.d/10-novaos-wheel -r--r-----
/etc/systemd/zram-generator.conf -rw-r--r--
/etc/xdg/xfce4/terminal/terminalrc -rw-r--r--
/usr/bin/lightdm -rwxr-xr-x
/usr/bin/xfce4-session -rwxr-xr-x
/usr/share/xsessions/xfce.desktop -rw-r--r--
MODES
    ! grep -qE 'squashfs-root/etc/(ssh/ssh_host_|sudoers\.d/20-novaos-live|lightdm/lightdm\.conf\.d/60-novaos)' <<<"$list" ||
        die "host keys or live-only config baked into the image"
    ! grep -qE 'squashfs-root/usr/bin/(plasmashell|sddm|Hyprland)$' <<<"$list" || die "excluded desktop present"
    [[ $(systemctl --root="$A" get-default) == graphical.target ]] || die "default target is not graphical"
    [[ $(readlink "$A/etc/systemd/system/display-manager.service") == */lightdm.service ]] || die "LightDM not enabled"
    for p in NetworkManager novaos-firstboot novaos-live-session vmtoolsd; do
        [[ $(systemctl --root="$A" is-enabled "$p.service" 2>/dev/null) == enabled ]] || die "$p not enabled"
    done
    grep -qx 'PRETTY_NAME="NovaOS 0.3"' "$A/etc/os-release" || die "wrong os-release"
    init=$(lsinitcpio "$W/iso/arch/boot/x86_64/initramfs-linux.img")
    for p in hooks/archiso hooks/plymouth hooks/novaos_shell; do
        grep -q "$p\$" <<<"$init" || die "initramfs lacks $p"
    done
    entry=$(find "$W/iso" -name 01-archiso-linux.conf)
    grep -q '^options .*checksum=y .*zswap.enabled=0 .*quiet splash' "$entry" || die "default entry wrong"
    log "image gate passed"
}

for c in git curl bsdtar unsquashfs sha256sum; do command -v "$c" >/dev/null || die "missing command: $c"; done
prepare
if [[ ${PROFILE_ONLY:-0} == 1 ]]; then log "profile ready: $P"; exit 0; fi
((EUID == 0)) || die "run with sudo"
for c in pacman mkarchiso lsinitcpio systemctl; do command -v "$c" >/dev/null || die "missing command: $c"; done

db=$(mktemp -d)
chmod 755 "$db"
pacman --config "$P/pacman.conf" --dbpath "$db" --logfile /dev/null -Sy >/dev/null || die "cannot sync the archive"
pacman --config "$P/pacman.conf" --dbpath "$db" --logfile /dev/null --noconfirm -Sp - <"$P/packages.x86_64" >/dev/null ||
    die "package resolution failed; nothing was built"
rm -rf -- "$db"

rm -rf -- "$OUT"
"$B/archiso/archiso/mkarchiso" -v -w "$W" -o "$OUT" "$P" 2>&1 | tee "$B/build.log"
gate
(cd "$OUT" && sha256sum "$ISO" >"$ISO.sha256")
log "ISO: $OUT/$ISO"

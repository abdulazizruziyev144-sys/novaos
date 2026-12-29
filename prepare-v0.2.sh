#!/usr/bin/env bash
# prepare-v0.2.sh [--restage]: rebuild the headless profile-v0.2 from the frozen v0.1 profile/.
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
HERE=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
# shellcheck source=lib-v0.2.sh
. "$HERE/scripts/lib-v0.2.sh"
STAGE=$HERE/v0.2 BASE=$HERE/profile P=$HERE/profile-v0.2
R=$P/airootfs S=$P/airootfs/etc/systemd/system
QUIET='quiet splash loglevel=3 rd.udev.log_level=3 udev.log_level=3 systemd.show_status=false'
RESCUE='systemd.unit=multi-user.target systemd.show_status=true plymouth.enable=0 disablehooks=plymouth'

restage() { # regenerate SHA256SUMS and manifest.json after an intentional overlay edit
    python3 - "$STAGE" <<'PY'
import hashlib, json, os, sys
root = sys.argv[1]
files = ['packages.add'] + sorted(os.path.relpath(os.path.join(d, f), root)
                                  for d, _, names in os.walk(os.path.join(root, 'airootfs')) for f in names)
rows = []
for rel in files:
    with open(os.path.join(root, rel), 'rb') as fh:
        rows.append({'path': rel, 'sha256': hashlib.sha256(fh.read()).hexdigest()})
with open(os.path.join(root, 'SHA256SUMS'), 'w') as fh:
    fh.writelines(f"{r['sha256']}  {r['path']}\n" for r in rows)
with open(os.path.join(root, 'manifest.json'), 'w') as fh:
    json.dump({'name': 'NovaOS overlay', 'version': '0.2', 'file_count': len(rows), 'files': rows}, fh, indent=2)
    fh.write('\n')
PY
}
if [[ ${1:-} == --restage ]]; then restage; log "overlay manifest regenerated"; exit 0; fi

(cd "$STAGE" && sha256sum -c --quiet SHA256SUMS) || die "staged overlay changed; if intended run: $0 --restage"
diff <(cd "$STAGE" && { echo packages.add; find airootfs -type f; } | LC_ALL=C sort) \
    <(awk '{ print $2 }' "$STAGE/SHA256SUMS" | LC_ALL=C sort) >/dev/null ||
    die "overlay has files missing from SHA256SUMS; if intended run: $0 --restage"
verify_v01
grep -qx 'iso_version="0.1"' "$BASE/profiledef.sh" || die "profile/ is not the v0.1 profile"

# v0.2 replaces these v0.1 files. Do not silently discard fixes made to them.
while read -r want rel; do
    read -r got _ < <(sha256sum -- "$BASE/airootfs/$rel")
    [[ $got == "$want" ]] && continue
    [[ ${ALLOW_TOOL_DRIFT:-0} == 1 ]] || die "profile/airootfs/$rel differs from what v0.1 shipped; review it, then set ALLOW_TOOL_DRIFT=1"
    log "WARNING: replacing your modified $rel"
done <<'HASHES'
44a26e1cde3c49aa95d456634db7cc2feb38c372fd1fd099a1fb9e552a6d0b5f usr/local/bin/novaos-install
da2da613406530f94aa8ee62b3b1834de6d6bb34b57f15e1312314a61df5a07a usr/local/bin/novaos-doctor
91c35046e7a9d5dc73e0decef359e110d952cb694aa458df8ab37ed55e2ba21d etc/systemd/system/getty@tty1.service.d/override.conf
HASHES

snapshot=$(sed -n 's|^Server = https://archive\.archlinux\.org/repos/\([0-9/]\{10\}\)/.*|\1|p' "$BASE/pacman.conf" | sort -u)
[[ $snapshot =~ ^[0-9]{4}/[0-9]{2}/[0-9]{2}$ ]] || die "profile/pacman.conf is not pinned to exactly one archive date"

rm -rf -- "$P"
cp -a "$BASE" "$P"
cp -a --remove-destination "$STAGE/airootfs/." "$R/"
# optional layer of your own, applied last: v0.2/custom/airootfs and v0.2/custom/packages.add
[[ ! -d $STAGE/custom/airootfs ]] || cp -a --remove-destination "$STAGE/custom/airootfs/." "$R/"

sed -i -E 's/^iso_label=.*/iso_label="NOVAOS_02"/; s/^iso_version=.*/iso_version="0.2"/' "$P/profiledef.sh"
cat >>"$P/profiledef.sh" <<'PERMS'
file_permissions+=(
  ["/usr/local/bin/novaos-health"]="0:0:755"
  ["/usr/local/bin/novaos-channel"]="0:0:755"
  ["/usr/local/lib/novaos/firstboot"]="0:0:755"
  ["/etc/sudoers.d/10-novaos-wheel"]="0:0:440"
)
PERMS
if [[ -d $STAGE/custom/airootfs ]]; then
    while IFS= read -r -d '' f; do
        [[ $(head -c2 "$f" | tr -d '\0') == '#!' ]] || continue
        printf 'file_permissions["%s"]="0:0:755"\n' "${f#"$STAGE/custom/airootfs"}" >>"$P/profiledef.sh"
    done < <(find "$STAGE/custom/airootfs" -type f -print0)
fi

# identity
rm -f -- "$R/etc/hostname" "$R/etc/hosts"
echo novaos >"$R/etc/hostname"
printf '127.0.0.1 localhost\n::1 localhost\n127.0.1.1 novaos.localdomain novaos\n' >"$R/etc/hosts"
sed -i -E 's/^PRETTY_NAME=.*/PRETTY_NAME="NovaOS 0.2"/; s/^VERSION_ID=.*/VERSION_ID="0.2"/' "$R/etc/os-release"
rm -f -- "$R"/etc/ssh/ssh_host_*
rm -f -- "$S/multi-user.target.wants/hv_fcopy_daemon.service" # unit no longer in the hyperv package
ln -sfn ../novaos-firstboot.service "$S/multi-user.target.wants/novaos-firstboot.service"
ln -sfn /usr/lib/systemd/system/multi-user.target "$S/default.target"
mkdir -p "$R/etc/novaos" "$R/etc/pacman.d"
echo "ARCHIVE_DATE=$snapshot" >"$R/etc/novaos/archive.conf"
printf '# managed by novaos-channel\nServer = https://archive.archlinux.org/repos/%s/%s\n' "$snapshot" "\$repo/os/\$arch" >"$R/etc/pacman.d/mirrorlist"
{ cat "$P/packages.x86_64" "$STAGE/packages.add"; [[ ! -f $STAGE/custom/packages.add ]] || cat "$STAGE/custom/packages.add"; } |
    sed -E '/^[[:space:]]*(#|$)/d' | LC_ALL=C sort -u >"$P/packages.new"
mv -- "$P/packages.new" "$P/packages.x86_64"

# boot menus: silent default, verbose only when chosen
E=$P/efiboot/loader/entries sys=$P/syslinux/archiso_sys-linux.cfg head=$P/syslinux/archiso_head.cfg
for f in "$E"/*.conf "$sys" "$P"/grub/{grub,loopback}.cfg; do
    sed -i -E '/archisobasedir=/{s/ cow_spacesize=[^ ]+//g; s/$/ cow_spacesize=2G/}' "$f"
done
main=$E/01-archiso-linux.conf
[[ -f $main ]] || die "expected boot entry not found: $main"
sed -e 's/^title .*/title    NovaOS 0.2 rescue (verbose TTY)/' -e 's/^sort-key .*/sort-key 01z/' \
    -e "/^options /s/\$/ $RESCUE/" "$main" >"$E/05-novaos-rescue.conf"
sed -i -e 's/^title .*/title    NovaOS 0.2/' -e "/^options /s/\$/ $QUIET/" "$main"
for f in "$E"/02-*speech*.conf; do sed -i 's/^title .*/title    NovaOS 0.2 with speech (verbose)/' "$f"; done
printf 'timeout 0\ndefault 01-archiso-linux.conf\nbeep off\nconsole-mode keep\n' >"$P/efiboot/loader/loader.conf"

block=$(awk '$1 == "LABEL" { on = ($2 == "arch") } on && ($1 == "LINUX" || $1 == "INITRD" || $1 == "APPEND")' "$sys")
[[ $(grep -c '^APPEND' <<<"$block") == 1 ]] || die "unexpected syslinux layout in $sys"
sed -i -e "0,/^APPEND /s/^APPEND .*/& $QUIET/" -e '/^TEXT HELP$/,/^ENDTEXT$/d' \
    -e 's/^MENU LABEL .*with \^speech$/MENU LABEL NovaOS 0.2 with ^speech (verbose)/' \
    -e 's/^MENU LABEL Arch Linux install medium (%ARCH%, BIOS)$/MENU LABEL NovaOS 0.2/' "$sys"
printf '\nLABEL novaosrescue\nMENU LABEL NovaOS 0.2 ^rescue (verbose TTY)\n%s %s\n' "$block" "$RESCUE" >>"$sys"
sed -i -E 's/^MENU TITLE .*/MENU TITLE NovaOS/; s/^(MENU COLOR timeout(_msg)? +[^ ]+ +)#[0-9a-f]{8} #[0-9a-f]{8}/\1#00000000 #00000000/' "$head"
printf 'MENU HIDDEN\nMENU AUTOBOOT  \nMENU TABMSG  \n' >>"$head"
sed -i -E 's/^TIMEOUT .*/TIMEOUT 30/' "$P/syslinux/archiso_sys.cfg"

# live initramfs: splash early, and never hide an emergency shell
c=$R/etc/mkinitcpio.conf.d/archiso.conf
sed -i -E '/^HOOKS=/{/[( ]plymouth[ )]/!s/([( ])udev /\1udev plymouth novaos_shell /}' "$c"
grep -qE '^HOOKS=.*[( ]udev plymouth novaos_shell ' "$c" || die "could not add plymouth to $c"
echo 'MODULES+=(vmwgfx virtio_gpu)' >"$R/etc/mkinitcpio.conf.d/zz-novaos-splash.conf"

audit_profile "$P"
epoch=$(date -u -d "${snapshot//\//-}" +%s)
find "$P" -exec touch -h -d "@$epoch" {} +
verify_v01
log "profile-v0.2 ready"

# shellcheck shell=bash
# Shared helpers for the v0.2 scripts. The caller sets HERE (the novaos-build directory).
V01_SHA256=5ac1e76b161941d75ffe1e976fa16e6f6219a5f57780febf66c413af2e51ec8c
log() { printf '[v0.2] %s\n' "$*"; }
die() { printf '[v0.2] ERROR: %s\n' "$*" >&2; exit 1; }
SUDO=(); if ((EUID != 0)); then SUDO=(sudo); fi

tree_hash() { # names, types, modes, link targets and contents
    (cd "$1" && find . -printf '%P %y %m %l\n' | LC_ALL=C sort &&
        find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum) | sha256sum | cut -d' ' -f1
}

verify_v01() { # read-only proof that the frozen baseline is unchanged
    local f iso='' got now rec=$HERE/baseline/v0.1-profile.tree.sha256 isonote='ISO NOT CHECKED'
    [[ -d $HERE/profile ]] || die "no v0.1 profile/ in $HERE"
    for f in "${V01_ISO:-}" "$HERE/out/novaos-0.1-x86_64.iso" "$HERE/novaos-0.1-x86_64.iso"; do
        if [[ -f $f ]]; then iso=$f; break; fi
    done
    if [[ -n $iso ]]; then
        read -r got _ < <(sha256sum -- "$iso")
        [[ $got == "$V01_SHA256" ]] || die "v0.1 ISO hash mismatch: $iso is $got"
        isonote='ISO sha256 matches'
    else
        [[ ${ALLOW_MISSING_V01_ISO:-0} == 1 ]] || die "novaos-0.1-x86_64.iso not found: set V01_ISO=/path/to/it"
    fi
    now=$(tree_hash "$HERE/profile")
    mkdir -p "$HERE/baseline"
    if [[ -f $rec ]]; then
        [[ $now == "$(<"$rec")" ]] || die "profile/ differs from the recorded baseline ($rec)"
    else
        echo "$now" >"$rec"; log "recorded the profile/ baseline"
    fi
    log "v0.1: profile/ ${now:0:12} unchanged, $isonote"
}

audit_profile() { # static gate for a prepared profile
    local P=$1 R=$1/airootfs n=0 k v f t perms lines
    bad() { printf '  audit: %s\n' "$*" >&2; n=$((n + 1)); }
    perms=$(bash -c 'declare -A file_permissions=(); source "$1" >/dev/null
        for k in "${!file_permissions[@]}"; do printf "%s\t%s\n" "$k" "${file_permissions[$k]}"; done' _ "$P/profiledef.sh")
    while IFS=$'\t' read -r k v; do
        [[ -e $R$k ]] || bad "file_permissions target missing: $k"
    done <<<"$perms"
    while IFS= read -r -d '' f; do
        k=${f#"$R"}
        [[ $k != /etc/initcpio/* && $(head -c2 "$f" | tr -d '\0') == '#!' ]] || continue
        v=$(awk -F'\t' -v k="$k" '$1 == k { print $2 }' <<<"$perms")
        [[ ${v##*:} =~ ^0?[1357] ]] || bad "script would ship non-executable: $k"
    done < <(find "$R" -type f -print0)
    while IFS= read -r -d '' f; do
        t=$(readlink "$f")
        case $t in
            /dev/null | /usr/* | /run/* | /proc/*) continue ;; # checked against the built image
            /*) t=$R$t ;;
            *) t=${f%/*}/$t ;;
        esac
        [[ -e $t ]] || bad "dangling symlink: ${f#"$R"}"
    done < <(find "$R" -type l -print0)
    [[ ! -L $R/etc/systemd/system/multi-user.target.wants/hv_fcopy_daemon.service ]] || bad "stale hv_fcopy_daemon link"
    if compgen -G "$R/etc/ssh/ssh_host_*" >/dev/null; then bad "pre-baked SSH host keys"; fi
    [[ $(<"$R/etc/hostname") == novaos ]] || bad "hostname is not novaos"
    lines=$(cd "$P" && grep -h 'archisobasedir=' efiboot/loader/entries/*.conf syslinux/archiso_sys-linux.cfg)
    if grep -qv 'checksum=y copytoram=n' <<<"$lines" || grep -qv 'cow_spacesize=2G' <<<"$lines"; then
        bad "a boot entry lacks checksum or cow_spacesize"
    fi
    ((n == 0)) || die "$n audit failure(s)"
    log "profile audit passed"
}

dangling_in_image() { # resolve unit symlinks as the booted system would
    # shellcheck disable=SC2016
    "${SUDO[@]}" bash -c '
        root=$1 bad=0
        while IFS= read -r -d "" l; do
            p=${l#"$root"} n=0
            while [[ -L $root$p && $n -lt 40 ]]; do
                t=$(readlink "$root$p"); n=$((n + 1))
                if [[ $t == /* ]]; then p=$t; else p=$(realpath -ms "${p%/*}/$t"); fi
            done
            [[ $p == /dev/null || -e $root$p ]] || { echo "dangling in image: ${l#"$root"} -> $p"; bad=1; }
        done < <(find "$root/etc/systemd/system" -type l -print0)
        exit $bad' _ "$1"
}

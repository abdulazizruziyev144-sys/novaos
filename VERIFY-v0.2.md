# NovaOS 0.2 (headless): build and verify

## Unpack and build (Arch guest)
```bash
cd ~/novaos-pack/novaos-build
tar -xzf ~/Downloads/novaos-v0.2.tar.gz
sudo pacman -S --needed archiso python-pillow
./scripts/verify-v0.1.sh
./scripts/build-v0.2.sh
(cd out-v0.2 && sha256sum -c novaos-0.2-x86_64.iso.sha256)
```
| Command | Expected |
|---|---|
| `verify-v0.1.sh` | `v0.1: profile/ <12 hex> unchanged, ISO sha256 matches` |
| `build-v0.2.sh` | `image gate passed`, then the ISO, checksum and manifest paths |
| `sha256sum -c` | `novaos-0.2-x86_64.iso: OK` |

If the v0.1 ISO lives elsewhere: `export V01_ISO=/path/novaos-0.1-x86_64.iso`.
The first `verify-v0.1.sh` run records `profile/` as it is now; later runs compare against that record.

**Do not re-run `build-novaos-iso.sh` in `~/novaos-pack`:** it deletes `novaos-build/profile` and `novaos-build/out`, your frozen v0.1.

## VMware
4 GB RAM, 40 GB disk. With the VM powered off, add to the `.vmx`:
```
firmware = "efi"
uefi.secureBoot.enabled = "FALSE"
bios.bootDelay = "3000"
```
The delay gives you time to click into the VM. Snapshot before installing.

| To reach rescue (verbose) | Key |
|---|---|
| Live ISO, UEFI | hold Space as the VM starts |
| Live ISO, BIOS | any key within 3 s |
| Installed system | Esc within 3 s |

## Live ISO
Expected on screen: VMware firmware logo, NovaOS splash, then a bare root prompt.

| Command | Expected |
|---|---|
| `novaos-health; echo $?` | no `[FAIL]` lines, `0` (needs network) |
| `grep PRETTY_NAME /etc/os-release` | `PRETTY_NAME="NovaOS 0.2"` |
| `hostnamectl --static` | `novaos` |
| `getent hosts novaos` | `127.0.1.1  novaos.localdomain novaos` |
| `systemctl get-default` | `multi-user.target` |
| `findmnt -no SIZE /run/archiso/cowspace` | `2G` |
| `grep -o 'quiet splash' /proc/cmdline` | `quiet splash` (empty in rescue) |
| `novaos-channel status` | `pinned 2026/12/01` |
| `fastfetch` | the ASCII N beside system details |

## Install, first boot, update
```bash
novaos-install install --disk /dev/sda      # check the name with lsblk; add --luks later
poweroff                                    # disconnect the ISO
```
The first installed boot shows the splash, then asks for a username (Enter skips).
Update and fault steps are unchanged from the v0.1 `RUNBOOK.md`, using the 0.2 ISO.
`novaos-install status` should show `active=a` with both slots `complete`.

## What can still appear
The VMware firmware logo, a brief GRUB or ISOLINUX version line, and the first-boot username prompt.
If boot seems stuck on the logo, reboot into rescue to read the messages.

## Your own layer
Put files under `v0.2/custom/airootfs/` and package names in `v0.2/custom/packages.add`.
They are applied last. Edits to the shipped overlay need `./scripts/prepare-v0.2.sh --restage`.

## Verification status
| Checked in a sandbox | How |
|---|---|
| Shell lint | `shellcheck` clean |
| prepare, logo assets | real staged v0.1 profile; run twice, identical |
| Baseline guard | refused a changed profile, wrong or missing ISO, changed v0.1 tool |
| Build gate and promotion | test doubles for `mkarchiso`, `pacman`, `lsinitcpio` |
| Splash theme and passphrase bullets | real plymouth, X11 renderer |
| Live boot menus | QEMU: UEFI (`systemd-boot`) and BIOS (`syslinux`) |
| Installed GRUB screen, A/B fallback, `arm-trial` | QEMU (BIOS) with a stand-in image and initramfs |

**Not checked:** a real `mkarchiso` build or boot of the resulting ISO, `mkinitcpio` with plymouth, console silence under real systemd and agetty, first-boot setup, real LUKS, VMware.

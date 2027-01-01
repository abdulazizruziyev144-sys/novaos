# NovaOS 0.3: build and boot check

Status: profile assembly tested; the ISO has not been built or booted.

## Build (Arch Linux host or VM, about 15 GB free)
```bash
sudo pacman -S --needed archiso git curl libarchive squashfs-tools
sudo ./build-v0.3.sh     # runs the pinned archiso v92 mkarchiso, then gate()
(cd out-v0.3 && sha256sum -c novaos-0.3-x86_64.iso.sha256)
```

## QEMU (UEFI)
```bash
sudo pacman -S --needed qemu-desktop edk2-ovmf
cp /usr/share/edk2/x64/OVMF_VARS.4m.fd /tmp/nova-vars.fd
qemu-img create -f qcow2 /tmp/nova.qcow2 40G
qemu-system-x86_64 -enable-kvm -cpu host -smp 2 -m 4G \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
  -drive if=pflash,format=raw,file=/tmp/nova-vars.fd \
  -drive file=/tmp/nova.qcow2,if=virtio -cdrom out-v0.3/novaos-0.3-x86_64.iso \
  -nic user,model=virtio-net-pci -device virtio-vga -display gtk
```

## VMware Workstation Pro
New VM: Linux, "Other Linux 6.x kernel 64-bit", 4 GB RAM, 2 CPUs, 40 GB disk, NAT.
Attach the ISO. With the VM powered off, add to the `.vmx`:
```
firmware = "efi"
uefi.secureBoot.enabled = "FALSE"
```
Start it: `vmrun -T ws start /path/to/novaos.vmx gui`

## Checks (XFCE terminal as `nova`; Ctrl+Alt+F1 gives the root TTY)
| Command | Expected |
|---|---|
| `systemctl get-default` | `graphical.target` |
| `systemctl is-active lightdm novaos-live-session` | `active` twice |
| `whoami; sudo -n true && echo sudo-ok` | `nova`, `sudo-ok` |
| `swapon --show; zramctl` | `/dev/zram0`, zstd |
| `cat /proc/sys/vm/swappiness` | `180` |
| `systemctl show -p TimeoutStartUSec systemd-time-wait-sync` | `45s` |
| `sudo novaos-health; echo $?` | `0` with network |
| `systemctl --failed` | none |

Also check by eye: dark theme, one bottom panel, solid dark background, no panel setup dialog.
Offline boot: `systemd-time-wait-sync` is expected to fail after 45 s; confirm `pacman-init` still ran.

CI: pushing a `novaos-v0*` branch runs `.github/workflows/build-iso.yml`, which builds, gates and uploads the ISO.

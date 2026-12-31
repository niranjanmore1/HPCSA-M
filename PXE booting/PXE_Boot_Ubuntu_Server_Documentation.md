# PXE Network Installation of Ubuntu Server 24.04.5 LTS

**Date:** 31 December 2026  
**Platform:** VMware Workstation  
**Result:** Ubuntu Server installed on the client over the network and booted from its local disk.

## 1. Objective

Install Ubuntu Server on a blank VM using PXE, without attaching any installation media to it.

## 2. Environment

| Item | PXE Server | PXE Client |
|---|---|---|
| Role | DHCP, TFTP, HTTP, NFS | Installation target |
| Lab network | `ens33` on VMnet2, `192.168.130.10/24` (static) | VMnet2, DHCP |
| Internet | `ens37` NAT, `192.168.110.129` | None by default |
| Firmware | Not applicable | BIOS (legacy) |
| RAM / Disk | Not recorded | 4 GB or more / 25 GB |
| Hostname / User | Not recorded | `pxe-client` / `admin1` |

## 3. Boot Sequence

```mermaid
sequenceDiagram
    participant C as PXE Client
    participant S as PXE Server
    C->>S: DHCP request
    S-->>C: IP address and boot file (pxelinux.0)
    C->>S: TFTP request
    S-->>C: pxelinux.0, menu, vmlinuz, initrd
    C->>S: NFS mount of /srv/nfs/ubuntu
    S-->>C: Installer file system
```

## 4. Server Verification

DHCP, TFTP and HTTP were configured beforehand. Verify them before booting the client.

```bash
ip -4 addr show ens33                               # 192.168.130.10/24
sudo ss -ulnp | grep -E ':(67|69)\b'                # DHCP and TFTP listening
sudo ss -tlnp | grep ':80\b'                        # HTTP listening
```

In VMware **Virtual Network Editor**, the local DHCP service on VMnet2 must be disabled.

## 5. NFS Configuration (Server)

Replace the ISO path with the actual location of the file.

```bash
ISO=/path/to/ubuntu-24.04.5-live-server-amd64.iso

sudo apt install -y nfs-kernel-server
sudo mkdir -p /srv/nfs/ubuntu
sudo mount -o loop,ro "$ISO" /srv/nfs/ubuntu
echo '/srv/nfs/ubuntu 192.168.130.0/24(ro,sync,no_subtree_check,no_root_squash)' | sudo tee -a /etc/exports
sudo exportfs -ra
sudo systemctl restart nfs-kernel-server
showmount -e localhost
```

Expected output:

```
Export list for localhost:
/srv/nfs/ubuntu 192.168.130.0/24
```

To keep the ISO mounted after a reboot, add it to `/etc/fstab`:

```bash
echo "$ISO /srv/nfs/ubuntu iso9660 loop,ro,nofail 0 0" | sudo tee -a /etc/fstab
```

## 6. PXE Boot Menu Entry

File: `pxelinux.cfg/default` in the TFTP root. The relevant boot lines are:

```
KERNEL ubuntu/vmlinuz
APPEND initrd=ubuntu/initrd ip=dhcp netboot=nfs nfsroot=192.168.130.10:/srv/nfs/ubuntu ---
```

The menu shows one entry, **Install Ubuntu Server**. Kernel options meant only for the installer must come before `---`.

## 7. Client VM Creation

1. Create a new VM named **PXE Client** (Ubuntu 64-bit) with a 25 GB disk.
2. Set the network adapter to **Custom: VMnet2** and enable **Connect at power on**.
3. Under **Options → Advanced**, select **BIOS** firmware.
4. Power on to firmware and, on the **Boot** tab, move **Network boot from Intel E1000** to the top.
5. Save with **F10**.

## 8. Installation

1. Boot the client and select **Install Ubuntu Server** from the PXE menu.
2. Choose language and keyboard.
3. Keep DHCP for the network.
4. At the mirror check, select **Done**, then **Continue** (offline installation).
5. Select **Use an entire disk** and confirm.
6. Set server name `pxe-client` and user `admin1`.
7. Install OpenSSH server if the option is available.
8. When installation completes, select **Reboot Now**.

## 9. Boot from Local Disk

1. Power off the client.
2. Disable **Connect at power on** for the network adapter.
3. Power on. The VM boots from the hard disk.
4. Reconnect the adapter, then move **Hard Drive** above **Network boot** in the BIOS.

## 10. Verification (Client)

```bash
hostnamectl
lsblk
ip -4 addr
ping -c3 192.168.130.10
cat /proc/cmdline
```

Expected: hostname `pxe-client`, partitions on the 25 GB disk, an address in `192.168.130.0/24`, and 3 ping replies.

If `/proc/cmdline` contains `netboot=nfs`, remove the NFS options from `GRUB_CMDLINE_LINUX_DEFAULT` in `/etc/default/grub` and run `sudo update-grub`.

## 11. Troubleshooting

| Problem | Cause | Solution |
|---|---|---|
| `wget: short write: No space left on device`, `(initramfs)` prompt | The ISO downloaded over HTTP did not fit in client RAM | Boot the live system over NFS instead |
| `Temporary failure resolving 'archive.ubuntu.com'` | No internet on VMnet2 | Continue offline |
| PXE menu appears again after installation | Network is first in boot order | Follow section 9 |
| Login prompt hidden by `cloud-init` messages | First-boot output | Press Enter, or restart the VM |

## 12. Conclusion

The client received its address and boot files from the PXE server, ran the installer over NFS, and now boots Ubuntu Server 24.04.5 LTS from its own disk. HTTP delivery of the full ISO was replaced by NFS because of the client memory limit.

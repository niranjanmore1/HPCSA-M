# PXE Boot Ubuntu Server 26.04.1 on VMware: Complete Setup (BIOS)

## Setup summary

| Item | Value |
|---|---|
| Server IP | `192.168.125.10` |
| Network | `192.168.125.0/24` |
| DHCP range | `192.168.125.130` to `192.168.125.150` |
| Server NIC | `ens33` (check with `ip a`) |
| TFTP root | `/var/lib/tftpboot` |
| ISO | `ubuntu-26.04.1-live-server-amd64.iso` (about 2.8 GB) |
| Client firmware | BIOS |

---

## Part 1: VMware network setup

Both VMs must be on the same isolated network.

**VMware Workstation**

1. Open **Edit → Virtual Network Editor** (as Administrator).
2. Add or select a VMnet and set it to **Host-only**.
3. Uncheck **Use local DHCP service**, because the server VM provides DHCP.
4. Set subnet `192.168.125.0`, mask `255.255.255.0`.
5. Click **Apply**, then **OK**.

**VMware ESXi:** create a port group on a vSwitch with no uplink.

## Part 2: Server VM

- OS: Ubuntu Server
- RAM: 2 GB, CPU: 1–2 cores
- Disk: 20 GB or more
- Network adapter: the isolated VMnet

Installing packages and downloading the ISO need internet access. Add a second adapter set to **NAT** until Parts 3 and 4 are done.

Set the static IP in `/etc/netplan/00-installer-config.yaml` (your filename may differ):

```yaml
network:
  version: 2
  ethernets:
    ens33:
      addresses:
        - 192.168.125.10/24
```

```bash
sudo netplan apply
ip a
```

## Part 3: Install packages

```bash
sudo apt update
sudo apt install -y isc-dhcp-server tftpd-hpa apache2 pxelinux syslinux-common nfs-kernel-server
```

## Part 4: Get the ISO

```bash
cd ~
wget https://releases.ubuntu.com/26.04/ubuntu-26.04.1-live-server-amd64.iso
sudo cp ~/ubuntu-26.04.1-live-server-amd64.iso /var/www/html/
sudo chmod 644 /var/www/html/ubuntu-26.04.1-live-server-amd64.iso
```

## Part 5: Configure DHCP

Replace the contents of `/etc/dhcp/dhcpd.conf`:

```
default-lease-time 600;
max-lease-time 7200;
authoritative;
option arch code 93 = unsigned integer 16;

subnet 192.168.125.0 netmask 255.255.255.0 {
  range 192.168.125.130 192.168.125.150;
  option routers 192.168.125.10;
  next-server 192.168.125.10;

  # BIOS clients
  if option arch = 00:00 {
    filename "pxelinux.0";
  }
  # UEFI clients (needs extra files, not covered here)
  if option arch = 00:07 {
    filename "grubx64.efi";
  }
}
```

In `/etc/default/isc-dhcp-server`:

```
INTERFACESv4="ens33"
```

```bash
sudo systemctl enable isc-dhcp-server
sudo systemctl restart isc-dhcp-server
sudo systemctl status isc-dhcp-server
```

## Part 6: Configure TFTP

`/etc/default/tftpd-hpa`:

```
TFTP_USERNAME="tftp"
TFTP_DIRECTORY="/var/lib/tftpboot"
TFTP_ADDRESS="0.0.0.0:69"
TFTP_OPTIONS="--secure --verbose"
```

```bash
sudo mkdir -p /var/lib/tftpboot
sudo systemctl enable tftpd-hpa
sudo systemctl restart tftpd-hpa
```

The **restart** is required. The service starts on installation with the default folder.

## Part 7: Bootloader, kernel and initrd

```bash
sudo mkdir -p /var/lib/tftpboot/pxelinux.cfg /var/lib/tftpboot/ubuntu
sudo cp /usr/lib/PXELINUX/pxelinux.0 /var/lib/tftpboot/
sudo cp /usr/lib/syslinux/modules/bios/{ldlinux,libcom32,libutil,vesamenu}.c32 /var/lib/tftpboot/

sudo mkdir -p /mnt/ubuntu-iso
sudo mount -o loop,ro ~/ubuntu-26.04.1-live-server-amd64.iso /mnt/ubuntu-iso
sudo cp /mnt/ubuntu-iso/casper/{vmlinuz,initrd} /var/lib/tftpboot/ubuntu/
```

## Part 8: PXE boot menu

Choose **one** method and save it as `/var/lib/tftpboot/pxelinux.cfg/default`. Keep the `APPEND` line on one line, with no `\`.

### Method A: HTTP (client needs 8 GB RAM)

The client downloads the whole ISO into memory.

```
UI vesamenu.c32
DEFAULT ubuntu-server
PROMPT 0
TIMEOUT 50

MENU TITLE PXE Boot Menu

LABEL ubuntu-server
    MENU LABEL Install Ubuntu Server
    KERNEL ubuntu/vmlinuz
    INITRD ubuntu/initrd
    APPEND ip=dhcp url=http://192.168.125.10/ubuntu-26.04.1-live-server-amd64.iso ---
```

### Method B: NFS (for less RAM, about 4 GB)

The client reads files from the server as it needs them.

```
UI vesamenu.c32
DEFAULT ubuntu-server
PROMPT 0
TIMEOUT 50

MENU TITLE PXE Boot Menu

LABEL ubuntu-server
    MENU LABEL Install Ubuntu Server
    KERNEL ubuntu/vmlinuz
    INITRD ubuntu/initrd
    APPEND boot=casper netboot=nfs nfsroot=192.168.125.10:/srv/nfs/ubuntu ip=dhcp ---
```

Set up the NFS share:

```bash
sudo mkdir -p /srv/nfs/ubuntu
sudo mount -o loop,ro /var/www/html/ubuntu-26.04.1-live-server-amd64.iso /srv/nfs/ubuntu
echo '/srv/nfs/ubuntu 192.168.125.0/24(ro,sync,no_subtree_check,fsid=1)' | sudo tee -a /etc/exports
sudo exportfs -ra
sudo systemctl restart nfs-kernel-server
```

To keep the mount after a reboot, add this line to `/etc/fstab`:

```
/var/www/html/ubuntu-26.04.1-live-server-amd64.iso /srv/nfs/ubuntu iso9660 loop,ro 0 0
```

## Part 9: Fix permissions

```bash
sudo chown -R tftp:tftp /var/lib/tftpboot
sudo chmod -R 755 /var/lib/tftpboot
```

## Part 10: Verify the server

```bash
sudo systemctl status isc-dhcp-server tftpd-hpa apache2 --no-pager
ls -lR /var/lib/tftpboot
curl -I http://192.168.125.10/ubuntu-26.04.1-live-server-amd64.iso   # expect 200 OK
ls /srv/nfs/ubuntu/casper/    # Method B only
sudo exportfs -v              # Method B only
```

## Part 11: Create the client VM

| Setting | Value |
|---|---|
| OS type | Ubuntu 64-bit |
| RAM | 8 GB (Method A) or 4 GB (Method B) |
| Disk | 25 GB or more |
| Network adapter | Same isolated VMnet as the server |
| Firmware | BIOS |

To boot from the network, press **F12** at the VMware splash screen, or press **F2** and move network boot to the top.

## Part 12: Boot the client

1. The client gets an IP from the server.
2. It downloads `pxelinux.0` and shows the PXE Boot Menu.
3. After 5 seconds, or on pressing Enter, it loads the kernel and initrd.
4. It loads the live system over HTTP or NFS.
5. The Ubuntu installer starts.

---

## Troubleshooting

### Errors seen during this setup

| Error or symptom | Cause | Fix |
|---|---|---|
| `PXE-T01: File not found`, `PXE-E3B` | TFTP server could not supply the boot file | Check `TFTP_DIRECTORY` and the files in it, then restart `tftpd-hpa` |
| Menu countdown does not start Ubuntu | `DEFAULT vesamenu.c32` reloads the menu | Use `UI vesamenu.c32` and `DEFAULT ubuntu-server` |
| Boot line ends with `\` | `APPEND` split over several lines | Put it on one line |
| `HTTP/1.1 404 Not Found` | ISO name in menu differs from the file (`26.04` and `26.04.1`) | Use the exact filename |
| `wget: short write: No space left on device` | Client RAM too small for the ISO | Give 8 GB, or use NFS |
| `Unable to find a live file system on the network` | The ISO or NFS share could not be loaded | Read the lines above it for the actual cause |
| `mount: ... is already mounted` | The ISO is already mounted there | No action needed if the files are visible |

### Other common errors

| Error | Fix |
|---|---|
| `PXE-E53: No boot filename` | Check `filename` in `dhcpd.conf` and restart DHCP |
| `PXE-E32: TFTP open timeout` | Check that `tftpd-hpa` is running and UDP port 69 is not blocked |
| Client gets an unexpected IP | Disable VMware's DHCP on the VMnet |
| NFS mount fails | Check `sudo exportfs -v` and the `nfsroot` path |

### Useful log commands

```bash
sudo journalctl -u isc-dhcp-server -n 20 --no-pager
sudo journalctl -u tftpd-hpa -n 20 --no-pager
sudo tail -n 20 /var/log/apache2/access.log
```

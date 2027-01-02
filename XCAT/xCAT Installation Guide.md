# xCAT Installation and Configuration Guide (AlmaLinux 8.10)

## 1. Purpose and Scope
This document describes how to install an xCAT management node on AlmaLinux 8.10 and provision two compute nodes by PXE with a stateful (diskful) OS install.

## 2. Lab Topology

| Node | Role | Network adapters | IP address |
|---|---|---|---|
| `xcatmn.cluster.com` | Management node | NAT (internet) + Host-only (cluster) | 192.168.44.10 |
| `cn01` | Compute node | Host-only | 192.168.44.101 |
| `cn02` | Compute node | Host-only | 192.168.44.102 |

Dynamic DHCP range: `192.168.44.150` to `192.168.44.200` (kept clear of the static node IPs).

### Prerequisites
- AlmaLinux **8.10 DVD ISO** (`AlmaLinux-8.10-x86_64-dvd.iso`). The boot ISO has no package repositories.
- Internet access on the management node through the NAT adapter.
- **VMware's DHCP service disabled** on the host-only network (Virtual Network Editor).
- Compute node VMs set to boot from network first, and their MAC addresses noted.

All commands are run as `root` on the management node.

## 3. Set Variables
Find the interface names, then set these values. Run this block again if you open a new shell.

```bash
nmcli device status

export NIC=ens192                                        # host-only interface
export MN_IP=192.168.44.10
export ISO=/root/AlmaLinux-8.10-x86_64-dvd.iso
```

## 4. Prepare the Management Node

### 4.1 Hostname
```bash
hostnamectl set-hostname xcatmn.cluster.com
```

### 4.2 Static IP on the host-only interface
No gateway is set here, so the default route stays on the NAT adapter.

```bash
nmcli con add type ethernet ifname $NIC con-name cluster \
  ipv4.method manual ipv4.addresses $MN_IP/24 \
  ipv6.method ignore connection.autoconnect yes \
  connection.autoconnect-priority 10
nmcli con up cluster
ip -4 addr show $NIC
ping -c 3 8.8.8.8
```

### 4.3 Hosts file
Append the entry; do not overwrite the `localhost` lines.

```bash
echo "$MN_IP xcatmn.cluster.com xcatmn" >> /etc/hosts
hostname -f
```
Expected output: `xcatmn.cluster.com`

### 4.4 SELinux and firewall
```bash
sed -i 's/^SELINUX=.*/SELINUX=disabled/' /etc/selinux/config
systemctl disable --now firewalld
reboot
```
After the reboot, set the variables from section 3 again. `getenforce` should print `Disabled`.

> This is a lab setting. In production, configure firewall rules instead.

## 5. Configure the Local Repository
Mount the DVD ISO and make the mount persistent.

```bash
mkdir -p /mnt/iso/alma8.10
echo "$ISO /mnt/iso/alma8.10 iso9660 loop,ro 0 0" >> /etc/fstab
mount /mnt/iso/alma8.10
ls /mnt/iso/alma8.10
```
Expected output includes `AppStream` and `BaseOS`.

```bash
cat > /etc/yum.repos.d/alma8.10-dvd.repo << 'EOF'
[dvd-baseos]
name=AlmaLinux 8.10 DVD BaseOS
baseurl=file:///mnt/iso/alma8.10/BaseOS
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-AlmaLinux

[dvd-appstream]
name=AlmaLinux 8.10 DVD AppStream
baseurl=file:///mnt/iso/alma8.10/AppStream
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-AlmaLinux
EOF

dnf clean all && dnf makecache
dnf repolist
```

| Directive | Meaning |
|---|---|
| `baseurl` | Location of the packages (the mounted ISO) |
| `enabled=1` | Repository is active |
| `gpgcheck=1` | Package signatures are verified |
| `gpgkey` | Public key used for verification |

The local repository supplies OS packages only. xCAT and EPEL are still downloaded from the internet.

## 6. Install xCAT

### 6.1 Enable PowerTools and EPEL
Both are required on EL8. Without them, xCAT packages can be skipped without a clear error.

```bash
dnf install -y dnf-plugins-core wget
dnf config-manager --set-enabled powertools
dnf install -y epel-release
dnf makecache
```

### 6.2 Run go-xcat
```bash
wget https://raw.githubusercontent.com/xcat2/xcat-core/master/xCAT-server/share/xcat/tools/go-xcat -O /tmp/go-xcat
chmod +x /tmp/go-xcat
/tmp/go-xcat install
source /etc/profile.d/xcat.sh
```

### 6.3 Verify
```bash
systemctl enable --now xcatd
systemctl is-active xcatd
lsxcatd -a
```
Expected: `active`, followed by the xCAT version.

## 7. Configure xCAT

### 7.1 Site table
```bash
chdef -t site domain=cluster.com master=$MN_IP nameservers=$MN_IP \
  forwarders=8.8.8.8 dhcpinterfaces=$NIC
lsdef -t site -i domain,master,nameservers,forwarders,dhcpinterfaces
```

### 7.2 Root password for compute nodes
Replace `ChangeMe123` with your own password.

```bash
chtab key=system passwd.username=root passwd.password='ChangeMe123'
```

### 7.3 Cluster network
```bash
makenetworks
chdef -t network 192_168_44_0-255_255_255_0 \
  net=192.168.44.0 mask=255.255.255.0 mgtifname=$NIC \
  gateway=$MN_IP tftpserver=$MN_IP nameservers=$MN_IP \
  dynamicrange=192.168.44.150-192.168.44.200
lsdef -t network
```
If `lsdef` shows another network object for 192.168.44.0, edit that object name instead.

## 8. Define Compute Nodes
Replace the MAC addresses with those of your VMs.

```bash
mkdef -t node cn01 groups=compute,all ip=192.168.44.101 mac=00:50:56:37:C2:9C arch=x86_64 netboot=xnba
mkdef -t node cn02 groups=compute,all ip=192.168.44.102 mac=00:50:56:20:16:50 arch=x86_64 netboot=xnba
lsdef cn01
```

## 9. Configure Name Resolution and DHCP
```bash
makehosts compute
makedns -n
makedhcp -n
makedhcp -a
```
Point the management node at its own DNS server:

```bash
nmcli con mod cluster ipv4.dns $MN_IP ipv4.dns-search cluster.com ipv4.dns-priority -1
nmcli con up cluster
nslookup cn01
```
Expected address: `192.168.44.101`

## 10. Create the OS Image
```bash
copycds -n alma8.10 $ISO
lsdef -t osimage
```
Expected: a list that includes `alma8.10-x86_64-install-compute`.

## 11. Provision the Nodes
```bash
nodeset compute osimage=alma8.10-x86_64-install-compute
```
Power on `cn01` and `cn02` from VMware. VMs have no BMC, so `rpower` is not used.

Monitor progress:

```bash
tail -f /var/log/messages
nodestat compute
lsdef compute -i status
```
The installation is complete when the status is `booted`.

## 12. Verification

| Check | Command | Expected result |
|---|---|---|
| xCAT daemon | `systemctl is-active xcatd` | `active` |
| DNS, web and TFTP | `systemctl is-active named httpd tftp.socket` | `active` on each line |
| DHCP server | `systemctl list-units 'dhcpd*' 'kea*'` | DHCP service running |
| Node DHCP entry | `makedhcp -q cn01` | IP and MAC of cn01 |
| Name resolution | `nslookup cn02` | 192.168.44.102 |
| Remote command | `xdsh compute "hostname; uptime"` | Output from both nodes |

## 13. Routine Management

| Task | Command |
|---|---|
| List nodes | `nodels` |
| Run a command on all nodes | `xdsh compute "df -h"` |
| Copy a file to all nodes | `xdcp compute /etc/hosts /etc/hosts` |
| Repair SSH keys | `updatenode cn01 -k` |
| Reinstall a node | `nodeset cn01 osimage=alma8.10-x86_64-install-compute`, then reboot it |
| Remove a node | `makedhcp -d cn01; makedns -d cn01; makehosts -d cn01; rmdef cn01` |
| Back up the xCAT database | `dumpxCATdb -p /root/xcatdb-$(date +%F)` |
| Restore the database | `restorexCATdb -p /root/xcatdb-YYYY-MM-DD` |

## 14. Troubleshooting

| Symptom | Likely cause | Action |
|---|---|---|
| `lsdef: command not found` | xCAT profile not loaded, or packages skipped | `source /etc/profile.d/xcat.sh`; check `rpm -q xCAT` and section 6.1 |
| PXE timeout | DHCP not listening, or wrong MAC | Check `dhcpinterfaces`, then run `makedhcp -n && makedhcp -a` |
| Node gets an unexpected IP | VMware DHCP still enabled | Disable it in Virtual Network Editor |
| Name does not resolve | DNS not regenerated | `makehosts compute && makedns -n` |
| Installer cannot fetch packages | `httpd` down or image not copied | `systemctl restart httpd`; rerun `copycds` |
| Repository errors after reboot | ISO not mounted | `mount /mnt/iso/alma8.10` |

## 15. References
- xCAT downloads: https://xcat.org/download.html
- xCAT documentation: https://xcat-docs.readthedocs.io
- xCAT source: https://github.com/xcat2/xcat-core

# Ganglia Installation on Ubuntu 26.04 LTS

## 1. Overview

This document describes the installation of the Ganglia monitoring system with its web front-end on a single node.

| Item | Value |
|---|---|
| Hostname | `hpcsa` |
| IP address | `192.168.76.108` |
| Operating system | Ubuntu 26.04 LTS (resolute) |
| Ganglia packages | 3.7.2-7 (`.deb` files from the Ubuntu archive) |
| PHP version | 8.4 (PHP-FPM, from packages.sury.org) |
| Web URL | `http://192.168.76.108/ganglia` |

| Component | Role |
|---|---|
| `gmond` (`ganglia-monitor`) | Collects metrics on the node |
| `gmetad` | Polls `gmond` and stores data in RRD files |
| `ganglia-webfrontend` | PHP web interface that draws the graphs |

## 2. Prerequisites

- A user with `sudo` privileges
- Internet access

## 3. Install Ganglia Daemons

### 3.1 Download the packages

```bash
cd /tmp
wget http://archive.ubuntu.com/ubuntu/pool/universe/g/ganglia/libganglia1t64_3.7.2-7_amd64.deb
wget http://archive.ubuntu.com/ubuntu/pool/universe/g/ganglia/ganglia-monitor_3.7.2-7_amd64.deb
wget http://archive.ubuntu.com/ubuntu/pool/universe/g/ganglia/gmetad_3.7.2-7_amd64.deb
```

### 3.2 Install the packages

`apt` installs the three files together and resolves their dependencies. `libganglia1t64` is required by both daemons.

```bash
sudo apt update
sudo apt install -y ./libganglia1t64_3.7.2-7_amd64.deb \
                    ./ganglia-monitor_3.7.2-7_amd64.deb \
                    ./gmetad_3.7.2-7_amd64.deb
```

## 4. Install the Web Server and Front-end

```bash
sudo apt install -y rrdtool apache2 ganglia-webfrontend libconfuse2
```

## 5. Install PHP 8.4

### 5.1 Add the Sury PHP repository

```bash
sudo apt install -y ca-certificates curl lsb-release
sudo curl -fsSLo /tmp/debsuryorg-archive-keyring.deb https://packages.sury.org/debsuryorg-archive-keyring.deb
sudo dpkg -i /tmp/debsuryorg-archive-keyring.deb
echo "deb [signed-by=/usr/share/keyrings/debsuryorg-archive-keyring.gpg] https://packages.sury.org/php/ $(lsb_release -sc) main" | sudo tee /etc/apt/sources.list.d/php.list
sudo apt update
```

### 5.2 Install PHP and its extensions

```bash
sudo apt install -y php8.4-cli php8.4-fpm php8.4-common php8.4-mysql php8.4-xml \
                    php8.4-curl php8.4-zip php8.4-mbstring php8.4-gd php8.4-intl php8.4-bcmath
```

### 5.3 Set PHP 8.4 as the command-line default

```bash
sudo update-alternatives --config php
```

Select the number for `/usr/bin/php8.4`.

### 5.4 Configure Apache to use PHP 8.4 FPM

```bash
sudo a2disconf php8.5-fpm 2>/dev/null
sudo a2dismod php8.5 2>/dev/null
sudo a2enmod proxy_fcgi setenvif
sudo a2enconf php8.4-fpm
```

> **Note:** `a2enmod php8.4` is not used. It enables `mod_php`, which needs the `libapache2-mod-php8.4` package. This setup uses PHP-FPM instead.

## 6. Configure the Front-end

### 6.1 Create the Dwoo template directories

```bash
sudo mkdir -p /var/lib/ganglia-web/dwoo/compiled /var/lib/ganglia-web/dwoo/cache
sudo chown -R www-data:www-data /var/lib/ganglia-web/dwoo
sudo chmod -R 755 /var/lib/ganglia-web/dwoo
```

### 6.2 Enable the Apache site

```bash
sudo ln -s /etc/ganglia-webfrontend/apache.conf /etc/apache2/sites-available/ganglia.conf
sudo a2ensite ganglia.conf
sudo apache2ctl configtest
```

Expected output:

```text
Syntax OK
```

## 7. Start the Services

```bash
sudo systemctl enable ganglia-monitor gmetad apache2 php8.4-fpm
sudo systemctl restart ganglia-monitor gmetad php8.4-fpm apache2
```

## 8. Verification

### 8.1 Service status

```bash
systemctl is-active ganglia-monitor gmetad apache2 php8.4-fpm
```

Expected output:

```text
active
active
active
active
```

### 8.2 Listening ports

```bash
sudo ss -tulpn | grep -E '8649|8651|8652'
```

`gmond` should listen on port 8649, and `gmetad` on ports 8651 and 8652.

### 8.3 Web interface

```bash
curl -I http://localhost/ganglia/
```

The first line should be `HTTP/1.1 200 OK`. Then open `http://192.168.76.108/ganglia` in a browser. Graphs may take a few minutes to show data.

## 9. Troubleshooting

| Symptom | Check |
|---|---|
| Browser shows PHP source code | `sudo a2enconf php8.4-fpm && sudo systemctl restart apache2` |
| Blank page or HTTP 500 | `sudo tail -n 30 /var/log/apache2/error.log` |
| Dwoo "not writable" error | Repeat step 6.1 |
| No hosts or graphs | `sudo journalctl -u gmetad -u ganglia-monitor -n 50` |
| Firewall blocks the page | `sudo ufw allow 80/tcp` |

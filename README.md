# RouterOS Secure Image Builder

Automated builder for security-hardened RouterOS CHR images with SSH key authentication.

## Quick Start

### Prerequisites

- QEMU (`qemu-system-x86_64`)
- Expect (`expect`)
- RouterOS CHR image in `src-images/`
- SSH public keys in `ssh-public-keys/*.pub`

### Local Build

```bash
./build-and-configure.sh \
  src-images/chr-7.20.2.img \
  output-image/chr-secured.img \
  ssh-public-keys \
  YourAdminPassword123
```

### GitHub Actions

1. **Set the admin password secret:**
   - Go to: https://github.com/c-wire/RouterOS-image/settings/secrets/actions
   - Click "New repository secret"
   - Name: `ROUTEROS_ADMIN_PASSWORD`
   - Value: Your secure password
   - Click "Add secret"

2. **Trigger build:**
   - Push to `main` branch, or
   - Run workflow manually from Actions tab

3. **Download artifact:**
   - Go to Actions tab
   - Download the secured image artifact (valid for 7 days)

## What It Does

- ✅ Imports **all** SSH public keys from `ssh-public-keys/` directory for admin user
- ✅ Sets your chosen admin password
- ✅ Enables SSH service with firewall rule allowing port 22
- ✅ Disables insecure services (telnet, ftp, www, api, api-ssl)
- ✅ Configures NTP client
- ✅ Sets system identity to `routeros-secured`
- ✅ **Resets network configuration** (DHCP auto-configures on first boot)

## Deploy

1. Download secured image from GitHub Actions artifacts
2. Extract the `.img` file from zip
3. Upload to your cloud provider (OVH, AWS, etc.)
4. Boot instance
5. RouterOS will auto-configure networking via DHCP
6. Access via SSH: `ssh admin@<ip>` (use password or SSH key)

## Security Features

- **No default password vulnerability** - Password set before exposure to network
- **SSH-only access** - Password login available but SSH keys supported
- **Firewall configured** - Only SSH (port 22) allowed by default
- **Services hardened** - Telnet, FTP, web interface, and API disabled
- **Auto-network configuration** - DHCP works on any interface (ether1, ether2, etc.)

# RouterOS Secure Image Builder

Automated builder for security-hardened RouterOS CHR images with SSH key authentication.

## Quick Start

### Local Build

```bash
./build-secure-image.sh \
  src-images/chr-7.20.2.img \
  output-image/chr-secured.img \
  ssh-public-keys
```

### Test the Image

```bash
./test-secure-image.sh output-image/chr-secured.img
```

### GitHub Actions

Push to `main` or run workflow manually from Actions tab.

## What It Does

- ✅ Injects **all** SSH public keys from `ssh-public-keys/` directory
- ✅ Sets strong random password
- ✅ Disables insecure services (telnet, ftp, www, api)
- ✅ Auto-configures on first boot
- ✅ **Tested automatically** before upload

## Deploy

1. Upload secured image to cloud provider
2. Boot instance
3. On first boot: press `n` for license, set any password
4. Wait 30 seconds for auto-config
5. SSH: `ssh admin@<ip> -i ~/.ssh/id_rsa`

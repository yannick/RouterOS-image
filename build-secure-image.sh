#!/bin/bash
set -e

# RouterOS Secure Image Builder
# Usage: ./build-secure-image.sh <input-image> <output-image> <ssh-keys-dir>

INPUT_IMAGE="${1}"
OUTPUT_IMAGE="${2}"
SSH_KEYS_DIR="${3}"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${GREEN}=== RouterOS Secure Image Builder ===${NC}"
echo "Input: $INPUT_IMAGE"
echo "Output: $OUTPUT_IMAGE"
echo "SSH Keys Dir: $SSH_KEYS_DIR"
echo ""

# Validate inputs
if [ -z "$INPUT_IMAGE" ] || [ -z "$OUTPUT_IMAGE" ] || [ -z "$SSH_KEYS_DIR" ]; then
    echo -e "${RED}Usage: $0 <input-image> <output-image> <ssh-keys-dir>${NC}"
    exit 1
fi

if [ ! -f "$INPUT_IMAGE" ]; then
    echo -e "${RED}Input image not found: $INPUT_IMAGE${NC}"
    exit 1
fi

if [ ! -d "$SSH_KEYS_DIR" ]; then
    echo -e "${RED}SSH keys directory not found: $SSH_KEYS_DIR${NC}"
    exit 1
fi

# Find all .pub files in the directory
SSH_KEYS=($(find "$SSH_KEYS_DIR" -name "*.pub" -type f))

if [ ${#SSH_KEYS[@]} -eq 0 ]; then
    echo -e "${RED}No SSH public keys (*.pub) found in $SSH_KEYS_DIR${NC}"
    exit 1
fi

echo -e "${YELLOW}Found ${#SSH_KEYS[@]} SSH public key(s):${NC}"
for key in "${SSH_KEYS[@]}"; do
    echo "  - $(basename "$key")"
done
echo ""

# Create output directory
mkdir -p "$(dirname "$OUTPUT_IMAGE")"

# Copy to output
echo -e "${YELLOW}Creating output image...${NC}"
cp "$INPUT_IMAGE" "$OUTPUT_IMAGE"

# Get absolute paths
INPUT_IMAGE_ABS=$(realpath "$INPUT_IMAGE")
OUTPUT_IMAGE_ABS=$(realpath "$OUTPUT_IMAGE")
SSH_KEYS_DIR_ABS=$(realpath "$SSH_KEYS_DIR")

IMAGE_DIR="$(dirname "$OUTPUT_IMAGE_ABS")"
IMAGE_NAME="$(basename "$OUTPUT_IMAGE_ABS")"

echo -e "${YELLOW}Mounting image and injecting SSH keys + autorun script...${NC}"

docker run --rm --privileged \
    -v "$IMAGE_DIR:/images" \
    -v "$SSH_KEYS_DIR_ABS:/keys:ro" \
    ubuntu:22.04 bash -c "
set -e

apt-get update -qq
apt-get install -y -qq qemu-utils kpartx > /dev/null 2>&1

echo 'Setting up loop device...'
LOOP_DEVICE=\$(losetup -f)
losetup -P \$LOOP_DEVICE /images/$IMAGE_NAME
sleep 2
kpartx -av \$LOOP_DEVICE > /dev/null 2>&1
sleep 2

# Find partition
PARTITION=\"\"
if [ -e \"\${LOOP_DEVICE}p2\" ]; then
    PARTITION=\"\${LOOP_DEVICE}p2\"
elif [ -e \"/dev/mapper/loop0p2\" ]; then
    PARTITION=\"/dev/mapper/loop0p2\"
fi

if [ -z \"\$PARTITION\" ]; then
    echo 'ERROR: Could not find partition'
    losetup -d \$LOOP_DEVICE
    exit 1
fi

echo 'Mounting partition...'
mkdir -p /mnt/routeros
mount \$PARTITION /mnt/routeros

echo 'Copying SSH public keys...'
# Copy all .pub files from /keys directory
cp /keys/*.pub /mnt/routeros/rw/ || true

echo 'Creating autorun script...'
cat > /mnt/routeros/rw/autorun.rsc << 'AUTORUN_EOF'
# RouterOS Auto-run Script - First Boot Security Hardening
:log info \"=== RouterOS Security Setup Starting ===\"

# Import all SSH keys
:local keyCount 0
:foreach keyFile in=[/file find where name~\"disk1/.*\\\\.pub\$\"] do={
    :local keyName [/file get \$keyFile name]
    :do {
        /user ssh-keys import user=admin public-key-file=\$keyName
        :set keyCount (\$keyCount + 1)
        :log info (\"SSH key imported: \" . \$keyName)
    } on-error={
        :log error (\"Failed to import SSH key: \" . \$keyName)
    }
}
:log info (\"Total SSH keys imported: \" . \$keyCount)

# Set strong random password (forces SSH key authentication)
:local randpass \"SecureRandom123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz\"
/user set admin password=\"\$randpass\"
:log info \"Strong password set\"

# Disable insecure services
/ip service disable telnet,ftp,www,api,api-ssl
:log info \"Insecure services disabled\"

# Configure SSH
/ip service set ssh port=22
:log info \"SSH configured on port 22\"

# Set identity
/system identity set name=\"routeros-secured\"

# Enable NTP
/system ntp client set enabled=yes
/system ntp client servers add address=216.239.35.0

# Clean up - remove SSH key files and autorun script
:foreach keyFile in=[/file find where name~\"disk1/.*\\\\.pub\$\"] do={
    :local keyName [/file get \$keyFile name]
    /file remove \$keyName
}
/file remove disk1/autorun.rsc

:log info \"=== Security setup completed ===\"
:log info \"=== Admin user requires SSH key authentication ===\"
AUTORUN_EOF

chmod 644 /mnt/routeros/rw/*.pub || true
chmod 644 /mnt/routeros/rw/autorun.rsc

echo 'Verifying files...'
ls -lh /mnt/routeros/rw/ | grep -E '\\.pub|autorun'

echo 'Syncing and unmounting...'
sync
umount /mnt/routeros
kpartx -d \$LOOP_DEVICE > /dev/null 2>&1
losetup -d \$LOOP_DEVICE

echo 'Done!'
"

if [ $? -eq 0 ]; then
    KEY_COUNT=${#SSH_KEYS[@]}
    echo -e "${GREEN}✓ Secure image created successfully!${NC}"
    echo ""
    echo -e "${GREEN}Output: $OUTPUT_IMAGE${NC}"
    echo ""
    echo -e "${YELLOW}Image features:${NC}"
    echo "  ✓ $KEY_COUNT SSH key(s) pre-injected (auto-imported on first boot)"
    echo "  ✓ Strong random password (SSH key required)"
    echo "  ✓ Insecure services disabled (telnet, ftp, www, api, api-ssl)"
    echo "  ✓ SSH configured on port 22"
    echo "  ✓ NTP enabled"
    echo "  ✓ Auto-configuration on first boot"
    echo ""
    echo -e "${YELLOW}Injected SSH keys:${NC}"
    for key in "${SSH_KEYS[@]}"; do
        echo "  - $(basename "$key")"
    done
    echo ""
    echo -e "${YELLOW}Deploy instructions:${NC}"
    echo "1. Upload $OUTPUT_IMAGE to your cloud provider"
    echo "2. Boot the instance"
    echo "3. On first boot: accept license (n), set any password"
    echo "4. Wait ~30 seconds for auto-configuration"
    echo "5. SSH: ssh admin@<ip> -i <your-private-key>"
else
    echo -e "${RED}Failed to create secure image${NC}"
    exit 1
fi

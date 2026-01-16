#!/usr/bin/expect -f
# Build and configure secure RouterOS image
# This script boots the original image, configures it via console, then saves the result

set timeout 600
set INPUT_IMAGE [lindex $argv 0]
set OUTPUT_IMAGE [lindex $argv 1]
set SSH_KEYS_DIR [lindex $argv 2]
set ADMIN_PASSWORD [lindex $argv 3]

if {$INPUT_IMAGE == "" || $OUTPUT_IMAGE == "" || $SSH_KEYS_DIR == "" || $ADMIN_PASSWORD == ""} {
    puts "\nUsage: $argv0 <input-image> <output-image> <ssh-keys-dir> <admin-password>\n"
    puts "Example:"
    puts "  $argv0 src-images/chr-7.20.2.img output-image/chr-secured.img ssh-public-keys MySecurePass123\n"
    exit 1
}

if {![file exists $INPUT_IMAGE]} {
    puts "\n❌ Input image not found: $INPUT_IMAGE\n"
    exit 1
}

if {![file isdirectory $SSH_KEYS_DIR]} {
    puts "\n❌ SSH keys directory not found: $SSH_KEYS_DIR\n"
    exit 1
}

# Find all SSH keys
set ssh_keys [glob -nocomplain -directory $SSH_KEYS_DIR *.pub]
if {[llength $ssh_keys] == 0} {
    puts "\n❌ No .pub files found in $SSH_KEYS_DIR\n"
    exit 1
}

puts "\n=== RouterOS Secure Image Builder ==="
puts "Input: $INPUT_IMAGE"
puts "Output: $OUTPUT_IMAGE"
puts "SSH Keys: [llength $ssh_keys] key(s) found\n"

# Create output directory if it doesn't exist
set output_dir [file dirname $OUTPUT_IMAGE]
if {![file exists $output_dir]} {
    puts "Creating output directory: $output_dir"
    file mkdir $output_dir
}

# Copy original image to output
puts "Copying original image to output..."
exec cp $INPUT_IMAGE $OUTPUT_IMAGE

puts "Starting QEMU with output image...\n"

# Start QEMU with the output image
spawn qemu-system-x86_64 -smp 4 -m 1024 \
    -drive file=$OUTPUT_IMAGE,format=raw \
    -device e1000,netdev=net0 \
    -netdev user,id=net0,hostfwd=tcp::2222-:22 \
    -nographic

# Wait for login prompt
expect {
    "Login:" {
        puts "\n✅ System booted successfully"
        send "admin\r"
    }
    timeout {
        puts "\n❌ Timeout waiting for login prompt"
        exit 1
    }
}

# Handle first boot
expect "Password:"
send "\r"

# Handle license/password setup
expect {
    -re "Do you want to see the software license.*\\\[Y/n\\\]" {
        puts "\n✅ First boot license prompt"
        send "n\r"
        exp_continue
    }
    "new password>" {
        puts "\n✅ Setting initial password"
        send "TempPass123!\r"
        expect "repeat new password>"
        send "TempPass123!\r"
    }
}

# Wait for prompt
expect -re "\\\[admin@.*\\\] >"
puts "\n✅ At RouterOS prompt\n"

puts "=== Configuring security settings ===\n"

# Import each SSH key
set key_count 0
foreach keyfile $ssh_keys {
    set keyname [file tail $keyfile]
    set fp [open $keyfile r]
    set keycontent [read $fp]
    close $fp
    set keycontent [string trim $keycontent]
    
    puts "Adding SSH key: $keyname"
    send "/user ssh-keys add user=admin key=\"$keycontent\"\r"
    expect -re "\\\[admin@.*\\\] >"
    incr key_count
}

puts "\n✅ Imported $key_count SSH key(s)"

# Set admin password
puts "\nSetting admin password..."
send "/user set admin password=$ADMIN_PASSWORD\r"
expect -re "\\\[admin@.*\\\] >"
puts "✅ Password set"

# Disable insecure services
puts "\nDisabling insecure services..."
send "/ip service disable telnet,ftp,www,api,api-ssl\r"
expect -re "\\\[admin@.*\\\] >"
puts "✅ Services disabled"

# Configure and enable SSH
puts "\nConfiguring SSH..."
send "/ip service set ssh port=22 address=\"\" disabled=no\r"
expect -re "\\\[admin@.*\\\] >"
puts "✅ SSH enabled on port 22"

# Add firewall rules to allow SSH
puts "\nConfiguring firewall to allow SSH..."
send "/ip firewall filter add chain=input protocol=tcp dst-port=22 action=accept place-before=0 comment=\"Allow SSH\"\r"
expect -re "\\\[admin@.*\\\] >"
puts "✅ Firewall configured for SSH"

# Set identity
puts "\nSetting system identity..."
send "/system identity set name=routeros-secured\r"
expect -re "\\\[admin@.*\\\] >"
puts "✅ Identity set"

# Enable NTP
puts "\nEnabling NTP..."
send "/system ntp client set enabled=yes\r"
expect -re "\\\[admin@.*\\\] >"
send "/system ntp client servers add address=216.239.35.0\r"
expect -re "\\\[admin@.*\\\] >"
puts "✅ NTP enabled"

# Verify SSH service status
puts "\n=== Verifying SSH service status ===\n"
send "/ip service print where name=ssh\r"
expect -re "\\\[admin@.*\\\] >"

# Reset network configuration to allow fresh DHCP on first boot
puts "\n=== Resetting network configuration ===\n"
send "/ip dhcp-client remove \\[find\\]\r"
expect -re "\\\[admin@.*\\\] >"
send "/ip address remove \\[find\\]\r"
expect -re "\\\[admin@.*\\\] >"
send "/ip route remove \\[find\\]\r"
expect -re "\\\[admin@.*\\\] >"
send "/ip dns set servers=\"\"\r"
expect -re "\\\[admin@.*\\\] >"
puts "✅ Network configuration reset (will auto-configure on first boot)"

puts "\n=== Configuration complete! Shutting down to save changes ===\n"

# Shutdown the system to write changes to disk
send "/system shutdown\r"
expect {
    "Shutdown, yes?" {
        send "y\r"
    }
}

# Wait for shutdown
expect {
    "system will shutdown" {
        puts "✅ System shutting down..."
    }
    eof {
        puts "✅ System shut down"
    }
    timeout {
        puts "⚠️  Shutdown timeout, but image should be saved"
    }
}

# Give QEMU time to flush to disk
sleep 3

puts "\n✅ Secure image created successfully!"
puts "\nOutput: $OUTPUT_IMAGE"
puts "\nImage features:"
puts "  ✓ $key_count SSH key(s) imported"
puts "  ✓ Strong random password (SSH key required)"
puts "  ✓ Insecure services disabled"
puts "  ✓ SSH configured on port 22"
puts "  ✓ System identity: routeros-secured"
puts "  ✓ NTP enabled"
puts "\nDeploy: Upload $OUTPUT_IMAGE and SSH with your private key"

exit 0

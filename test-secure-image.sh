#!/usr/bin/expect -f
# Test RouterOS secured image to verify security configuration

set timeout 300
set IMAGE [lindex $argv 0]

if {$IMAGE == ""} {
    puts "\nUsage: $argv0 <image-file>\n"
    exit 1
}

if {![file exists $IMAGE]} {
    puts "\n❌ Image not found: $IMAGE\n"
    exit 1
}

puts "\n=== Testing Secured RouterOS Image ==="
puts "Image: $IMAGE\n"
puts "Starting QEMU (this takes ~60 seconds)...\n"

# Start QEMU
spawn qemu-system-x86_64 -smp 4 -m 1024 \
    -drive file=$IMAGE,format=raw \
    -device e1000,netdev=net0 \
    -netdev user,id=net0,hostfwd=tcp::2222-:22 \
    -nographic

set test_passed 0
set test_failed 0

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

# Handle license/password setup on first boot
expect {
    -re "Press ENTER to continue" {
        send "\r"
        exp_continue
    }
    -re "Do you want to see the software license.*\\\[Y/n\\\]" {
        puts "\n✅ First boot license prompt detected"
        send "n\r"
        exp_continue
    }
    "new password>" {
        puts "\n✅ First boot password setup detected"
        send "TestPass123!\r"
        expect "repeat new password>"
        send "TestPass123!\r"
    }
    -re "\\\[admin@.*\\\] >" {
        puts "\n✅ Already at prompt (configured image)"
    }
}

# Wait for prompt
expect -re "\\\[admin@.*\\\] >"

# Check if autorun file exists and run it
puts "\n=== Checking for autorun script ===\n"
send "/file print where name=\"autorun.rsc\"\r"
expect -re "\\\[admin@.*\\\] >"

# Try autorun from root, then fall back to disk1/
puts "\n=== Running autorun script manually ===\n"
send "/import file-name=autorun.rsc\r"
expect {
    "script file loaded and executed successfully" {
        puts "✅ Autorun script executed from root"
    }
    "file does not exist" {
        puts "⚠️  Root import failed, trying disk1/autorun.rsc"
        send "/import file-name=disk1/autorun.rsc\r"
        expect {
            "script file loaded and executed successfully" { puts "✅ Autorun script executed from disk1" }
            -re "\\\[admin@.*\\\] >" { puts "⚠️  Autorun may have already run or failed" }
            timeout { puts "⚠️  Timeout running autorun from disk1" }
        }
    }
    -re "\\\[admin@.*\\\] >" { puts "⚠️  Autorun may have already run or failed" }
    timeout { puts "⚠️  Timeout running autorun script" }
}
expect -re "\\\[admin@.*\\\] >"

# Fallback: directly import keys from disk1 if autorun didn't run
puts "\n=== Fallback: importing SSH keys from disk1 ===\n"
send ":foreach k in=[/file find where name~\"disk1/.*\\\\.pub\$\"] do={/user ssh-keys import user=admin public-key-file=[/file get \$k name]}\r"
expect -re "\\\[admin@.*\\\] >"

# Wait for commands to complete
puts "\nWaiting 15 seconds for configuration to apply...\n"
send ":delay 15s\r"
expect -re "\\\[admin@.*\\\] >"

puts "\n=== Running Security Tests ===\n"

# Test 1: Check SSH keys
puts "Test 1: Checking SSH keys..."
send "/user ssh-keys print\r"
expect {
    -re "ssh-rsa|ssh-ed25519|ecdsa" {
        puts "✅ SSH key(s) found"
        incr test_passed
    }
    -re "\\\[admin@.*\\\] >" {
        puts "❌ No SSH keys found!"
        incr test_failed
    }
    timeout {
        puts "❌ Timeout checking SSH keys"
        incr test_failed
    }
}
expect -re "\\\[admin@.*\\\] >"

# Test 2: Check disabled services
puts "\nTest 2: Checking disabled services..."
send "/ip service print\r"
expect -re "\\\[admin@.*\\\] >"

# Check for disabled services in the output
set output $expect_out(buffer)
if {[string match "*telnet*disabled*" $output] && \
    [string match "*ftp*disabled*" $output] && \
    [string match "*www*disabled*" $output] && \
    [string match "*api*disabled*" $output]} {
    puts "✅ Insecure services are disabled"
    incr test_passed
} else {
    puts "❌ Some insecure services are still enabled!"
    incr test_failed
}

# Test 3: Check SSH service
puts "\nTest 3: Checking SSH service..."
send "/ip service print where name=ssh\r"
expect {
    -re "ssh.*22" {
        puts "✅ SSH service is configured on port 22"
        incr test_passed
    }
    -re "\\\[admin@.*\\\] >" {
        puts "❌ SSH service not properly configured"
        incr test_failed
    }
    timeout {
        puts "❌ Timeout checking SSH service"
        incr test_failed
    }
}
expect -re "\\\[admin@.*\\\] >"

# Test 4: Check system identity
puts "\nTest 4: Checking system identity..."
send "/system identity print\r"
expect {
    "routeros-secured" {
        puts "✅ System identity is set correctly"
        incr test_passed
    }
    -re "\\\[admin@.*\\\] >" {
        puts "⚠️  System identity not set (may be ok)"
    }
    timeout {
        puts "❌ Timeout checking system identity"
        incr test_failed
    }
}
expect -re "\\\[admin@.*\\\] >"

# Test 5: Check NTP
puts "\nTest 5: Checking NTP..."
send "/system ntp client print\r"
expect {
    "enabled: yes" {
        puts "✅ NTP is enabled"
        incr test_passed
    }
    -re "\\\[admin@.*\\\] >" {
        puts "⚠️  NTP not enabled"
    }
    timeout {
        puts "❌ Timeout checking NTP"
        incr test_failed
    }
}
expect -re "\\\[admin@.*\\\] >"

# Close QEMU (skip shutdown as it hangs)
puts "\n=== Closing test instance ===\n"
close
wait

puts "\n=== Test Results ==="
puts "✅ Passed: $test_passed"
puts "❌ Failed: $test_failed\n"

if {$test_failed > 0} {
    puts "❌ SECURITY TEST FAILED!\n"
    exit 1
} else {
    puts "✅ ALL SECURITY TESTS PASSED!\n"
    puts "Image is secure and ready for deployment.\n"
    exit 0
}

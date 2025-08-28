#!/bin/bash

# Exit on error
set -e

# Enable debug output
set -x

# Master script to build iOS and macOS targets and copy artifacts to demo game
# This script will:
# 1. Build iOS artifacts
# 2. Build macOS artifacts  
# 3. Copy iOS artifacts to demo game
# 4. Copy macOS artifacts to demo game

echo "=== Starting build and copy process ==="

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Function to check if a command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Check if required scripts exist
if [ ! -f "build_ios.sh" ]; then
    echo "Error: build_ios.sh not found in $SCRIPT_DIR"
    exit 1
fi

if [ ! -f "build_mac.sh" ]; then
    echo "Error: build_mac.sh not found in $SCRIPT_DIR"
    exit 1
fi

if [ ! -f "copy_ios.sh" ]; then
    echo "Error: copy_ios.sh not found in $SCRIPT_DIR"
    exit 1
fi

if [ ! -f "copy_mac.sh" ]; then
    echo "Error: copy_mac.sh not found in $SCRIPT_DIR"
    exit 1
fi

# Make scripts executable
chmod +x build_ios.sh build_mac.sh copy_ios.sh copy_mac.sh

echo "=== Step 1: Building iOS artifacts ==="
./build_ios.sh

echo "=== Step 2: Building macOS artifacts ==="
./build_mac.sh

echo "=== Step 3: Copying iOS artifacts to demo game ==="
./copy_ios.sh

echo "=== Step 4: Copying macOS artifacts to demo game ==="
./copy_mac.sh

echo "=== Build and copy process completed successfully! ==="
echo ""
echo "Your demo game now has the latest nobodywho addon for both iOS and macOS."
echo "You can now run the demo game with the updated addon."

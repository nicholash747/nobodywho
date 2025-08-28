#!/bin/bash

# Exit on error
set -e

# Enable debug output
set -x

# Script to copy iOS build artifacts from nobodywho/target to demo-game/addons/nobodywho/

# Source and destination paths
SOURCE_DIR="nobodywho/target/universal-macos"
DEST_DIR="demo-game/addons/nobodywho/universal-macos"

echo "Copying iOS build artifacts..."

# Check if source directory exists
if [ ! -d "$SOURCE_DIR" ]; then
    echo "Error: Source directory $SOURCE_DIR does not exist!"
    echo "Please run build_ios.sh first to build the iOS artifacts."
    exit 1
fi

# Clean destination directory if it exists
if [ -d "$DEST_DIR" ]; then
    echo "Cleaning old iOS artifacts from $DEST_DIR..."
    rm -rf "$DEST_DIR"/*
else
    # Create destination directory if it doesn't exist
    mkdir -p "$DEST_DIR"
fi

# Copy the entire universal-macos directory contents
echo "Copying from $SOURCE_DIR to $DEST_DIR..."
cp -R "$SOURCE_DIR"/* "$DEST_DIR/"

# Also copy the gdextension file
if [ -f "nobodywho/godot/nobodywho.gdextension" ]; then
    echo "Copying gdextension file..."
    cp "nobodywho/godot/nobodywho.gdextension" "demo-game/addons/nobodywho/"
else
    echo "Warning: nobodywho/godot/nobodywho.gdextension not found"
fi

echo "iOS artifacts copied successfully to $DEST_DIR"

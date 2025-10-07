#!/bin/bash

# Exit on error
set -e

# Enable debug output
# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$SCRIPT_DIR"
NOBODYWHO_DIR="$PROJECT_ROOT/nobodywho"

echo "Script directory: $SCRIPT_DIR"
echo "Project root: $PROJECT_ROOT"
echo "NobodyWho directory: $NOBODYWHO_DIR"

# Check if we are in the right directory or if nobodywho subdirectory exists
if [ ! -d "$NOBODYWHO_DIR" ]; then
    echo "Error: Could not find nobodywho directory at $NOBODYWHO_DIR"
    echo "Please run this script from the project root directory."
    exit 1
fi

# Change to the nobodywho directory for building
echo "Changing to nobodywho directory for building..."
cd "$NOBODYWHO_DIR"

# Set Cargo optimization environment variables
export CARGO_INCREMENTAL=1
export CARGO_TARGET_DIR="$PROJECT_ROOT/target"

# Determine optimal number of parallel jobs (use 75% of available cores)
CPU_CORES=$(sysctl -n hw.ncpu 2>/dev/null || echo 4)
PARALLEL_JOBS=$((CPU_CORES * 3 / 4))
if [ $PARALLEL_JOBS -lt 2 ]; then
    PARALLEL_JOBS=2
fi

echo "Using $PARALLEL_JOBS parallel build jobs (from $CPU_CORES CPU cores)"
echo "Cargo target directory: $CARGO_TARGET_DIR"

set -x

# Setup variables
FRAMEWORK_NAME="nobodywho"
MACOS_SDK_VERSION=$(xcrun --sdk macosx --show-sdk-version)
MACOS_SDK_PATH=$(xcrun --sdk macosx --show-sdk-path)
MIN_MACOS_VERSION="10.15"

SDKROOT=$MACOS_SDK_PATH 

# Clean previous builds (preserve incremental artifacts)
echo "Cleaning previous builds..."
rm -rf "$PROJECT_ROOT/target/universal-macos"
# Only clean final artifacts, preserve incremental build cache
rm -f "$PROJECT_ROOT/target/debug/libnobodywho_godot.dylib"
rm -f "$PROJECT_ROOT/target/debug/libnobodywho-debug.dylib"
rm -f "$PROJECT_ROOT/target/release/libnobodywho_godot.dylib"
rm -f "$PROJECT_ROOT/target/release/libnobodywho-release.dylib"

# Create directories
mkdir -p "$PROJECT_ROOT/target/universal-macos/frameworks"

# Create framework directory structure for debug and release
mkdir -p "$PROJECT_ROOT/target/universal-macos/frameworks/nobodywho-debug.framework/Headers"
mkdir -p "$PROJECT_ROOT/target/universal-macos/frameworks/nobodywho-release.framework/Headers"

# Create debug and release Info.plist files
cat > "$PROJECT_ROOT/target/universal-macos/frameworks/nobodywho-debug.framework/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>nobodywho-debug</string>
    <key>CFBundleIdentifier</key>
    <string>com.maxlaurence.nobodywho</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>nobodywho-debug</string>
    <key>CFBundlePackageType</key>
    <string>FMWK</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>MinimumOSVersion</key>
    <string>10.15</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>MacOSX</string>
    </array>
</dict>
</plist>
EOF

cat > "$PROJECT_ROOT/target/universal-macos/frameworks/nobodywho-release.framework/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>nobodywho-release</string>
    <key>CFBundleIdentifier</key>
    <string>com.maxlaurence.nobodywho</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>nobodywho-release</string>
    <key>CFBundlePackageType</key>
    <string>FMWK</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>MinimumOSVersion</key>
    <string>10.15</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>MacOSX</string>
    </array>
</dict>
</plist>
EOF

# Create exports file
echo "_gdext_rust_init" > "$PROJECT_ROOT/target/exports.txt"

# Build for macOS (debug)
echo "Building for macOS (debug)..."
cargo build -p nobodywho-godot -j $PARALLEL_JOBS

# Build for macOS (release)
echo "Building for macOS (release)..."
cargo build -p nobodywho-godot --release -j $PARALLEL_JOBS

# Function to process dynamic library and fix symbols
process_library() {
    local input="$1"
    local output="$2"
    local is_debug="$3"
    local sdk_path=$(xcrun -sdk macosx --show-sdk-path)
    
    echo "Processing library: $input -> $output"
    
    # Check if input exists
    if [ ! -f "$input" ]; then
        echo "Error: Input file $input does not exist!"
        exit 1
    fi
    
    # Determine install name based on debug/release
    local install_name
    if [ "$is_debug" = true ]; then
        install_name="@rpath/nobodywho-debug.framework/nobodywho-debug"
    else
        install_name="@rpath/nobodywho-release.framework/nobodywho-release"
    fi
    
    # Copy the input to output first
    cp "$input" "$output"
    
    # Update the install name of the dynamic library
    install_name_tool -id "$install_name" "$output"
    
    # Add rpath for framework loading
    install_name_tool -add_rpath "@executable_path/Frameworks" "$output"
    install_name_tool -add_rpath "@loader_path/Frameworks" "$output"

    # Check if output was created
    if [ ! -f "$output" ]; then
        echo "Error: Failed to create output file $output"
        exit 1
    fi

    # Strip debug symbols to separate file
    xcrun strip -S "$output" -o "${output}.stripped"
    mv "${output}.stripped" "$output"

    # Generate debug symbols with proper structure
    dsymutil -o "${output}.dSYM" "$output"
    
    # Verify dSYM was created
    if [ ! -d "${output}.dSYM" ]; then
        echo "Error: Failed to create dSYM bundle"
        exit 1
    fi
}

# Process libraries
echo "Processing libraries..."
process_library "$PROJECT_ROOT/target/debug/libnobodywho_godot.dylib" \
    "$PROJECT_ROOT/target/debug/libnobodywho-debug.dylib" \
    true

process_library "$PROJECT_ROOT/target/release/libnobodywho_godot.dylib" \
    "$PROJECT_ROOT/target/release/libnobodywho-release.dylib" \
    false

# Copy files to final location with proper names
echo "Copying files to final location..."
cp "$PROJECT_ROOT/target/debug/libnobodywho-debug.dylib" "$PROJECT_ROOT/target/universal-macos/frameworks/nobodywho-debug.framework/nobodywho-debug"
cp "$PROJECT_ROOT/target/release/libnobodywho-release.dylib" "$PROJECT_ROOT/target/universal-macos/frameworks/nobodywho-release.framework/nobodywho-release"

# Copy debug symbols
cp -R "$PROJECT_ROOT/target/debug/libnobodywho-debug.dylib.dSYM" "$PROJECT_ROOT/target/universal-macos/frameworks/nobodywho-debug.framework/nobodywho-debug.dSYM"
cp -R "$PROJECT_ROOT/target/release/libnobodywho-release.dylib.dSYM" "$PROJECT_ROOT/target/universal-macos/frameworks/nobodywho-release.framework/nobodywho-release.dSYM"

# Set permissions
chmod 755 "$PROJECT_ROOT/target/universal-macos/frameworks/nobodywho-debug.framework/nobodywho-debug"
chmod 755 "$PROJECT_ROOT/target/universal-macos/frameworks/nobodywho-release.framework/nobodywho-release"

# Copy the gdextension file to demo-game (it already has the correct paths)
echo "Copying gdextension file to demo-game..."
cp "godot/nobodywho.gdextension" "$PROJECT_ROOT/demo-game/addons/"

echo "macOS build completed successfully!"


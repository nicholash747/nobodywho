#!/bin/bash

# Exit on error
set -e

# Enable debug output
set -x

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$SCRIPT_DIR"
NOBODYWHO_DIR="$PROJECT_ROOT/nobodywho"

echo "Script directory: $SCRIPT_DIR"
echo "Project root: $PROJECT_ROOT"
echo "NobodyWho directory: $NOBODYWHO_DIR"

# Check if we're in the right directory or if nobodywho subdirectory exists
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

# Setup variables
FRAMEWORK_NAME="nobodywho"
IOS_SDK_VERSION=$(xcrun --sdk iphoneos --show-sdk-version)
IOS_SDK_PATH=$(xcrun --sdk iphoneos --show-sdk-path)
MIN_IOS_VERSION="14.0"

# llama.cpp configuration with iOS optimizations
# To update the commit hash:
# 1. Visit https://github.com/ggerganov/llama.cpp/commits/master
# 2. Choose a stable commit (preferably one that's been tested)
# 3. Use either:
#    - Full hash (e.g., 7a2c913e66353362d7f28d612fd3c9d51a831eda)
#    - Short hash (e.g., 7a2c913)
LLAMA_CPP_REPO="https://github.com/ggerganov/llama.cpp.git"
# Full hash for precise version control
LLAMA_CPP_REV="92bb84f775215cf36e3224708a9a93e2531a0a96"  # - latest Nov 5

# iOS-specific Metal optimizations
echo "Configuring iOS Metal optimizations..."
export GGML_METAL=1
export GGML_METAL_NDEBUG=1

# Default bundle identifier (can be overridden)
BUNDLE_ID="${BUNDLE_ID:-org.godot.nobodywho}"

# Function to check if a command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Function to setup llama.cpp
setup_llama_cpp() {
    # Check if git is available
    if ! command_exists git; then
        echo "Error: git is required to setup llama.cpp"
        exit 1
    fi

    if [ ! -d "llama.cpp" ]; then
        echo "Cloning llama.cpp..."
        git clone $LLAMA_CPP_REPO llama.cpp
        (cd llama.cpp && git checkout $LLAMA_CPP_REV)
    else
        echo "llama.cpp directory already exists, checking version..."
        (cd llama.cpp && \
         current_rev=$(git rev-parse --short HEAD) && \
         if [ "$current_rev" != "$LLAMA_CPP_REV" ]; then
             echo "Updating llama.cpp to required version..." && \
             git fetch && \
             git checkout $LLAMA_CPP_REV
         fi)
    fi
}

# Help message
show_help() {
    echo "Usage: $0 [options]"
    echo "Options:"
    echo "  --bundle-id <id>    Set the bundle identifier (default: $BUNDLE_ID)"
    echo "  --help             Show this help message"
    echo ""
    echo "You can also set the bundle identifier using the BUNDLE_ID environment variable."
}

# Parse command line arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --bundle-id)
            BUNDLE_ID="$2"
            shift 2
            ;;
        --help)
            show_help
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            show_help
            exit 1
            ;;
    esac
done

echo "Using bundle identifier: $BUNDLE_ID"

# Clean previous builds (preserve incremental artifacts)
echo "Cleaning previous builds..."
rm -rf "$PROJECT_ROOT/target/universal-ios"
# Only clean final artifacts, preserve incremental build cache
rm -f "$PROJECT_ROOT/target/aarch64-apple-ios/debug/libnobodywho_godot.dylib"
rm -f "$PROJECT_ROOT/target/aarch64-apple-ios/debug/libnobodywho-debug.dylib"
rm -f "$PROJECT_ROOT/target/aarch64-apple-ios/release/libnobodywho_godot.dylib" 
rm -f "$PROJECT_ROOT/target/aarch64-apple-ios/release/libnobodywho-release.dylib"

# Setup llama.cpp dependency
# echo "Setting up llama.cpp dependency..."
# setup_llama_cpp

# Create directories
mkdir -p "$PROJECT_ROOT/target/universal-ios/frameworks"

# Create framework directory structure for debug and release
mkdir -p "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-debug.framework/Headers"
mkdir -p "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-release.framework/Headers"

# Function to create Info.plist
create_info_plist() {
    local output_file="$1"
    local executable_name="$2"
    
    cat > "$output_file" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$executable_name</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$executable_name</string>
    <key>CFBundlePackageType</key>
    <string>FMWK</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>MinimumOSVersion</key>
    <string>$MIN_IOS_VERSION</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>iPhoneOS</string>
    </array>
    <key>UIDeviceFamily</key>
    <array>
        <integer>1</integer>
        <integer>2</integer>
    </array>
</dict>
</plist>
EOF
}

# Create Info.plist files
create_info_plist "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-debug.framework/Info.plist" "nobodywho-debug"
create_info_plist "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-release.framework/Info.plist" "nobodywho-release"

# Create exports file
echo "_gdext_rust_init" > "$PROJECT_ROOT/target/exports.txt"

# Determine Clang runtime directory (for compiler-rt libs) and set Rust link args
RESOURCE_DIR="$(xcrun --sdk iphoneos clang -print-resource-dir)"
RUNTIME_LIB_DIR="$RESOURCE_DIR/lib/darwin"
if [ -z "$RUNTIME_LIB_DIR" ] || [ ! -d "$RUNTIME_LIB_DIR" ]; then
    echo "Error: Could not locate Clang runtime directory under $RESOURCE_DIR/lib/darwin" >&2
    exit 1
fi

echo "Using Clang runtime dir: $RUNTIME_LIB_DIR"

# Ensure the linker knows our minimum and SDK versions and can find compiler-rt runtime
export RUSTFLAGS="-C link-arg=-Wl,-platform_version,ios,$MIN_IOS_VERSION,$IOS_SDK_VERSION -C link-arg=-L$RUNTIME_LIB_DIR -C link-arg=-lclang_rt.ios"

# Build for iOS arm64
echo "Building for iOS arm64..."
SDKROOT=$IOS_SDK_PATH \
IPHONEOS_DEPLOYMENT_TARGET=$MIN_IOS_VERSION \
CFLAGS="-isysroot $IOS_SDK_PATH -mios-version-min=$MIN_IOS_VERSION -target arm64-apple-ios -g" \
CXXFLAGS="-isysroot $IOS_SDK_PATH -mios-version-min=$MIN_IOS_VERSION -target arm64-apple-ios -g" \
cargo build -p nobodywho-godot --target aarch64-apple-ios -j $PARALLEL_JOBS

# Build for iOS arm64 (release)
echo "Building for iOS arm64 (release)..."
SDKROOT=$IOS_SDK_PATH \
IPHONEOS_DEPLOYMENT_TARGET=$MIN_IOS_VERSION \
CFLAGS="-isysroot $IOS_SDK_PATH -mios-version-min=$MIN_IOS_VERSION -target arm64-apple-ios -g" \
CXXFLAGS="-isysroot $IOS_SDK_PATH -mios-version-min=$MIN_IOS_VERSION -target arm64-apple-ios -g" \
cargo build -p nobodywho-godot --target aarch64-apple-ios --release -j $PARALLEL_JOBS

# Function to process dynamic library and fix symbols
process_library() {
    local input="$1"
    local output="$2"
    local is_debug="$3"
    local sdk_path=$(xcrun -sdk iphoneos --show-sdk-path)
    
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

    # Sign the library with ad-hoc signature
    codesign --force --sign - --timestamp=none "$output"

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
echo "Processing arm64 libraries..."
process_library "$PROJECT_ROOT/target/aarch64-apple-ios/debug/libnobodywho_godot.dylib" \
    "$PROJECT_ROOT/target/aarch64-apple-ios/debug/libnobodywho-debug.dylib" \
    true

process_library "$PROJECT_ROOT/target/aarch64-apple-ios/release/libnobodywho_godot.dylib" \
    "$PROJECT_ROOT/target/aarch64-apple-ios/release/libnobodywho-release.dylib" \
    false

# Copy files to final location with proper names
echo "Copying files to final location..."
cp "$PROJECT_ROOT/target/aarch64-apple-ios/debug/libnobodywho-debug.dylib" "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-debug.framework/nobodywho-debug"
cp "$PROJECT_ROOT/target/aarch64-apple-ios/release/libnobodywho-release.dylib" "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-release.framework/nobodywho-release"

# Copy debug symbols
cp -R "$PROJECT_ROOT/target/aarch64-apple-ios/debug/libnobodywho-debug.dylib.dSYM" "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-debug.framework.dSYM"
cp -R "$PROJECT_ROOT/target/aarch64-apple-ios/release/libnobodywho-release.dylib.dSYM" "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-release.framework.dSYM"

# Set permissions
chmod 755 "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-debug.framework/nobodywho-debug"
chmod 755 "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-release.framework/nobodywho-release"

# Sign the frameworks
codesign --force --sign - --timestamp=none "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-debug.framework"
codesign --force --sign - --timestamp=none "$PROJECT_ROOT/target/universal-ios/frameworks/nobodywho-release.framework"

# Copy the gdextension file to demo-game (it already has the correct paths)
echo "Copying gdextension file to demo-game..."
cp "godot/nobodywho.gdextension" "$PROJECT_ROOT/demo-game/addons/"

# Change back to the project root directory
echo "Changing back to project root directory..."
cd "$PROJECT_ROOT"

echo "iOS build completed successfully!"
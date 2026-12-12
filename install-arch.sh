#!/usr/bin/env bash

# install-arch.sh
# Install script for CannonBall-SE, a CannonBall fork by James Pearce
# Modifications for Cannonball-SE are Copyright (c) 2025, 2026 James Pearce
# Port of install.sh for Arch Linux based distributions (Arch, CachyOS, etc.)
# This file was created by Claude, an AI model made by Anthropic.
#
# Differences from install.sh:
#   - Uses pacman instead of apt
#   - Raspberry Pi OS features (appliance mode, overclock) are not included
#   - hidraw access is limited to the 'input' group rather than all users
#   - No watchdog udev rule

# Exit on unset vars and errors
set -euo pipefail

# Run from the directory holding this script (the CannonBall-SE checkout)
cd "$(dirname "${BASH_SOURCE[0]}")"

# Arrays to record steps and statuses
declare -A STATUS
declare -a STEP_ORDER=()

# Print summary of all steps
function print_summary() {
  echo -e "\n====== Installation Summary ======"
  for step in "${STEP_ORDER[@]}"; do
    printf "%-40s : %s\n" "$step" "${STATUS[$step]:-Skipped}"
  done
}

# Wrapper to run a step, record its status, and abort on failure
function run_step() {
  local name="$1"; shift
  STEP_ORDER+=("$name")
  echo -e "\n--> $name..."
  if "$@"; then
    STATUS["$name"]="Success"
    echo "    [OK] $name completed."
  else
    STATUS["$name"]="Failed"
    echo "    [ERROR] $name failed."
    print_summary
    exit 1
  fi
}

# Sanity checks
if ! command -v pacman >/dev/null 2>&1; then
  echo "pacman not found. This script is for Arch Linux based distributions." >&2
  exit 1
fi
if [[ $EUID -eq 0 ]]; then
  echo "Please run as your normal user, not root. sudo is used where needed." >&2
  exit 1
fi
if [[ ! -f CMakeLists.txt || ! -f res/50-cannonball-audio.conf ]]; then
  echo "Place this script in the top folder of the cannonball-se project and run it again." >&2
  exit 1
fi

# 1. Confirm with user
echo "Install script for CannonBall-SE, a CannonBall fork by James Pearce"
echo "Copyright (c) 2025, 2026 James Pearce"
echo "For Arch Linux based distributions (pacman)"
echo ""
echo "Note: this performs a full system upgrade (pacman -Syu), because Arch"
echo "does not support partial upgrades."
read -rp "Do you wish to continue (you will be prompted for sudo)? [y/N] " confirm
STEP_ORDER+=("User confirmation")
if [[ "$confirm" =~ ^[Yy] ]]; then
  STATUS["User confirmation"]="Accepted"
else
  STATUS["User confirmation"]="Aborted by user"
  echo "Aborted. No changes made."
  print_summary
  exit 0
fi

# 2. Determine build threads based on RAM
mem_mb=$(( $(awk '/^MemTotal:/ {print $2}' /proc/meminfo) / 1024 ))
if (( mem_mb <= 460 )); then NUMTHREADS=1
elif (( mem_mb <= 920 )); then NUMTHREADS=2
elif (( mem_mb <= 1380 )); then NUMTHREADS=3
else NUMTHREADS=4; fi
STEP_ORDER+=("Determine build threads")
STATUS["Determine build threads"]="Using $NUMTHREADS threads ($mem_mb MB RAM)"

# 3. Upgrade the system and install dependencies
run_step "Upgrade system and install dependencies" sudo pacman -Syu --needed \
  base-devel git cmake pkgconf sdl2-compat libglvnd mesa mpg123 tinyxml2 alsa-utils man-db

# 4. Grant input, video, render and audio group access
for group in input video render audio; do
  if getent group "$group" >/dev/null; then
    run_step "Grant $group group access" sudo usermod -aG "$group" "$USER"
  fi
done

# 5. Configure udev rules (raw HID access, used for wheel rumble)
function configure_udev() {
  echo 'KERNEL=="hidraw*", SUBSYSTEM=="hidraw", MODE="0660", GROUP="input"' |
    sudo tee /etc/udev/rules.d/99-cannonball.rules >/dev/null &&
  sudo udevadm control --reload-rules &&
  sudo udevadm trigger
}
run_step "Configure udev rules" configure_udev

# 6. Allow real-time audio scheduling for the 'audio' group
run_step "Configure audio real-time limits" \
  sudo install -D -m 0644 res/50-cannonball-audio.conf /etc/security/limits.d/50-cannonball-audio.conf

# 7. Prepare and build CannonBall
run_step "Prepare build directories" mkdir -p build roms
run_step "Configure Project with CMake" cmake -S . -B build
run_step "Compile" cmake --build build --parallel "$NUMTHREADS"

# 8. Final summary
print_summary

# 9. Prompt to view the man page
read -rp "Would you like to view the man page now? [y/N] " view_man
if [[ "$view_man" =~ ^[Yy] ]]; then
  man -l docs/cannonball-se.6 || true
else
  echo "You can view it later with: man -l docs/cannonball-se.6"
fi
echo "****************************************************************************************"
echo "IMPORTANT: You must reboot before running CannonBall-SE, and remember to copy in the"
echo "           ROMS. After rebooting, start CannonBall-SE from this directory using:"
echo ""
echo "           build/cannonball-se"
echo ""
echo "           Sound output, wheels and gamepads are configured from the in-game menu."
echo "****************************************************************************************"

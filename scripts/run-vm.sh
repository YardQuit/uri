#!/usr/bin/bash
#
# Opens the image in a virtual machine, in a window. Needs QEMU and a processor
# with virtualisation on; no root.
#
#   ./scripts/run-vm.sh [iso]     install from the ISO, by default the one in
#                                 output/, on a new virtual disk
#   ./scripts/run-vm.sh           once installed, start that disk again
#
# The disk is output/vm.qcow2. Delete it to start over. The mouse is let go with
# Ctrl+Alt+G, and Ctrl+Alt+F fills the screen, which also hands the Super key to
# the virtual machine on most desktops.
set -euo pipefail

cd "$(dirname "$0")/.."
DISK=output/vm.qcow2
VARS=output/vm-firmware.fd
FIRMWARE=/usr/share/edk2/ovmf
ARGS=()

mkdir -p output
if [ ! -e "$DISK" ]; then
    ISO="${1:-$(find output -maxdepth 1 -name '*.iso' -print -quit)}"
    if [ ! -f "$ISO" ]; then
        echo "No ISO found. Give its path, or put it in output/." >&2
        exit 1
    fi
    qemu-img create -q -f qcow2 "$DISK" 64G
    cp "$FIRMWARE/OVMF_VARS.fd" "$VARS"
    # The disk is tried first; while it is empty the ISO starts.
    ARGS+=(-drive "file=$ISO,media=cdrom,if=none,id=iso,readonly=on"
           -device "ide-cd,drive=iso,bootindex=2")
fi

exec qemu-system-x86_64 -name uri -machine q35,accel=kvm -cpu host -smp 4 -m 8G \
    -drive "if=pflash,format=raw,readonly=on,file=$FIRMWARE/OVMF_CODE.fd" \
    -drive "if=pflash,format=raw,file=$VARS" \
    -drive "file=$DISK,if=none,id=disk,discard=unmap" -device virtio-blk-pci,drive=disk,bootindex=1 \
    -device virtio-vga-gl -display gtk,gl=on -device qemu-xhci -device usb-tablet \
    -nic user,model=virtio-net-pci "${ARGS[@]}"

#!/usr/bin/env bash
set -euo pipefail

image=$1
output_dir=${2:?Provide a writable output directory}
mkdir -p -- "$output_dir"
work_dir=$(mktemp -d)
trap 'rm -r -- "$work_dir"' EXIT
raw="$work_dir/firmware.raw"

gzip -dc -- "$image" > "$raw"
original_size=$(stat -c '%s' "$raw")
gib=$((1024 * 1024 * 1024))
capacity_gib=$(((original_size + gib - 1) / gib))
if ((capacity_gib < 2)); then
    capacity_gib=2
fi

if ((original_size < capacity_gib * gib)); then
    qemu-img resize -f raw "$raw" "${capacity_gib}G"
fi
sgdisk -e "$raw"
sgdisk -v "$raw"

vmdk="openwrt-esxi-${capacity_gib}g.vmdk"
qemu-img convert -f raw -O vmdk -o subformat=streamOptimized,adapter_type=lsilogic \
    "$raw" "$work_dir/$vmdk"
qemu-img info --output=json -f vmdk "$work_dir/$vmdk" |
    python3 -c 'import json, sys; actual = json.load(sys.stdin)["virtual-size"]; expected = int(sys.argv[1]); sys.exit(f"Unexpected VMDK size: {actual} (expected {expected})" if actual != expected else 0)' "$((capacity_gib * gib))"
qemu-img compare -f raw -F vmdk "$raw" "$work_dir/$vmdk"

mv -- "$work_dir/$vmdk" "$output_dir/$vmdk"
cd "$output_dir"
sha256sum "$vmdk" > "$vmdk.sha256"
qemu-img info -f vmdk "$vmdk"

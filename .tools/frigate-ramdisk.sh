#!/usr/bin/env bash
# Manages the host-level RAM disk (tmpfs) that Frigate uses for recordings.
# Because the mount belongs to the host (not to Docker), container restarts keep the data;
# only a host reboot clears it.
#   ./frigate-ramdisk.sh
# Asks what to do: set (create/resize) the disk in GB, or remove it. Prints a summary at the end.
# Needs sudo (edits /etc/fstab and mounts/unmounts).
set -euo pipefail

MNT="/mnt/frigate-rec"
FSTAB="/etc/fstab"
MARK="# frigate-ramdisk"
OWNER_UID="$(id -u)"
OWNER_GID="$(id -g)"

is_mounted() { findmnt -rn "$MNT" >/dev/null 2>&1; }
in_fstab()   { grep -qE "^[^#]*[[:space:]]${MNT}[[:space:]]" "$FSTAB"; }

drop_fstab_entry() {
  sudo sed -i "\#[[:space:]]${MNT}[[:space:]]#d; \#^${MARK}\$#d" "$FSTAB"
}

set_disk() {
  local gb
  read -rp "New RAM disk size in GB (whole number): " gb
  [[ "$gb" =~ ^[1-9][0-9]*$ ]] || { echo "Not a valid whole number: '$gb'"; exit 1; }

  local avail_gb
  avail_gb="$(awk '/MemAvailable/ {printf "%d", $2/1024/1024}' /proc/meminfo)"
  if [ "$gb" -gt "$avail_gb" ]; then
    echo "Warning: ${gb} GB is more than the RAM currently available (~${avail_gb} GB)."
    read -rp "Continue anyway? [y/N] " ans
    [[ "$ans" =~ ^[yY]$ ]] || { echo "Aborted."; exit 1; }
  fi

  local line="tmpfs ${MNT} tmpfs size=${gb}g,uid=${OWNER_UID},gid=${OWNER_GID},mode=0755 0 0"
  sudo mkdir -p "$MNT"
  if in_fstab; then drop_fstab_entry; fi
  printf '%s\n%s\n' "$MARK" "$line" | sudo tee -a "$FSTAB" >/dev/null
  sudo systemctl daemon-reload

  if is_mounted; then
    echo ">> Already mounted: resizing live (data is kept)"
    sudo mount -o "remount,size=${gb}g" "$MNT"
  else
    echo ">> Mounting"
    sudo mount "$MNT"
  fi
}

remove_disk() {
  if ! is_mounted && ! in_fstab; then
    echo "Nothing to remove: no mount and no fstab entry for $MNT."
    return
  fi
  echo "This unmounts $MNT (all recordings in it are lost) and removes the fstab entry."
  echo "Stop the Frigate container first if it uses this path."
  read -rp "Remove the RAM disk? [y/N] " ans
  [[ "$ans" =~ ^[yY]$ ]] || { echo "Aborted."; exit 1; }

  if is_mounted; then
    sudo umount "$MNT" || { echo "Unmount failed (busy?). Stop the container using $MNT and retry."; exit 1; }
  fi
  in_fstab && drop_fstab_entry
  sudo systemctl daemon-reload
  sudo rmdir "$MNT" 2>/dev/null || true
}

summary() {
  echo
  echo "=== Summary ==="
  echo "Path:   $MNT"
  if is_mounted; then
    echo "Status: mounted"
    df -h "$MNT" | sed 's/^/        /'
    findmnt -rn -o OPTIONS "$MNT" | sed 's/^/Opts:   /'
  else
    echo "Status: not mounted"
  fi
  if in_fstab; then
    echo "fstab:  $(grep -E "[[:space:]]${MNT}[[:space:]]" "$FSTAB")"
  else
    echo "fstab:  no entry (will not return after reboot)"
  fi
  echo "Compose bind mount:  ${MNT}:/media/frigate"
  echo "Note: data survives container restarts; a host reboot empties it."
}

echo "Frigate RAM disk ($MNT)"
echo "  1) Set new size (GB) - create or resize"
echo "  2) Remove the disk"
read -rp "Choose [1/2]: " choice
case "$choice" in
  1) set_disk ;;
  2) remove_disk ;;
  *) echo "Unknown choice: '$choice'"; exit 1 ;;
esac
summary

#!/usr/bin/env bash
set -euo pipefail

if (( EUID == 0 )) && [[ "${FS_LAB_DOCKER:-}" != "1" ]]; then
  echo 'На хосте запускайте скрипт обычным пользователем, не через sudo.' >&2
  exit 1
fi

SUDO=""
if (( EUID != 0 )); then
  for cmd in sudo; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      echo "Не найдена команда: $cmd" >&2
      exit 1
    fi
  done
  SUDO="sudo"
fi

for cmd in mount umount findmnt mkfs.ext4 truncate; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Не найдена команда: $cmd" >&2
    exit 1
  fi
done

BASE="$HOME/filesystem-lab"
MARKER="$BASE/.managed-by-setup"

KNOWN_MOUNTS=(
  "$BASE/bind/file_target.txt"
  "$BASE/bind/new_target"
  "$BASE/bind/release_target"
  "$BASE/bind/target"
  "$BASE/mount/tmpfs_new"
  "$BASE/mount/tmpfs_release"
  "$BASE/ram"
  "$BASE/mount/readonly"
  "$BASE/mount/ready"
  "$BASE/mount/reveal"
  "$BASE/mount/mnt"
)

SCRIPT_PATH="$(realpath -- "${BASH_SOURCE[0]}")"
case "$SCRIPT_PATH" in
  "$BASE"/*)
    echo "Переместите скрипт за пределы $BASE перед запуском." >&2
    exit 1
    ;;
esac

if [[ -L "$BASE" || ( -e "$BASE" && ! -d "$BASE" ) ]]; then
  echo "Небезопасный путь: $BASE" >&2
  exit 1
fi
if [[ -d "$BASE" && ! -f "$MARKER" ]]; then
  echo "Каталог $BASE уже существует, но не создан этим скриптом. Не трогаю его." >&2
  exit 1
fi

while IFS= read -r target; do
  case "$target" in
    "$BASE"|"$BASE/"*)
      known=false
      for expected in "${KNOWN_MOUNTS[@]}"; do
        if [[ "$target" == "$expected" ]]; then known=true; break; fi
      done
      if [[ "$known" == false ]]; then
        echo "Найдена посторонняя точка монтирования: $target. Сначала размонтируйте её." >&2
        exit 1
      fi
      ;;
  esac
done < <(findmnt -rn -o TARGET)

if [[ -n "$SUDO" ]]; then
  $SUDO true
fi

for target in "${KNOWN_MOUNTS[@]}"; do
  if findmnt -rn -o TARGET | grep -Fx -- "$target" >/dev/null; then
    $SUDO umount -- "$target"
  fi
done

mkdir -p -- "$BASE"
printf 'filesystem-lab setup\n' > "$MARKER"

$SUDO rm -rf -- "$BASE/files" "$BASE/links" "$BASE/mount" \
  "$BASE/ram" "$BASE/bind" "$BASE/workspace"
mkdir -p -- "$BASE/files" "$BASE/links" \
  "$BASE/mount/mnt" "$BASE/mount/ready" "$BASE/mount/reveal" \
  "$BASE/mount/readonly" "$BASE/mount/tmpfs_new" "$BASE/mount/tmpfs_release" \
  "$BASE/ram" "$BASE/bind/source" "$BASE/bind/target" \
  "$BASE/bind/new_target" "$BASE/bind/release_target" "$BASE/workspace"

printf 'Laboratory data\n' > "$BASE/files/a.txt"
cp -- "$BASE/files/a.txt" "$BASE/files/b.txt"
ln -- "$BASE/files/a.txt" "$BASE/files/c.txt"
ln -s -- a.txt "$BASE/files/d.txt"
ln -s -- absent.txt "$BASE/files/e.txt"
ln -s -- ../files/a.txt "$BASE/links/relative.txt"
ln -s -- "$BASE/files/a.txt" "$BASE/links/absolute.txt"
ln -s -- relative.txt "$BASE/links/chain.txt"

truncate -s 32M -- "$BASE/mount/disk.img"
mkfs.ext4 -F -q "$BASE/mount/disk.img"
printf 'Hidden before mount\n' > "$BASE/mount/mnt/covered.txt"
$SUDO mount -t ext4 -o loop "$BASE/mount/disk.img" "$BASE/mount/mnt"
$SUDO chown "$(id -u):$(id -g)" "$BASE/mount/mnt"
printf 'This file is inside the ext4 image\n' > "$BASE/mount/mnt/inside.txt"

for name in ready readonly reveal; do
  truncate -s 16M -- "$BASE/mount/$name.img"
  mkfs.ext4 -F -q "$BASE/mount/$name.img"
done
printf 'Visible after unmount\n' > "$BASE/mount/reveal/covered.txt"
$SUDO mount -t ext4 -o loop "$BASE/mount/reveal.img" "$BASE/mount/reveal"

$SUDO mount -t tmpfs -o "size=32M,uid=$(id -u),gid=$(id -g),mode=0755" \
  tmpfs "$BASE/ram"
printf 'Temporary data\n' > "$BASE/ram/note.txt"
dd if=/dev/zero of="$BASE/ram/sample.bin" bs=1M count=4 status=none
printf 'Visible after unmount\n' > "$BASE/mount/tmpfs_release/covered.txt"
$SUDO mount -t tmpfs -o size=8M tmpfs "$BASE/mount/tmpfs_release"

printf 'Shared directory content\n' > "$BASE/bind/source/shared.txt"
printf 'Hidden while bind-mounted\n' > "$BASE/bind/target/covered.txt"
$SUDO mount --bind "$BASE/bind/source" "$BASE/bind/target"
printf 'Visible after unmount\n' > "$BASE/bind/release_target/covered.txt"
$SUDO mount --bind "$BASE/bind/source" "$BASE/bind/release_target"
printf 'File before bind mount\n' > "$BASE/bind/file_target.txt"

for target in "$BASE/mount/mnt" "$BASE/mount/reveal" "$BASE/ram" \
              "$BASE/mount/tmpfs_release" "$BASE/bind/target" "$BASE/bind/release_target"; do
  if ! findmnt -rn -o TARGET | grep -Fx -- "$target" >/dev/null; then
    echo "Не смонтирован: $target" >&2
    exit 1
  fi
done

printf '\nГотово: %s\n' "$BASE"
echo 'Подготовлены ext4, tmpfs и bind mount, а также отдельные цели для заданий mount/umount.'
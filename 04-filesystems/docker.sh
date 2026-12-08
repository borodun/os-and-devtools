#!/usr/bin/env bash
set -euo pipefail

IMAGE=debian:latest
PREFIX=fs-lab-
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<EOF
использование:
  ./docker.sh up <имя>       создать изолированный контейнер и подготовить окружение
  ./docker.sh setup <имя>    сбросить окружение контейнера к исходному состоянию
  ./docker.sh shell <имя>    открыть оболочку внутри контейнера
  ./docker.sh down <имя>     удалить контейнер
  ./docker.sh down-all       удалить все контейнеры ${PREFIX}*
EOF
  exit 1
}

need() {
  command -v docker >/dev/null 2>&1 || { echo "docker не найден" >&2; exit 1; }
}

name_of() {
  [[ "$1" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]*$ ]] || { echo "некорректное имя: $1" >&2; exit 1; }
  echo "${PREFIX}$1"
}

cmd="${1:-}"; shift || true
case "$cmd" in
  up)
    need
    [[ $# -ge 1 ]] || usage
    c="$(name_of "$1")"
    docker rm -f "$c" >/dev/null 2>&1 || true
    docker run -d --privileged --name "$c" -e FS_LAB_DOCKER=1 "$IMAGE" sleep infinity >/dev/null
    docker exec "$c" sh -c 'apt-get update -qq && apt-get install -y -qq --no-install-recommends e2fsprogs >/dev/null'
    docker cp "$HERE/setup.sh" "$c:/setup.sh"
    docker exec -e FS_LAB_DOCKER=1 "$c" bash /setup.sh
    echo
    echo "Вход студента:  ./docker.sh shell $1"
    ;;
  setup)
    need
    [[ $# -ge 1 ]] || usage
    c="$(name_of "$1")"
    docker ps --format '{{.Names}}' | grep -Fxq "$c" || { echo "контейнер $c не запущен (./docker.sh up $1)" >&2; exit 1; }
    docker cp "$HERE/setup.sh" "$c:/setup.sh"
    docker exec -e FS_LAB_DOCKER=1 "$c" bash /setup.sh
    ;;
  shell)
    need
    [[ $# -ge 1 ]] || usage
    c="$(name_of "$1")"
    docker ps --format '{{.Names}}' | grep -Fxq "$c" || { echo "контейнер $c не запущен (./docker.sh up $1)" >&2; exit 1; }
    docker exec -it -w /root/filesystem-lab "$c" bash
    ;;
  down)
    need
    [[ $# -ge 1 ]] || usage
    docker rm -f "$(name_of "$1")" >/dev/null
    echo "контейнер удалён"
    ;;
  down-all)
    need
    docker ps -a --format '{{.Names}}' | grep "^${PREFIX}" | xargs -r docker rm -f >/dev/null
    echo "все контейнеры ${PREFIX}* удалены"
    ;;
  *)
    usage
    ;;
esac
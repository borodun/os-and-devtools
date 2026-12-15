#!/bin/bash
set -u

PIDFILE="${TMPDIR:-/tmp}/scene-$(id -u).pids"

launch() {
    setsid bash -c 'printf "%s\n" "$$" >> "$1"; shift; exec "$@"' \
        scene "$PIDFILE" "$@" >/dev/null 2>&1 &
    sleep 0.1
}

describe() {
    while read -r p; do
        [[ -r /proc/$p/status ]] || { echo "  pid $p — уже завершён"; continue; }
        st=$(awk '/^State:/{print $2}' /proc/$p/status)
        nm=$(awk '/^Name:/{print $2}' /proc/$p/status)
        pp=$(awk '/^PPid:/{print $2}' /proc/$p/status)
        echo "  pid=$p state=$st name=$nm ppid=$pp"
    done < "$PIDFILE"
    if [[ -f "$PIDFILE" ]]; then
        zpid=$(ps -eo pid,ppid,stat --no-headers | awk -v OFS=" " '$3 ~ /^Z/ {print $1, $2}' | \
               while read -r z zp; do grep -qx "$zp" "$PIDFILE" && echo "$z"; done)
        for z in $zpid; do
            echo "  pid=$z state=Z (зомби, родитель из списка выше)"
        done
    fi
}

case "${1:-}" in
    start)
        : > "$PIDFILE"

        launch sleep 600

        launch sleep 601
        n=$(wc -l < "$PIDFILE")
        kill -STOP "$(sed -n "${n}p" "$PIDFILE")"

        setsid bash -c 'sleep 602 & printf "%s\n" "$!" >> "$1"' scene "$PIDFILE" \
            >/dev/null 2>&1 &

        if command -v python3 >/dev/null 2>&1; then
            launch python3 -c 'import os,time; pid=os.fork(); time.sleep(600) if pid>0 else os._exit(0)'
        else
            echo "предупреждение: python3 не найден — зомби не создан (состояние Z не появится)" >&2
        fi

        launch yes

        echo "стенд запущен (pidfile: $PIDFILE)"
        describe
        echo
        echo "роли: sleep 600 — S; sleep 601 — T (остановлен);"
        echo "       sleep 602 — сирота (его PPID не из списка: ближайший"
        echo "       сублидер, часто systemd --user, а не PID 1);"
        echo "       python3 — родитель зомби; yes — нагрузка на CPU."
        ;;

    stop)
        [[ -f "$PIDFILE" ]] || { echo "стенд не запущен (нет $PIDFILE)"; exit 0; }
        while read -r p; do
            kill -CONT "$p" 2>/dev/null
            kill "$p" 2>/dev/null
        done < "$PIDFILE"
        rm -f "$PIDFILE"
        echo "стенд остановлен"
        ;;

    show)
        [[ -f "$PIDFILE" ]] || { echo "стенд не запущен (нет $PIDFILE)"; exit 1; }
        describe
        ;;

    *)
        echo "использование: $0 start|stop|show" >&2
        exit 1
        ;;
esac
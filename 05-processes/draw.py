#!/usr/bin/env python3
import argparse
import os
import random
import re
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
QUESTIONS = os.path.join(ROOT, "questions.md")
LOG = os.path.join(ROOT, "tickets.log")

SALT = "proc-lab-v1"

GROUPS = [
    ("PID, дерево, предки", [1, 2, 3, 5, 28], [1, 2, 28]),
    ("Сигналы и коды возврата", [6, 7, 15, 16, 22, 26, 30], [3, 16, 23, 25, 27]),
    ("Управление заданиями и группы", [8, 18, 27], [24, 26, 31]),
    ("/proc", [9, 17], [5, 6, 7, 17]),
    ("Зомби и сироты", [4, 10, 24], [8, 9]),
    ("Контейнеры: PID и остановка", [11, 12, 14, 25], [10, 11, 12, 13, 20, 21]),
    ("Контейнеры: лимиты", [13], [14, 15, 18, 19]),
    ("Наблюдение и нагрузка", [19, 20, 21, 23, 29], [4, 22]),
    ("Приоритет и exec", [], [29, 30]),
]


def load_pool():
    theory = {}
    practice = {}
    if not os.path.exists(QUESTIONS):
        return theory, practice
    with open(QUESTIONS, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"\|\s*(Т|П)\s*(\d+)\s*\|\s*(.+?)\s*\|", line)
            if not m:
                continue
            kind, num, text = m.group(1), int(m.group(2)), m.group(3)
            if kind == "Т":
                theory[num] = text
            else:
                practice[num] = text
    return theory, practice


def validate_groups(theory, practice):
    t_covered = [n for _, t, _ in GROUPS for n in t]
    p_covered = [n for _, _, p in GROUPS for n in p]
    if sorted(t_covered) != sorted(theory):
        missing = sorted(set(theory) - set(t_covered))
        extra = sorted(set(t_covered) - set(theory))
        raise SystemExit(
            "GROUPS не покрывает банк теории: не учтены %s, лишние %s"
            % (missing, extra)
        )
    if sorted(p_covered) != sorted(practice):
        missing = sorted(set(practice) - set(p_covered))
        extra = sorted(set(p_covered) - set(practice))
        raise SystemExit(
            "GROUPS не покрывает банк практики: не учтены %s, лишние %s"
            % (missing, extra)
        )


def load_log():
    log = {}
    if not os.path.exists(LOG):
        return log
    with open(LOG, encoding="utf-8") as f:
        for line in f:
            parts = line.split()
            if len(parts) >= 3 and parts[1].startswith("Т") and any(
                x.startswith("П") for x in parts[2:]
            ):
                sid = parts[0]
                log[sid] = (
                    [int(x[1:]) for x in parts[1:] if x.startswith("Т")],
                    [int(x[1:]) for x in parts if x.startswith("П")],
                )
    return log


def save_log(log, order):
    with open(LOG, "w", encoding="utf-8") as f:
        for sid in order:
            t, p = log[sid]
            f.write(
                "%s %s %s\n"
                % (sid, " ".join("Т%d" % n for n in t), " ".join("П%d" % n for n in p))
            )


def usage_counts(log):
    t_use = {}
    p_use = {}
    for t, p in log.values():
        for n in t:
            t_use[n] = t_use.get(n, 0) + 1
        for n in p:
            p_use[n] = p_use.get(n, 0) + 1
    return t_use, p_use


def draw_ticket(t_groups, p_groups, theory, practice, n_theory, n_practice, t_use, p_use, rng):
    t_res = []
    p_res = []
    t_groups_used = set()
    p_groups_used = set()
    def group_key(g, nums, use):
        fresh = sum(1 for n in nums if use.get(n, 0) == 0)
        return (0 if fresh else 1, -fresh, sum(use.get(n, 0) for n in nums), rng.random())

    for _ in range(n_theory):
        cand = [g for g in t_groups if g[1] and g[0] not in t_groups_used]
        if not cand:
            raise SystemExit("не хватает групп теории для билета")
        g = sorted(cand, key=lambda g: group_key(g, g[1], t_use))[0]
        t_groups_used.add(g[0])
        q = sorted(g[1], key=lambda n: (t_use.get(n, 0), rng.random()))[0]
        t_res.append(q)
    for _ in range(n_practice):
        cand = [g for g in p_groups if g[2] and g[0] not in p_groups_used]
        if not cand:
            raise SystemExit("не хватает групп практики для билета")
        g = sorted(cand, key=lambda g: group_key(g, g[2], p_use))[0]
        p_groups_used.add(g[0])
        q = sorted(g[2], key=lambda n: (p_use.get(n, 0), rng.random()))[0]
        p_res.append(q)
    return sorted(t_res), sorted(p_res), sorted(t_groups_used), sorted(p_groups_used)


def print_ticket(sid, t, p, theory, practice, t_groups, p_groups, text, issued):
    if text:
        print("Билет: %s%s" % (sid, " (уже выдан)" if issued else ""))
        print("Теория:")
        for n in t:
            g = next((name for name, ts, _ in t_groups if n in ts), "?")
            print("  Т%d. [%s] %s" % (n, g, theory[n]))
        print("Практика:")
        for n in p:
            g = next((name for name, _, ps in p_groups if n in ps), "?")
            print("  П%d. [%s] %s" % (n, g, practice[n]))
    else:
        print(
            "Билет: %-20s теория: %s   практика: %s"
            % (sid, " ".join("Т%d" % n for n in t), " ".join("П%d" % n for n in p))
        )


def main():
    ap = argparse.ArgumentParser(
        description="Билеты: N теоретических и N практических вопросов из разных групп, "
        "с учётом уже выданных (журнал tickets.log). Без аргументов — следующий билет "
        "со сквозным номером."
    )
    ap.add_argument("ids", nargs="*", help="идентификаторы студентов (без аргументов — следующий номер)")
    ap.add_argument("--from", dest="idfile", metavar="ФАЙЛ",
                    help="файл со списком идентификаторов (по одному в строке)")
    ap.add_argument("--text", action="store_true", help="печатать полные тексты вопросов")
    ap.add_argument("--theory", type=int, default=3, help="число теоретических вопросов (по умолчанию 3)")
    ap.add_argument("--practice", type=int, default=3, help="число практических заданий (по умолчанию 3)")
    ap.add_argument("--undo", metavar="ИД", help="отменить выдачу билета студенту (для перерисовки)")
    ap.add_argument("--show", action="store_true", help="показать журнал выданных билетов")
    args = ap.parse_args()

    theory, practice = load_pool()
    if not theory or not practice:
        print("не могу разобрать банк вопросов: %s" % QUESTIONS, file=sys.stderr)
        sys.exit(1)
    validate_groups(theory, practice)

    log = load_log()
    order = list(log.keys())

    if args.show:
        if not log:
            print("журнал пуст: %s" % LOG)
            return
        t_use, p_use = usage_counts(log)
        for sid in order:
            t, p = log[sid]
            print("%-20s %s  %s" % (sid, " ".join("Т%d" % n for n in t), " ".join("П%d" % n for n in p)))
        print("выдано: %d" % len(log))
        reused_t = sorted(n for n, c in t_use.items() if c > 1)
        reused_p = sorted(n for n, c in p_use.items() if c > 1)
        if reused_t or reused_p:
            print("уже повторяются: %s %s" % (
                " ".join("Т%d" % n for n in reused_t),
                " ".join("П%d" % n for n in reused_p)))
        return

    if args.undo:
        if args.undo not in log:
            print("студент не найден в журнале: %s" % args.undo, file=sys.stderr)
            sys.exit(1)
        del log[args.undo]
        order.remove(args.undo)
        save_log(log, order)
        print("выдача для %s отменена" % args.undo)
        return

    ids = list(args.ids)
    if args.idfile:
        with open(args.idfile, encoding="utf-8") as f:
            ids += [l.strip() for l in f if l.strip()]
    if not ids:
        used = set()
        for sid in log:
            m = re.match(r"студент-(\d+)$", sid)
            if m:
                used.add(int(m.group(1)))
        n = 1
        while n in used:
            n += 1
        ids = ["студент-%d" % n]
    if args.theory > len(theory) or args.practice > len(practice):
        print("слишком много заданий на билет", file=sys.stderr)
        sys.exit(1)

    t_use, p_use = usage_counts(log)
    rng = random.Random()
    new = False
    for sid in ids:
        if sid in log:
            t, p = log[sid]
            print_ticket(sid, t, p, theory, practice, GROUPS, GROUPS, args.text, issued=True)
            continue
        t, p, tgs, pgs = draw_ticket(
            GROUPS, GROUPS, theory, practice,
            args.theory, args.practice, t_use, p_use, rng,
        )
        log[sid] = (t, p)
        order.append(sid)
        new = True
        reused = ["Т%d" % n for n in t if t_use.get(n, 0) > 0] + [
            "П%d" % n for n in p if p_use.get(n, 0) > 0
        ]
        print_ticket(sid, t, p, theory, practice, GROUPS, GROUPS, args.text, issued=False)
        if reused:
            print("  (внимание: уже выдавались: %s)" % " ".join(reused))
        for n in t:
            t_use[n] = t_use.get(n, 0) + 1
        for n in p:
            p_use[n] = p_use.get(n, 0) + 1

    if new:
        save_log(log, order)


if __name__ == "__main__":
    main()
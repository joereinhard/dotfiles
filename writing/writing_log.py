#!/usr/bin/env python3
"""Writing activity and goals, from the writing-log.md files kept by
Neovim's writing sessions (the plugin in nvim/lua/writing; format: FORMAT.md).

A log has a `## YYYY-MM-DD` heading per day with a table row per session
(type, net words, active time, and the total words in the project's files
of that type), and optionally a `## Goals` table.

    writing-log [grid]            GitHub-style grid of writing days, with the
                                  current length of the manuscript and notes,
                                  time and words written, and the current streak
        PATH                      a project, or a folder of projects (combined;
                                  up to 3 folder levels down). Default: here
        --projects                one grid per project
        --manuscript, --notes     only that type of session
        -v, --verbose             also the longest streak, session count and
                                  goal history
        --weeks N                 the last N weeks (default: from the month of
                                  the first session, as many weeks as fit)
        --year YYYY               that calendar year, with its totals and
                                  longest streak
                                  (spans wider than the terminal are split into
                                  blocks, one under the other)

    writing-log goal              this project's goals and today's progress
    writing-log goal TYPE GOAL... set a daily goal for manuscript or notes
                                  sessions: words (500w), time (30m, 1h, 1h30m)
                                  or both; --all needs both met (default: either)
    writing-log goal TYPE off     no goal for that type from today
        -C DIR                    the project at DIR instead of here

Goals: without any, every day with a session counts toward the streak. With
goals, a day counts when the sessions of a type with a goal meet it (any
type will do). Each goal applies from the day it's set, so changing a goal
doesn't change how earlier days are judged.
"""

import argparse
import datetime as dt
import os
import re
import shutil
import sys
from dataclasses import dataclass
from pathlib import Path

LOG_NAME = "writing-log.md"
TYPES = ("manuscript", "notes")
SKIP_DIRS = {"node_modules", "__pycache__", "Library"}
MAX_DEPTH = 3  # folder levels searched below the starting folder

DAY_RE = re.compile(r"^## (\d{4}-\d{2}-\d{2})\s*$")
GOALS_HEADING = "## Goals"
# A session row: starts with a time, e.g. "| 09:14 | 10:02 | notes | +412 | 0:41 |"
SESSION_RE = re.compile(r"^\|\s*\d{1,2}:\d{2}\s*\|")
# A goal row: starts with a date, e.g. "| 2026-11-28 | manuscript | 500 | 30 | any |"
GOAL_RE = re.compile(r"^\|\s*\d{4}-\d{2}-\d{2}\s*\|")
TIME_RE = re.compile(r"^(\d+):(\d{2})$")
GOAL_HEADER = [
    "| Since      | Type       | Words | Minutes | Need |",
    "|------------|------------|------:|--------:|------|",
]

COLOR = sys.stdout.isatty() and "NO_COLOR" not in os.environ
MET = "\033[38;5;35m■\033[0m" if COLOR else "■"  # goal met (or any writing, without goals)
SHORT = "\033[38;5;65m▪\033[0m" if COLOR else "▪"  # wrote, but missed the goal
EMPTY = "\033[38;5;245m·\033[0m" if COLOR else "·"
DIM = "\033[2m{}\033[0m" if COLOR else "{}"
BOLD = "\033[1m{}\033[0m" if COLOR else "{}"


# The log ---------------------------------------------------------------------

@dataclass
class Session:
    day: dt.date
    type: str
    words: int  # net words
    seconds: int  # active time
    total: int | None  # words in the project's files of this type (None in older rows)


@dataclass
class Goal:
    since: dt.date
    type: str
    words: int | None
    minutes: int | None
    need: str  # "any" or "all"

    @property
    def set(self) -> bool:
        return self.words is not None or self.minutes is not None

    def met(self, words: int, seconds: int) -> bool:
        checks = []
        if self.words is not None:
            checks.append(words >= self.words)
        if self.minutes is not None:
            checks.append(seconds >= self.minutes * 60)
        return all(checks) if self.need == "all" else any(checks)

    def describe(self) -> str:
        if not self.set:
            return "no goal"
        parts = []
        if self.words is not None:
            parts.append(plural(self.words, "word"))
        if self.minutes is not None:
            parts.append(format_time(self.minutes * 60))
        joiner = " and " if self.need == "all" else " or "
        return joiner.join(parts) + " a day"


@dataclass
class Project:
    name: str
    log: Path
    sessions: list[Session]
    goals: list[Goal]

    def goal_for(self, kind: str, day: dt.date) -> Goal | None:
        """The goal for a type in effect on a day (None if there's none)."""
        current = None
        for goal in self.goals:
            if goal.type == kind and goal.since <= day:
                current = goal
        return current if current and current.set else None


def cells(line: str) -> list[str]:
    return [c.strip() for c in line.strip().strip("|").split("|")]


def to_int(text: str) -> int | None:
    try:
        return int(text.replace(",", ""))
    except ValueError:
        return None


def read_log(log: Path) -> Project:
    sessions, goals = [], []
    day = None
    in_goals = False
    for line in log.read_text(encoding="utf-8").splitlines():
        if line.startswith("## "):
            in_goals = line.strip() == GOALS_HEADING
            heading = DAY_RE.match(line)
            try:
                day = dt.date.fromisoformat(heading.group(1)) if heading else None
            except ValueError:
                day = None
        elif in_goals and GOAL_RE.match(line):
            c = cells(line) + [""] * 5
            try:
                since = dt.date.fromisoformat(c[0])
            except ValueError:
                continue
            need = "all" if c[4].lower() == "all" else "any"
            goals.append(Goal(since, normalize_type(c[1]) or c[1], to_int(c[2]), to_int(c[3]), need))
        elif day and SESSION_RE.match(line):
            c = cells(line) + [""] * 6
            time = TIME_RE.match(c[4])
            seconds = (int(time.group(1)) * 60 + int(time.group(2))) * 60 if time else 0
            sessions.append(Session(day, c[2], to_int(c[3]) or 0, seconds, to_int(c[5])))
    goals.sort(key=lambda g: g.since)
    return Project(log.parent.name, log, sessions, goals)


def find_logs(start: Path) -> list[Path]:
    """The project log above `start`, or else every log below it (up to
    MAX_DEPTH levels down)."""
    above = find_log_above(start)
    if above:
        return [above]
    logs = []
    for folder, dirs, files in os.walk(start):
        depth = len(Path(folder).relative_to(start).parts)
        dirs[:] = [] if depth >= MAX_DEPTH else sorted(
            d for d in dirs if not d.startswith(".") and d not in SKIP_DIRS)
        if LOG_NAME in files:
            logs.append(Path(folder) / LOG_NAME)
    return logs


def find_log_above(start: Path) -> Path | None:
    for folder in [start, *start.parents]:
        log = folder / LOG_NAME
        if log.is_file():
            return log
    return None


def normalize_type(text: str) -> str | None:
    text = text.strip().lower()
    if text == "manuscript":
        return "manuscript"
    if text in ("notes", "note"):
        return "notes"
    return None


# Days and streaks ------------------------------------------------------------

def judge_days(project: Project, types: tuple[str, ...]) -> tuple[set[dt.date], set[dt.date]]:
    """Days meeting the goal, and days with writing that missed it."""
    totals: dict[tuple[dt.date, str], list[int]] = {}
    for s in project.sessions:
        if s.type in types:
            entry = totals.setdefault((s.day, s.type), [0, 0])
            entry[0] += s.words
            entry[1] += s.seconds
    days = {day for day, _ in totals}
    met = set()
    for day in days:
        goals = {t: project.goal_for(t, day) for t in types}
        goals = {t: g for t, g in goals.items() if g}
        if not goals:
            met.add(day)  # no goal: any writing counts
            continue
        for kind, goal in goals.items():
            words, seconds = totals.get((day, kind), [0, 0])
            if (day, kind) in totals and goal.met(words, seconds):
                met.add(day)
                break
    return met, days - met


def streaks(met: set[dt.date], today: dt.date) -> tuple[int, int]:
    """Current streak (today may not be met yet) and longest streak."""
    current = 0
    day = today if today in met else today - dt.timedelta(days=1)
    while day in met:
        current += 1
        day -= dt.timedelta(days=1)
    longest = run = 0
    previous = None
    for day in sorted(met):
        run = run + 1 if previous and day - previous == dt.timedelta(days=1) else 1
        longest = max(longest, run)
        previous = day
    return current, longest


# Formatting ------------------------------------------------------------------

def plural(count: int, word: str) -> str:
    return f"{count:,} {word}{'' if count == 1 else 's'}"


def format_time(seconds: int) -> str:
    hours, minutes = divmod(seconds // 60, 60)
    if hours and minutes:
        return f"{hours}h {minutes:02d}m"
    return f"{hours}h" if hours else f"{minutes}m"


# The grid --------------------------------------------------------------------

def monday_of(day: dt.date) -> dt.date:
    return day - dt.timedelta(days=day.weekday())


def first_day(days: set[dt.date], today: dt.date, weeks: int | None, fit: int) -> dt.date:
    """First day to show: the start of the month with the earliest activity
    (but no more weeks than fit), or `weeks` weeks back if given."""
    this_monday = monday_of(today)
    if weeks:
        return this_monday - dt.timedelta(weeks=weeks - 1)
    month_start = min((d for d in days if d <= today), default=today).replace(day=1)
    return max(month_start, this_monday - dt.timedelta(weeks=fit - 1))


def month_labels(mondays: list[dt.date], first: dt.date, years: bool) -> str:
    """Month names above the first week of each month (or the first week
    shown). With `years`, January says which year: "Jan '27"."""
    months = [" "] * (len(mondays) * 2)
    last_month = None
    for w, monday in enumerate(mondays):
        label_day = max(monday, first)
        if label_day.month != last_month:
            name = label_day.strftime("%b")
            if years and label_day.month == 1:
                name += label_day.strftime(" '%y")
            if w * 2 + len(name) <= len(months) and all(c == " " for c in months[w * 2:w * 2 + len(name) + 1]):
                months[w * 2:w * 2 + len(name)] = name
            last_month = label_day.month
    return "".join(months).rstrip()


def grid(met: set[dt.date], short: set[dt.date], first: dt.date, last: dt.date, fit: int) -> list[str]:
    """Rows of the grid from `first` to `last`: month labels, then Monday to
    Sunday. Spans wider than `fit` weeks are split into blocks, one under
    the other, so lines never wrap."""
    first_monday = monday_of(first)
    weeks = (monday_of(last) - first_monday).days // 7 + 1
    mondays = [first_monday + dt.timedelta(weeks=w) for w in range(weeks)]
    years = first.year != last.year
    labels = ["Mon", "", "Wed", "", "Fri", "", ""]

    rows = []
    for block in range(0, weeks, fit):
        block_mondays = mondays[block:block + fit]
        if rows:
            rows.append("")
        rows.append("    " + DIM.format(month_labels(block_mondays, max(first, block_mondays[0]), years)))
        for weekday in range(7):
            row = []
            for monday in block_mondays:
                day = monday + dt.timedelta(days=weekday)
                if day < first or day > last:
                    row.append(" ")
                elif day in met:
                    row.append(MET)
                elif day in short:
                    row.append(SHORT)
                else:
                    row.append(EMPTY)
            rows.append(DIM.format(f"{labels[weekday]:<3}") + " " + " ".join(row).rstrip())
    return rows


def format_day(day: dt.date, today: dt.date) -> str:
    return day.strftime("%b %-d" if day.year == today.year else "%b %-d, %Y")


def goal_history(project: Project, types: tuple[str, ...], today: dt.date, label: str = "") -> list[str]:
    """Each type's goals, newest first, with the days they applied:
    "manuscript: 500 words and 30m a day (since Nov 25)" then
    "            500 words or 30m a day (Nov 19–24)"."""
    lines = []
    for kind in types:
        goals = [g for g in project.goals if g.type == kind]
        if not any(g.set for g in goals):
            continue
        entries = []
        for i, goal in enumerate(goals):
            if i + 1 < len(goals):
                end = goals[i + 1].since - dt.timedelta(days=1)
                if end == goal.since:
                    when = format_day(goal.since, today)
                elif (end.year, end.month) == (goal.since.year, goal.since.month) and end.year == today.year:
                    when = f"{format_day(goal.since, today)}–{end.day}"
                else:
                    when = f"{format_day(goal.since, today)}–{format_day(end, today)}"
            else:
                when = f"since {format_day(goal.since, today)}"
            entries.append(f"{goal.describe()} ({when})")
        name = f"{label}{kind}: "
        lines.append(name + entries[-1])
        lines += [" " * len(name) + e for e in reversed(entries[:-1])]
    return lines


@dataclass
class View:
    first: dt.date  # first day shown
    last: dt.date  # last day shown (today, or the end of a past --year)
    year: int | None  # --year, if given: totals and longest streak are for that year
    today: dt.date
    fit: int  # weeks that fit the terminal


def current_totals(projects_sessions: list[list[Session]], types: tuple[str, ...],
                   until: dt.date) -> dict[str, int]:
    """Words in each type's files as of the last session (up to `until`)
    that recorded a total, added up over projects."""
    totals: dict[str, int] = {}
    for sessions in projects_sessions:
        for kind in types:
            latest = None
            for s in sessions:  # in log order: oldest first
                if s.type == kind and s.total is not None and s.day <= until:
                    latest = s.total
            if latest is not None:
                totals[kind] = totals.get(kind, 0) + latest
    return totals


def show_grid(title: str, sessions: list[Session], met: set[dt.date], short: set[dt.date],
              goals: list[str], view: View, verbose: bool,
              totals: dict[str, int] | None = None) -> None:
    print(BOLD.format(title))
    for row in grid(met, short, view.first, view.last, view.fit):
        print(row)
    if totals:
        print("    " + " · ".join(f"{kind} {plural(n, 'word')}" for kind, n in totals.items()))
    in_view = (lambda d: d.year == view.year) if view.year else (lambda d: True)
    counted = [s for s in sessions if in_view(s.day)]
    current, _ = streaks(met, view.today)
    _, longest = streaks({d for d in met if in_view(d)}, view.today)
    parts = [
        f"{format_time(sum(s.seconds for s in counted))} written",
        plural(sum(s.words for s in counted), "word") + " written",
    ]
    # A past year has no current streak; show its longest instead
    past = view.last < view.today
    parts.append(f"longest streak {plural(longest, 'day')}" if past
                 else f"current streak {plural(current, 'day')}")
    if verbose:
        if not past:
            parts.append(f"longest {plural(longest, 'day')}")
        parts.append(plural(len(counted), "session"))
    print("    " + " · ".join(parts))
    if goals:
        print("    " + DIM.format(f"{MET} goal met  {SHORT} wrote, goal missed"))
        if verbose:
            for line in goals:
                print("    " + DIM.format(line))


def cmd_grid(args) -> int:
    start = Path(args.path).expanduser().resolve()
    logs = find_logs(start)
    if not logs:
        print(f"No {LOG_NAME} found above or below {start}", file=sys.stderr)
        return 1
    types = (args.type,) if args.type else TYPES
    today = dt.date.today()
    width = shutil.get_terminal_size((80, 24)).columns
    fit = max(4, min(53, (width - 4) // 2))

    projects = [read_log(log) for log in logs]
    judged = []
    for p in projects:
        met, short = judge_days(p, types)
        sessions = [s for s in p.sessions if s.type in types]
        judged.append((p, sessions, met, short, goal_history(p, types, today)))

    if args.year:
        if args.year > today.year:
            print(f"{args.year} hasn't started yet", file=sys.stderr)
            return 2
        first = dt.date(args.year, 1, 1)
        last = min(today, dt.date(args.year, 12, 31))
    else:
        # One start for all grids, so --projects grids line up
        all_days = set().union(*(m | s for _, _, m, s, _ in judged))
        first, last = first_day(all_days, today, args.weeks, fit), today
    view = View(first, last, args.year, today, fit)
    suffix = (f" ({args.type})" if args.type else "") + (f" · {args.year}" if args.year else "")

    if args.projects or len(projects) == 1:
        for i, (p, sessions, met, short, goals) in enumerate(judged):
            if i:
                print()
            totals = current_totals([sessions], types, view.last)
            show_grid(p.name + suffix, sessions, met, short, goals, view, args.verbose, totals)
    else:
        # Combined: a day is met if any project met its goals that day
        met = set().union(*(m for _, _, m, _, _ in judged))
        short = set().union(*(s for _, _, _, s, _ in judged)) - met
        sessions = [s for _, ss, _, _, _ in judged for s in ss]
        names = ", ".join(p.name for p in projects)
        # Goals differ per project, so each line says whose they are
        goals = [line for p, *_ in judged for line in goal_history(p, types, today, f"{p.name} ")]
        totals = current_totals([ss for _, ss, *_ in judged], types, view.last)
        show_grid(f"{len(projects)} projects ({names}){suffix}", sessions, met, short,
                  goals, view, args.verbose, totals)
    return 0


# Goals -----------------------------------------------------------------------

def parse_goal(tokens: list[str]) -> tuple[int | None, int | None]:
    """Words and minutes from e.g. ["500w", "1h30m"]; (None, None) for "off"."""
    if [t.lower() for t in tokens] == ["off"]:
        return None, None
    words = minutes = None
    for token in tokens:
        t = token.lower().replace(",", "")
        if m := re.fullmatch(r"(\d+)\s*(w|words?)", t):
            words = int(m.group(1))
        elif m := re.fullmatch(r"(?:(\d+)h)?(?:(\d+)m(?:in(?:utes?)?)?)?", t):
            if not m.group(1) and not m.group(2):
                raise ValueError(token)
            minutes = int(m.group(1) or 0) * 60 + int(m.group(2) or 0)
        else:
            raise ValueError(token)
    if not words and not minutes:
        raise ValueError(" ".join(tokens))
    return words, minutes


def write_goal(log: Path, goal: Goal) -> None:
    """Add the goal to the log's Goals table (made if missing). A goal set
    the same day for the same type replaces that row."""
    lines = log.read_text(encoding="utf-8").splitlines()
    row = "| {} | {:<10} | {:>5} | {:>7} | {:<4} |".format(
        goal.since.isoformat(), goal.type,
        "" if goal.words is None else goal.words,
        "" if goal.minutes is None else goal.minutes,
        goal.need if goal.set else "")
    try:
        heading = lines.index(GOALS_HEADING)
    except ValueError:
        # After the title, before the first day
        at = next((i + 1 for i, l in enumerate(lines) if l.startswith("# ")), 0)
        lines[at:at] = ["", GOALS_HEADING, "", *GOAL_HEADER, row]
    else:
        end = heading + 1
        last_row = None
        while end < len(lines) and not lines[end].startswith("## "):
            if lines[end].startswith("|"):
                last_row = end
                c = cells(lines[end])
                if GOAL_RE.match(lines[end]) and c[0] == goal.since.isoformat() \
                        and normalize_type(c[1]) == goal.type:
                    lines[end] = row
                    break
            end += 1
        else:
            if last_row is None:
                lines[heading + 1:heading + 1] = ["", *GOAL_HEADER, row]
            else:
                lines.insert(last_row + 1, row)
    log.write_text("\n".join(lines) + "\n", encoding="utf-8")


def cmd_goal(args) -> int:
    start = Path(args.C).expanduser().resolve()
    log = find_log_above(start)
    if not log:
        print(f"No {LOG_NAME} in {start} or above (a writing session creates one)", file=sys.stderr)
        return 1
    today = dt.date.today()

    if args.type:
        kind = normalize_type(args.type)
        if not kind:
            print(f"Unknown type {args.type!r}: use manuscript or notes", file=sys.stderr)
            return 2
        if not args.goal:
            project = read_log(log)
            goal = project.goal_for(kind, today)
            print(f"{kind}: {goal.describe() if goal else 'no goal'}")
            return 0
        try:
            words, minutes = parse_goal(args.goal)
        except ValueError as e:
            print(f"Can't read goal {e}: use e.g. 500w, 30m, 1h30m, or off", file=sys.stderr)
            return 2
        write_goal(log, Goal(today, kind, words, minutes, "all" if args.all else "any"))

    # Show the goals and today's progress
    project = read_log(log)
    print(BOLD.format(project.name))
    for kind in TYPES:
        goal = project.goal_for(kind, today)
        todays = [s for s in project.sessions if s.day == today and s.type == kind]
        words, seconds = sum(s.words for s in todays), sum(s.seconds for s in todays)
        line = f"  {kind:<10}  {goal.describe() if goal else 'no goal'}"
        if goal:
            progress = []
            if goal.words is not None:
                progress.append(f"{words:,}/{goal.words:,} words")
            if goal.minutes is not None:
                progress.append(f"{format_time(seconds)}/{format_time(goal.minutes * 60)}")
            done = todays and goal.met(words, seconds)
            line += DIM.format(f"  (since {goal.since:%b %-d})") + "\n" + " " * 14 + \
                "today: " + ", ".join(progress) + ("  ✓ met" if done else "")
        print(line)
    return 0


# Main ------------------------------------------------------------------------

def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        prog="writing-log", description="Writing activity and goals from writing-log.md files.")
    sub = parser.add_subparsers(dest="command")

    g = sub.add_parser("grid", help="activity grid with time, words and streak (default)")
    g.add_argument("path", nargs="?", default=".", help="project or folder of projects")
    g.add_argument("--projects", action="store_true", help="one grid per project")
    kind = g.add_mutually_exclusive_group()
    kind.add_argument("--manuscript", dest="type", action="store_const", const="manuscript",
                      help="only manuscript sessions")
    kind.add_argument("--notes", dest="type", action="store_const", const="notes",
                      help="only notes sessions")
    g.add_argument("-v", "--verbose", action="store_true",
                   help="also show the longest streak, session count and goal history")
    span = g.add_mutually_exclusive_group()
    span.add_argument("--weeks", type=int,
                      help="the last N weeks (default: from the month of the first session, "
                           "up to as many as fit, at most 53); wider spans are split into blocks")
    span.add_argument("--year", type=int,
                      help="that calendar year, with its totals and longest streak")
    g.set_defaults(run=cmd_grid)

    o = sub.add_parser("goal", help="show or set daily goals",
                       description="Show goals and today's progress, or set a daily goal: "
                                   "writing-log goal manuscript 500w 30m [--all]; "
                                   "writing-log goal notes off")
    o.add_argument("type", nargs="?", help="manuscript or notes")
    o.add_argument("goal", nargs="*", help="words (500w) and/or time (30m, 1h, 1h30m), or off")
    o.add_argument("--all", action="store_true", help="need every part of the goal (default: any one)")
    o.add_argument("-C", default=".", metavar="DIR", help="the project at DIR instead of here")
    o.set_defaults(run=cmd_goal)

    # No subcommand means the grid
    if not argv or argv[0] not in ("grid", "goal", "-h", "--help"):
        argv = ["grid", *argv]
    args = parser.parse_args(argv)
    return args.run(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

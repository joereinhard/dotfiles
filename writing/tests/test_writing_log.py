"""Tests for writing-log. Run: python3 -B -m unittest discover -s writing/tests"""

import datetime as dt
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

PACKAGE = Path(__file__).resolve().parent.parent
SCRIPT = PACKAGE / "writing_log.py"

sys.dont_write_bytecode = True  # no __pycache__ in the package
sys.path.insert(0, str(PACKAGE))
import writing_log as wl  # noqa: E402

D = dt.date
HEADER = "| Start | End   | Type       | Words | Time | Total |\n|-------|-------|------------|------:|-----:|------:|"
OLD_HEADER = "| Start | End   | Type       | Words | Time |\n|-------|-------|------------|------:|-----:|"


def write_log(folder: Path, text: str) -> Path:
    log = folder / wl.LOG_NAME
    # Every line of a log starts flush left, so strip the test's indentation
    log.write_text("\n".join(line.strip() for line in text.strip().splitlines()) + "\n", encoding="utf-8")
    return log


def project(goals=(), sessions=()) -> "wl.Project":
    return wl.Project("story", Path("writing-log.md"), list(sessions), sorted(goals, key=lambda g: g.since))


def session(day, kind="manuscript", words=0, minutes=0, total=None) -> "wl.Session":
    return wl.Session(day, kind, words, minutes * 60, total)


def goal(since, kind="manuscript", words=None, minutes=None, need="any") -> "wl.Goal":
    return wl.Goal(since, kind, words, minutes, need)


class TempDir(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()


class ReadLogTest(TempDir):
    def test_sessions_old_and_new_rows(self):
        log = write_log(self.dir, f"""
            # Writing log

            Some notes about the project.

            ## 2026-01-02

            {OLD_HEADER}
            | 09:14 | 10:02 | manuscript |  +412 | 0:41 |

            ## 2026-01-03

            {HEADER}
            | 08:00 | …     | notes      |    -7 | 1:05 | 12,345 |
            """)
        p = wl.read_log(log)
        self.assertEqual(p.name, self.dir.name)
        self.assertEqual([(s.day, s.type, s.words, s.seconds, s.total) for s in p.sessions], [
            (D(2026, 1, 2), "manuscript", 412, 41 * 60, None),
            (D(2026, 1, 3), "notes", -7, 65 * 60, 12345),
        ])

    def test_goals_table(self):
        log = write_log(self.dir, """
            # Writing log

            ## Goals

            | Since      | Type       | Words | Minutes | Need |
            |------------|------------|------:|--------:|------|
            | 2026-01-05 | manuscript |   500 |      30 | all  |
            | 2026-01-01 | notes      |       |      60 | any  |
            | 2026-01-09 | notes      |       |         |      |
            """)
        p = wl.read_log(log)
        self.assertEqual([(g.since, g.type, g.words, g.minutes, g.need) for g in p.goals], [
            (D(2026, 1, 1), "notes", None, 60, "any"),
            (D(2026, 1, 5), "manuscript", 500, 30, "all"),
            (D(2026, 1, 9), "notes", None, None, "any"),
        ])
        self.assertEqual(p.sessions, [])  # goal rows aren't sessions

    def test_goal_in_effect(self):
        p = project([goal(D(2026, 1, 1), words=100), goal(D(2026, 1, 10), words=200),
                     goal(D(2026, 1, 20))])  # cleared
        self.assertIsNone(p.goal_for("manuscript", D(2025, 12, 31)))
        self.assertEqual(p.goal_for("manuscript", D(2026, 1, 9)).words, 100)
        self.assertEqual(p.goal_for("manuscript", D(2026, 1, 10)).words, 200)
        self.assertIsNone(p.goal_for("manuscript", D(2026, 1, 20)))
        self.assertIsNone(p.goal_for("notes", D(2026, 1, 15)))


class JudgeDaysTest(unittest.TestCase):
    def test_no_goals_any_writing_counts(self):
        p = project(sessions=[session(D(2026, 1, 1), words=1), session(D(2026, 1, 2), "notes")])
        met, short = wl.judge_days(p, wl.TYPES)
        self.assertEqual(met, {D(2026, 1, 1), D(2026, 1, 2)})
        self.assertEqual(short, set())

    def test_any_and_all(self):
        day = D(2026, 1, 1)
        for need, words, minutes, expected in [
            ("any", 500, 0, True), ("any", 0, 30, True), ("any", 499, 29, False),
            ("all", 500, 29, False), ("all", 500, 30, True),
        ]:
            p = project([goal(day, words=500, minutes=30, need=need)],
                        [session(day, words=words, minutes=minutes)])
            met, short = wl.judge_days(p, wl.TYPES)
            self.assertEqual(day in met, expected, (need, words, minutes))
            self.assertEqual(day in short, not expected)

    def test_sessions_of_a_day_add_up(self):
        day = D(2026, 1, 1)
        p = project([goal(day, words=500)], [session(day, words=250), session(day, words=260)])
        self.assertIn(day, wl.judge_days(p, wl.TYPES)[0])

    def test_only_types_with_a_goal_count(self):
        day = D(2026, 1, 1)
        p = project([goal(day, words=100)], [session(day, "notes", words=900)])
        met, short = wl.judge_days(p, wl.TYPES)
        self.assertEqual((met, short), (set(), {day}))
        # Judging notes alone: no notes goal, so any notes writing counts
        self.assertEqual(wl.judge_days(p, ("notes",))[0], {day})

    def test_days_keep_the_goal_in_effect_then(self):
        p = project(
            [goal(D(2026, 1, 1), words=100), goal(D(2026, 1, 3), words=1000)],
            [session(D(2026, 1, 2), words=150), session(D(2026, 1, 3), words=150)])
        met, short = wl.judge_days(p, wl.TYPES)
        self.assertEqual((met, short), ({D(2026, 1, 2)}, {D(2026, 1, 3)}))


class StreaksTest(unittest.TestCase):
    def test_across_new_year(self):
        met = {D(2025, 12, 30), D(2025, 12, 31), D(2026, 1, 1), D(2026, 1, 2)}
        self.assertEqual(wl.streaks(met, D(2026, 1, 2)), (4, 4))

    def test_today_not_yet_written_keeps_the_streak(self):
        met = {D(2026, 3, 1), D(2026, 3, 2)}
        self.assertEqual(wl.streaks(met, D(2026, 3, 3)), (2, 2))
        self.assertEqual(wl.streaks(met, D(2026, 3, 4)), (0, 2))

    def test_longest(self):
        met = {D(2026, 1, d) for d in (1, 2, 3, 7, 8)}
        self.assertEqual(wl.streaks(met, D(2026, 1, 8)), (2, 3))


class TotalsTest(unittest.TestCase):
    def test_latest_total_per_type_and_project(self):
        a = [session(D(2026, 1, 1), total=100), session(D(2026, 1, 2), total=None),
             session(D(2026, 1, 3), total=80), session(D(2026, 1, 3), "notes", total=5)]
        b = [session(D(2026, 1, 1), total=1000)]
        self.assertEqual(wl.current_totals([a, b], wl.TYPES, D(2026, 1, 9)),
                         {"manuscript": 1080, "notes": 5})
        self.assertEqual(wl.current_totals([a], ("manuscript",), D(2026, 1, 2)), {"manuscript": 100})
        self.assertEqual(wl.current_totals([[session(D(2026, 1, 1))]], wl.TYPES, D(2026, 1, 9)), {})


class GoalTextTest(unittest.TestCase):
    def test_parse_goal(self):
        self.assertEqual(wl.parse_goal(["500w"]), (500, None))
        self.assertEqual(wl.parse_goal(["1,000words", "1h30m"]), (1000, 90))
        self.assertEqual(wl.parse_goal(["45m"]), (None, 45))
        self.assertEqual(wl.parse_goal(["2h"]), (None, 120))
        self.assertEqual(wl.parse_goal(["off"]), (None, None))
        for bad in (["50x"], ["0w"], ["w"], []):
            with self.assertRaises(ValueError, msg=bad):
                wl.parse_goal(bad)

    def test_describe(self):
        self.assertEqual(goal(D(2026, 1, 1), words=500, minutes=30).describe(), "500 words or 30m a day")
        self.assertEqual(goal(D(2026, 1, 1), words=1, minutes=90, need="all").describe(),
                         "1 word and 1h 30m a day")
        self.assertEqual(goal(D(2026, 1, 1)).describe(), "no goal")

    def test_history_ranges(self):
        p = project([goal(D(2025, 12, 20), "notes", 100), goal(D(2026, 1, 10), "notes", 200),
                     goal(D(2026, 1, 11), "notes", 300), goal(D(2026, 3, 5), "notes"),
                     goal(D(2026, 3, 5), words=50)])
        self.assertEqual(wl.goal_history(p, wl.TYPES, D(2026, 11, 28)), [
            "manuscript: 50 words a day (since Mar 5)",
            "notes: no goal (since Mar 5)",
            "       300 words a day (Jan 11–Mar 4)",
            "       200 words a day (Jan 10)",
            "       100 words a day (Dec 20, 2025–Jan 9)",
        ])
        same_month = project([goal(D(2026, 11, 19), words=1), goal(D(2026, 11, 25), words=2)])
        self.assertEqual(wl.goal_history(same_month, wl.TYPES, D(2026, 11, 28))[1],
                         "            1 word a day (Nov 19–24)")


class WriteGoalTest(TempDir):
    def test_add_replace_append(self):
        log = write_log(self.dir, f"""
            # Writing log

            ## 2026-01-01

            {HEADER}
            | 09:00 | 10:00 | manuscript |   +10 | 1:00 | 10 |
            """)
        wl.write_goal(log, goal(D(2026, 1, 2), words=500))
        wl.write_goal(log, goal(D(2026, 1, 2), words=600, minutes=30, need="all"))  # same day: replaces
        wl.write_goal(log, goal(D(2026, 1, 3), "notes"))  # later: appended
        text = log.read_text()
        self.assertEqual(text.count("| 2026-01-02 |"), 1)
        p = wl.read_log(log)
        self.assertEqual([(g.since, g.type, g.words, g.minutes, g.need) for g in p.goals], [
            (D(2026, 1, 2), "manuscript", 600, 30, "all"),
            (D(2026, 1, 3), "notes", None, None, "any"),
        ])
        # Goals sit between the title and the first day; the session is untouched
        self.assertLess(text.index("## Goals"), text.index("## 2026-01-01"))
        self.assertEqual(len(p.sessions), 1)


class GridTest(unittest.TestCase):
    @staticmethod
    def plain(rows):
        return [re.sub(r"\x1b\[[0-9;]*m", "", r) for r in rows]

    def test_wide_spans_split_into_blocks(self):
        rows = self.plain(wl.grid(set(), set(), D(2025, 1, 1), D(2025, 12, 31), fit=20))
        self.assertTrue(all(len(r) <= 4 + 2 * 20 for r in rows))
        self.assertEqual(sum(r.startswith("Mon") for r in rows), 3)  # 53 weeks / 20

    def test_january_shows_its_year_when_crossing(self):
        rows = self.plain(wl.grid(set(), set(), D(2025, 11, 3), D(2026, 2, 1), fit=53))
        self.assertIn("Jan '26", rows[0])
        rows = self.plain(wl.grid(set(), set(), D(2026, 1, 1), D(2026, 3, 1), fit=53))
        self.assertNotIn("'", rows[0])

    def test_cells(self):
        rows = self.plain(wl.grid({D(2026, 1, 5)}, {D(2026, 1, 6)}, D(2026, 1, 5), D(2026, 1, 7), fit=10))
        self.assertEqual([r[4:] for r in rows[1:4]], ["■", "▪", "·"])  # Mon met, Tue short, Wed empty
        self.assertEqual(rows[4][4:], "")  # after the last day: blank


class CommandTest(TempDir):
    def run_cli(self, *args, cwd=None):
        env = dict(os.environ, NO_COLOR="1", COLUMNS="80")
        return subprocess.run([sys.executable, str(SCRIPT), *args], cwd=cwd or self.dir,
                              capture_output=True, text=True, env=env)

    def test_grid_and_goal(self):
        today = dt.date.today()
        (self.dir / "story").mkdir()
        write_log(self.dir / "story", f"""
            # Writing log

            ## {today}

            {HEADER}
            | 09:00 | 09:45 | manuscript |  +600 | 0:45 | 1,200 |
            """)
        out = self.run_cli(cwd=self.dir / "story")
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("manuscript 1,200 words", out.stdout)
        self.assertIn("45m written · 600 words written · current streak 1 day", out.stdout)

        out = self.run_cli("goal", "manuscript", "500w", cwd=self.dir / "story")
        self.assertIn("today: 600/500 words  ✓ met", out.stdout)
        # From the parent folder: the project is found below
        self.assertIn("goal met", self.run_cli().stdout)
        self.assertEqual(self.run_cli("--notes", "--manuscript").returncode, 2)

    def test_command_link(self):
        # Stow links .local/bin/writing-log, which must point at the script
        link = PACKAGE / ".local" / "bin" / "writing-log"
        self.assertTrue(link.is_symlink())
        self.assertEqual(link.resolve(), SCRIPT)
        self.assertTrue(os.access(SCRIPT, os.X_OK))

    def test_no_log(self):
        out = self.run_cli()
        self.assertEqual(out.returncode, 1)
        self.assertIn("No writing-log.md", out.stderr)


if __name__ == "__main__":
    unittest.main()

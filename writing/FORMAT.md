# writing-log.md format

Each writing project has one `writing-log.md` at its top folder. Neovim's
writing plugin (`nvim/lua/writing`) writes it; `writing-log` reads it and
writes its Goals table. It's plain markdown, so it can also be read and
edited by hand.

```markdown
# Writing log

## Goals

| Since      | Type       | Words | Minutes | Need |
|------------|------------|------:|--------:|------|
| 2026-11-19 | manuscript |   500 |      30 | any  |
| 2026-11-25 | manuscript |   500 |      30 | all  |
| 2026-11-26 | notes      |       |      60 | any  |

## 2026-11-27

| Start | End   | Type       | Words | Time | Total |
|-------|-------|------------|------:|-----:|------:|
| 09:14 | 10:02 | manuscript |  +412 | 0:41 | 12,345 |
| 14:30 | …     | notes      |   +35 | 0:05 |  3,210 |
```

## Days and sessions

- A day is a `## YYYY-MM-DD` heading (exactly that), oldest first. New days
  are added at the end of the file.
- Under it, a table with one row per session. A row is any line starting
  with `| HH:MM |`. Rows are in start order.
- Columns:
  - **Start**, **End**: `HH:MM`, local time. End is `…` while the session
    runs (the row is rewritten every minute) and after a crash.
  - **Type**: `manuscript` (prose files) or `notes` (other markdown).
  - **Words**: net words written in the session, signed (`+412`, `-7`).
  - **Time**: active writing time, `H:MM`, rounded down to the minute.
  - **Total**: words in all the project's files of that type at the time of
    the row's last update; may contain `,` separators. Missing in rows from
    before the column existed (5 columns), which readers must accept.
- A session belongs to the day it started on.

## Goals

- An optional `## Goals` section, by convention right after the title.
- One row per change, a line starting with `| YYYY-MM-DD |`. Each row
  applies from its **Since** date until the next row of the same **Type**.
  Setting a goal twice on the same day replaces that day's row.
- **Words** and **Minutes**: the daily target; empty means not part of the
  goal. Both empty means no goal from that date on.
- **Need**: `any` (either target meets the day) or `all` (every target set).
- A day meets the goals if, for some type with a goal that day, that type's
  sessions together reach it. With no goal for any type, every day with a
  session counts. Only days meeting the goals count toward streaks.

## Word counting

What counts as a word (both for **Words** and **Total**): any run of
non-space characters containing a letter, digit or non-ASCII character,
outside the YAML front matter and HTML comments (`<!-- ... -->`). So `#`,
`-` and `***` don't count. The log itself is never counted.

Anything else in the file (other headings, text, tables) is ignored by
readers and left alone by writers.

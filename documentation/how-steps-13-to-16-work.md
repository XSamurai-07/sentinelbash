# Steps 13 to 16 in simple words

Read this before the presentation. You should be able to say each answer in your own words.

## Step 13: reports (`scripts/report.sh`)

- `report.sh daily` describes yesterday. `report.sh weekly` describes the last 7 full days.
- It asks the database for logins, alerts and actions, and `mariadb -H` writes the answers as HTML tables.
- It writes to a `.part` file first, then renames it. Nobody can open a half-finished report.
- The website opens a report only if its name has the exact form `daily-2026-12-27`.

**Question: why is a report synchronous?** Each part waits for the one before: read, count, write, rename.

## Step 14: backup (`scripts/backup.sh`, `scripts/restore_test.sh`)

- `mariadb-dump` writes the whole database as text, `gzip` makes it small, `gzip -t` checks the file.
- Backups older than about a week are deleted. The 30-second readings are deleted after 30 days.
  Logins, alerts and history are never deleted.
- The restore test loads the backup into another database and compares the numbers.

**Question: why test the restore?** A backup that was never restored may not work when you need it.

## Step 15: automatic start (`services/`)

systemd is the part of Ubuntu that starts programs. A `.service` file says what to run. A `.timer` file says when.

| Job | When |
|---|---|
| Receiver | Always. Starts again after a crash |
| Monitor | Every 30 seconds |
| Daily report | 00:05 UTC |
| Backup | 02:00 UTC |
| Weekly report | Monday 00:10 UTC |

`Persistent=true` means that a job missed while Ubuntu was off runs after the next start.

**Question: what if a cycle is still running when the next one starts?** `flock` keeps a lock. The second one stops.

## Step 16: tests (`tests/run_tests.sh`)

19 tests check the limits (300 seconds gives an alert, 301 does not), duplicates, bad messages, the
login, the forms, the locks and every link.

**Question: asynchronous or synchronization?**
Asynchronous: the five workers run at the same time (`&` and `wait`).
Synchronization: shared work is protected, by `flock` for files and by transactions in the database.

**Question: what are the limits of the project?**
The website uses HTTP, so it must stay on the private network. If MariaDB stops, alerts cannot be saved,
so SentinelBash cannot report that MariaDB itself has stopped.

# SentinelBash: test results

Date: 31 December 2026. Machine: the Ubuntu 26.04 virtual machine. Run them again with:

    sudo /opt/sentinelbash/tests/run_tests.sh

The tests use invented data in temporary databases. The real alerts are not changed.

## Result: all 19 tests passed

```text
SentinelBash tests, 2026-12-31 14:51:02 UTC, mo, Bash 5.3.9

PASS  T01  Files
      expected: failed=5 then failed=4
      real:     failed=5 then failed=4
PASS  T02  Login event
      expected: new=1, new alerts 0
      real:     new=1, new alerts 0
PASS  T03  Limit
      expected: 258s=1 300s=1 301s=0
      real:     258s=1 300s=1 301s=0
PASS  T04  Duplicates
      expected: new=0, records 5, alerts 1
      real:     new=0, records 5, alerts 1
PASS  T05  Policy
      expected: 0.0.0.0:8080
      real:     0.0.0.0:8080
PASS  T06  System
      expected: 88%=12 88%=12 96%=14 96%=14 74%=14, last reading 74
      real:     88%=12 88%=12 96%=14 96%=14 74%=14, last reading 74
PASS  T07  Service
      expected: alerts 1, page stopped 1, then stopped 0
      real:     alerts 1, page stopped 1, then stopped 0
PASS  T08  Forms
      expected: acknowledged, history 1
      real:     acknowledged, history 1
PASS  T09  Export
      expected: CSV 3, page 3 incidents 1 open · 0 acknowledged · 2 resolved, other days 0
      real:     CSV 3, page 3 incidents 1 open · 0 acknowledged · 2 resolved, other days 0
PASS  T10  Socket
      expected: logged yes, saved 1
      real:     logged yes, saved 1
PASS  T11  Receiver off
      expected: error 1, saved 0, after retry 1
      real:     error 1, saved 0, after retry 1
PASS  T12  Bad input
      expected: rejected 4, form 400, new alerts 0
      real:     rejected 4, form 400, new alerts 0
PASS  T13  Parallel
      expected: ok 3, failed 2, exit 1, overlap yes
      real:     ok 3, failed 2, exit 1, overlap yes
PASS  T14  File lock
      expected: 100 lines, 100 different, second cycle: Already running
      real:     100 lines, 100 different, second cycle: Already running
PASS  T15  Same moment
      expected: resolved, history 2
      real:     resolved, history 2
PASS  T16  Access
      expected: no token 400, wrong token 403, status open, history 0, open pages 0
      real:     no token 400, wrong token 403, status open, history 0, open pages 0
PASS  T18  Reports
      expected: daily Failed 8 Successful 1, weekly Failed 8 Successful 1, empty day -, other file 400
      real:     daily Failed 8 Successful 1, weekly Failed 8 Successful 1, empty day -, other file 400
PASS  T19  Interface
      expected: broken 0, menu same, page errors 0
      real:     broken 0, menu same, page errors 0

passed=18 failed=0   (T17, restart and restore, is done by hand)
```

In T06, `12` means one medium alert and `14` means one critical alert.

## T17: restart and restore (done by hand)

- Ubuntu was restarted. Apache, MariaDB, SSH, the receiver and the monitor started without help.
- One receiver was listening on 127.0.0.1:9090. All four timers were listed. The restart opened no new alert.
- A new backup was restored into a separate test database:

```text
authentication_logs  live=63 restored=63 same
security_alerts      live=8 restored=8 same
alert_events         live=25 restored=25 same
audit_logs           live=6 restored=6 same
Restore test passed
```

## Other measurements

| What | Result |
|---|---|
| Five workers at the same time (two runs) | 1270 ms and 1201 ms |
| Five workers one after another (two runs) | 1362 ms and 1304 ms |
| Receiver stopped by force (`kill -9`) | A new one was working within 5 seconds |
| Second receiver started by hand | Refused: "A receiver is already using port 9090" |

The time saved is small because `system_monitor.sh` waits one second to measure the CPU, and the others are fast.

## First run and corrections

The first run had 15 passes and 3 failures (T01, T18, T19). The mistakes were in the test program:
a wrong folder, an extra space, and a wrongly read `&` in a link. After the correction, all passed.
During the early runs, the real monitor noticed two test ports and opened alerts #108 and #109.
The test program now pauses the monitor while it works.

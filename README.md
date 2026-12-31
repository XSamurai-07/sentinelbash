# SentinelBash

A Linux security monitor written in Bash. It watches one Ubuntu machine, opens an alert when something breaks a rule, and shows everything on a website.

All the program logic is Bash. The website is plain HTML, with no CSS and no JavaScript, and Apache creates the pages by running Bash scripts (CGI). It is a homework project for the first-year Operating Systems course at Politehnica Bucharest.

![The overview page with live values](documentation/pictures/step12-overview-live-values.png)

The full report, with every command explained, is in [SentinelBash-documentation.pdf](documentation/SentinelBash-documentation.pdf).

## The idea

Someone tries many passwords on your server. Ubuntu writes each failed login in its log, but nobody reads the log. SentinelBash reads it every 30 seconds. After 5 failures from one address in 300 seconds, it opens an alert with the evidence. A person then checks the alert on the website and closes it.

A real test: 15 wrong SSH passwords, typed on another computer, became one alert, not 15.

![The evidence of a real alert](documentation/pictures/step12-real-alert-evidence.png)

## How it works

```mermaid
flowchart TD
  T[Timer, every 30 s] --> M[main.sh]
  M --> A[SSH logins]
  M --> P[Open ports]
  M --> N[Connections]
  M --> S[CPU, memory, disk]
  M --> V[Services]
  A & P & N & S & V --> D[(MariaDB)]
  D --> R[alert_manager.sh: the rules]
  R --> Q[alert_sender.sh: queue on disk]
  Q -->|TCP 127.0.0.1:9090| C[alert_receiver.sh]
  C --> D
  D <--> W[Apache and Bash CGI]
  W <--> B[Browser]
```

1. `main.sh` starts five workers at the same time. Each one reads one part of the system.
2. When all five have finished, `alert_manager.sh` compares the new data with the rules.
3. A new alert is sent through a TCP socket to a receiver. The receiver checks it and saves it once.
4. For each page, Apache runs a Bash script that reads the database and prints HTML.
5. The operator acknowledges and resolves the alert. Each change is saved in the history.

## The rules

| Rule | Opens an alert when |
|---|---|
| SSH-01 | One address has 5 failed logins in 300 seconds |
| NET-01 | A program listens on a port that is not approved |
| SYS-01 | The disk is more than 85% full (critical above 95%) |
| RES-01 | CPU or memory use is above 90% for 3 checks in a row |
| SVC-01 | A service that was running has stopped |

The limits and the approved ports are text files in `config/`.

## Operating system ideas used

| Idea | Where |
|---|---|
| Processes and asynchronous work | Five workers started with `&` and collected with `wait` |
| Synchronization | `flock` allows one cycle at a time. Database transactions protect changes |
| Sockets | Alerts travel through TCP on 127.0.0.1:9090 |
| Users and permissions | The monitor and the website use two accounts without administrator rights |
| Services and timers | systemd starts everything after a restart |

![Five workers running at the same time](documentation/pictures/step12-five-workers-real-data.png)

## Other features

- Login with a hashed password (bcrypt), a 30-minute session and protected forms
- Replay of an attack, one attempt at a time
- Daily and weekly reports, and a CSV export
- Daily backup, and a test that restores it into a separate database
- 19 tests, all passed. See [test-results.md](documentation/test-results.md)

![Replay of a real alert](documentation/pictures/step16-replay-page.png)

## Tested with

Ubuntu 26.04.1 LTS (arm64, clock in UTC), Bash 5.3, Apache 2.4.66, MariaDB 11.8.6, OpenBSD Netcat 1.234, OpenSSL 3.5.5, ShellCheck 0.11.0.

These steps were done one by one during the project. The complete list has not yet been repeated on a second, empty machine.

## Folders

| Folder | Content |
|---|---|
| `config/` | Limits, approved ports, services and the Apache site |
| `scripts/` | Workers, rules, reports, backup and shared functions |
| `sockets/` | Alert sender and receiver |
| `database/` | Tables, database accounts and sample data |
| `web/`, `cgi-bin/` | Login page, and the scripts that create the other pages |
| `services/` | systemd services and timers |
| `tests/` | Invented logins and the test program |
| `documentation/` | Full report (PDF), presentation script, pictures, test results and explanations |
| `prototype/` | First design of the interface, with invented data. It works offline |

## Install

Run these commands in Ubuntu, inside the project folder.

**1. Packages**

```bash
sudo apt install apache2 mariadb-server netcat-openbsd openssl rsync openssh-server shellcheck
```

**2. Account, folders and permissions**

```bash
sudo adduser --system --group --home /var/lib/sentinelbash sentinel
sudo usermod -aG systemd-journal sentinel
sudo install -d -o root -g root -m 755 /opt/sentinelbash
sudo install -d -o root -g root -m 755 /etc/sentinelbash
sudo install -d -o sentinel -g sentinel -m 755 /var/lib/sentinelbash
sudo install -d -o sentinel -g www-data -m 2750 /var/lib/sentinelbash/reports
sudo install -d -o www-data -g www-data -m 700 /var/lib/sentinelbash/sessions
sudo rsync -a --delete --exclude .git --chown=root:root ./ /opt/sentinelbash/
```

**3. Database**

Load `sample.sql` one time. It also creates the record of the server, which the monitor needs.

```bash
sudo mariadb < database/schema.sql
sudo mariadb < database/users.sql
sudo mariadb < database/sample.sql
```

**4. Website**

The site accepts only `127.0.0.1` and `192.168.64.0/24`. If your network is different, change it in `config/sentinelbash.conf` first. `htpasswd` asks for the password of the website user.

```bash
sudo cp /opt/sentinelbash/config/sentinelbash.conf /etc/apache2/sites-available/
sudo a2enmod cgi
sudo a2ensite sentinelbash
sudo a2dissite 000-default
sudo htpasswd -cB /etc/sentinelbash/users operator
sudo chown root:www-data /etc/sentinelbash/users
sudo chmod 640 /etc/sentinelbash/users
sudo apache2ctl configtest
sudo systemctl restart apache2
```

**5. Start**

```bash
sudo cp /opt/sentinelbash/services/sentinel-* /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now sentinel-receiver.service sentinel-monitor.timer sentinel-backup.timer sentinel-report-daily.timer sentinel-report-weekly.timer
```

Open `http://ADDRESS_OF_UBUNTU/login.html` and log in as `operator`. To see the address, run `ip -brief -4 addr`.

## Check

```bash
systemctl is-active apache2 mariadb sentinel-receiver.service sentinel-monitor.timer
journalctl -u sentinel-monitor.service -n 15 --no-pager
sudo /opt/sentinelbash/tests/run_tests.sh
```

The tests use temporary databases and stop the monitor for a few seconds. The results are in `documentation/test-results.md`.

## Backup and restore test

```bash
sudo /opt/sentinelbash/scripts/backup.sh
sudo ls -l /var/backups/sentinelbash
sudo /opt/sentinelbash/scripts/restore_test.sh BACKUP_FILE
```

The restore test uses a separate database. It does not change the real data.

## Stop

```bash
sudo systemctl disable --now sentinel-monitor.timer sentinel-backup.timer sentinel-report-daily.timer sentinel-report-weekly.timer sentinel-receiver.service
```

To turn off the whole machine: `sudo poweroff`.

## Limits

- HTTP only, without encryption. Use it only on a private network.
- The login page does not limit wrong passwords.
- If MariaDB stops, new alerts cannot be saved.
- It watches one machine, and it does not block attackers.

## Sample data and real data

The alerts #102, #103 and #104 are invented examples from `sample.sql`. In the pictures, #105 comes from an invented login file, and #106 and #107 come from the real machine. The `prototype/` folder uses only invented data.

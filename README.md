# SentinelBash

A Linux security monitor written in Bash. It watches one Ubuntu machine, opens an alert when something breaks a rule, and shows everything on a plain HTML website through Apache CGI.

Homework project for the Operating Systems course.

## What it does

- Every 30 seconds, five workers read the SSH logins, the open ports, the network connections, the CPU, memory and disk use, and the services.
- Five rules check the results. Example: 5 failed SSH logins from one address in 300 seconds.
- Each alert goes through a local TCP socket to a receiver, which saves it in MariaDB.
- On the website, the operator reads the evidence, then acknowledges and resolves the alert. Each change is saved in the history.
- It also makes daily and weekly reports, a CSV export and a daily backup.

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
| `documentation/` | Test results and explanations |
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

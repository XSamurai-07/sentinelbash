# SentinelBash: evidence list

Screenshots of each part that works, in order. They will be used in the final documentation.
The pictures stay on the Mac and are not saved in Git.

| Step | What it proves | Picture | Hide before sharing |
|---|---|---|---|
| 3 | Ubuntu was updated | step03-ubuntu-updated-2026-12-30.webp | - |
| 3 | The SSH server was installed | step03-ssh-installed-2026-12-30.webp | - |
| 3 | The Mac connects to Ubuntu through SSH | step03-ssh-connected-2026-12-30.webp | People in the background: crop to the window |
| 3 | Baseline: Ubuntu version, memory and disk before building | step03-baseline-2026-12-30.png | Machine ID and Boot ID |
| 3 | Port 22 (SSH) answers; tested from inside Ubuntu | step03-port22-open-2026-12-30.webp | - |
| 3 | Network route, name lookup and listening ports | step03-network-check-2026-12-30.webp | - |
| 4 | The project was copied from the Mac to Ubuntu | step04-project-copied-2026-12-30.webp | - |
| 5 | Web folder and databases before the project was installed | step05-before-install-2026-12-31.webp | - |
| 5 | Tools installed, three services active, warm-up gives failed=5 | step05-tools-and-warmup-2026-12-31.webp | - |
| 5 | The Mac's browser reaches Apache on Ubuntu | step05-apache-page-2026-12-31.webp | Browser tabs at the top: crop |
| 5 | The script reacts to the data: failed=5, then failed=4 after one record changes | step05-warmup-5-then-4-2026-12-31.webp | - |
| 6 | Commands that created the account and folders and installed the project | step06-accounts-folders-commands-2026-12-31.webp | - |
| 6 | The account, owners and permissions are correct | step06-permissions-check-2026-12-31.webp | - |
| 7 | The tables, database users and sample data were loaded without errors | step07-database-loaded-2026-12-31.webp | - |
| 7 | 9 tables exist, 2 alerts open and 1 resolved, and the website account cannot delete alerts | step07-database-check-2026-12-31.webp | - |
| 8 | CGI is on, the settings are valid and the Bash page answers 200 OK | step08-apache-cgi-setup-2026-12-31.webp | - |
| 8 | The Mac's browser shows a page made by a Bash script | step08-cgi-works-browser-2026-12-31.webp | Browser tabs at the top: crop |
| 9 | The website user exists, and Apache can read the password file but not change it | step09-user-and-permissions-2026-12-31.webp | - |
| 9 | The login page opens in the Mac's browser | step09-login-page-2026-12-31.webp | Browser tabs at the top: crop |
| 9 | After the correct login, the SentinelBash overview opens | step09-overview-after-login-2026-12-31.webp | - |
| 9 | Login works, and the Host health bars show the right lengths after the fix | step09-overview-bars-fixed-2026-12-31.webp | - |
| 10 | The files were copied to Ubuntu and committed in Git | step10-git-and-copy-2026-12-31.webp | - |
| 10 | 4 failures give no alert, 5 create alert #105 through the socket, and a bad message is rejected | step10-first-automatic-alert-2026-12-31.webp | Crop to the two small windows |
| 11 | The overview shows alert #105 from the database, created by our own scripts (health and ports are still sample values) | `step11-overview-real-alert-2026-12-31.webp` | Browser tabs at the top |
| 11 | Alert #105 was acknowledged, then resolved; History has one row for each action | `step11-history-review-2026-12-31.webp` | Browser tabs at the top |
| 12 | Five workers run at the same time on the real Ubuntu, and a real unapproved port (9843) opens an alert | step12-five-workers-real-data-2026-12-31.png | - |
| 12 | The unknown port 9843 was identified (spice-webdavd, UTM shared folder); 3 failed logins are saved but give no alert, because the limit is 5 | step12-three-failures-no-alert-2026-12-31.png | - |
| 12 | Real wrong passwords from the Mac (15 failures) create one real alert, and port 9843 is now approved (unapproved=0) | step12-real-ssh-alert-2026-12-31.webp | - |
| 12 | The overview shows live values from Ubuntu: CPU, memory, disk, ports, logins and the current date | step12-overview-live-values-2026-12-31.webp | Browser tabs at the top: crop |
| 12 | Alert #107 lists its evidence, 15 real failed logins as fakeuser, and was resolved | step12-real-alert-evidence-2026-12-31.webp | Browser tabs at the top: crop |
| 12 | The System page shows live resources, the state of each service, and the last run of the five workers | step12-system-page-live-2026-12-31.webp | Browser tabs at the top: crop |
| 13 | The Reports page lists the saved daily and weekly reports (made on the Mac from the real page output of Ubuntu, not a screenshot) | step13-reports-page-2026-12-31.png | - |
| 13 | The weekly report (made on the Mac from the real page output of Ubuntu, not a screenshot) | step13-weekly-report-2026-12-31.png | - |
| 15 | The Network page with approved ports (made on the Mac from the real page output of Ubuntu, not a screenshot) | step15-network-page-2026-12-31.png | - |
| 15 | The System page with 4 of 4 services running (made on the Mac from the real page output of Ubuntu, not a screenshot) | step15-system-page-2026-12-31.png | - |
| 16 | The replay of the real alert #107 (made on the Mac from the real page output of Ubuntu, not a screenshot) | step16-replay-page-2026-12-31.png | - |

## Results without a picture

- Step 4: first Git commit `84d639c`, "Create project structure", 457 files.
- Steps 13 to 16: see `test-results.md` (19 tests passed, restart, restore, timing).

## Problems solved

- Step 9, "403 Forbidden" (step09-problem-403-diagnosis-2026-12-31.webp): `rsync` was run inside Ubuntu instead of on the Mac, so the project folder received the closed permissions of the home folder (`drwxr-x---`). Apache's error log and `namei -l` showed the cause. A clean copy from the Mac fixed it.
- Step 9, health bars all the same length in Safari: the empty table cell had no width. `scripts/make_ui.sh` now adds it.
- Step 9, login refused in Safari although the password was right in Ubuntu: solved after setting the password again from the Mac. The login script now writes a refusal message to Apache's error log, never the password.

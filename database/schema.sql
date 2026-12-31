CREATE DATABASE IF NOT EXISTS sentinelbash CHARACTER SET utf8mb4;
USE sentinelbash;

CREATE TABLE IF NOT EXISTS servers (
  server_id  INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  hostname   VARCHAR(64) NOT NULL UNIQUE,
  private_ip VARCHAR(45) NOT NULL
);
CREATE TABLE IF NOT EXISTS authentication_logs (
  event_id   BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  server_id  INT UNSIGNED NOT NULL,
  source_key VARCHAR(191) NOT NULL,
  time_utc   DATETIME NOT NULL,
  peer_ip    VARCHAR(45) NOT NULL,
  account    VARCHAR(64) NOT NULL,
  result     ENUM('PASS','FAIL') NOT NULL,
  UNIQUE KEY one_event (server_id, source_key),
  INDEX by_source_time (server_id, peer_ip, time_utc),
  FOREIGN KEY (server_id) REFERENCES servers(server_id)
);
CREATE TABLE IF NOT EXISTS network_connections (
  server_id       INT UNSIGNED NOT NULL,
  sample_utc      DATETIME NOT NULL,
  local_endpoint  VARCHAR(80) NOT NULL,
  peer_endpoint   VARCHAR(80) NOT NULL,
  state           VARCHAR(16) NOT NULL,
  INDEX by_time (server_id, sample_utc),
  FOREIGN KEY (server_id) REFERENCES servers(server_id)
);
CREATE TABLE IF NOT EXISTS listening_ports (
  server_id    INT UNSIGNED NOT NULL,
  sample_utc   DATETIME NOT NULL,
  protocol     VARCHAR(8) NOT NULL,
  address      VARCHAR(64) NOT NULL,
  port         SMALLINT UNSIGNED NOT NULL,
  policy_match BOOLEAN NOT NULL,
  INDEX by_time (server_id, sample_utc),
  FOREIGN KEY (server_id) REFERENCES servers(server_id)
);
CREATE TABLE IF NOT EXISTS system_metrics (
  server_id  INT UNSIGNED NOT NULL,
  sample_utc DATETIME NOT NULL,
  cpu_pct    TINYINT UNSIGNED,
  ram_pct    TINYINT UNSIGNED,
  disk_pct   TINYINT UNSIGNED,
  uptime_s   BIGINT UNSIGNED,
  PRIMARY KEY (server_id, sample_utc),
  FOREIGN KEY (server_id) REFERENCES servers(server_id)
);
CREATE TABLE IF NOT EXISTS service_status (
  server_id        INT UNSIGNED NOT NULL,
  sample_utc       DATETIME NOT NULL,
  unit_name        VARCHAR(64) NOT NULL,
  state            VARCHAR(16) NOT NULL,
  collector_status VARCHAR(16) NOT NULL,
  INDEX by_time (server_id, sample_utc),
  FOREIGN KEY (server_id) REFERENCES servers(server_id)
);
CREATE TABLE IF NOT EXISTS security_alerts (
  alert_id       BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  server_id      INT UNSIGNED NOT NULL,
  message_id     VARCHAR(64) NOT NULL UNIQUE,
  rule_id        VARCHAR(16) NOT NULL,
  subject        VARCHAR(100) NOT NULL,
  opened_utc     DATETIME NOT NULL,
  severity       ENUM('low','medium','high','critical') NOT NULL,
  status         ENUM('open','acknowledged','resolved') NOT NULL DEFAULT 'open',
  policy_version VARCHAR(32) NOT NULL,
  FOREIGN KEY (server_id) REFERENCES servers(server_id)
);
CREATE TABLE IF NOT EXISTS alert_events (
  alert_id BIGINT UNSIGNED NOT NULL,
  event_id BIGINT UNSIGNED NOT NULL,
  PRIMARY KEY (alert_id, event_id),
  FOREIGN KEY (alert_id) REFERENCES security_alerts(alert_id),
  FOREIGN KEY (event_id) REFERENCES authentication_logs(event_id)
);
CREATE TABLE IF NOT EXISTS audit_logs (
  action_id   BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  alert_id    BIGINT UNSIGNED NOT NULL,
  actor       VARCHAR(32) NOT NULL,
  changed_utc DATETIME NOT NULL,
  old_status  VARCHAR(16) NOT NULL,
  new_status  VARCHAR(16) NOT NULL,
  FOREIGN KEY (alert_id) REFERENCES security_alerts(alert_id)
);

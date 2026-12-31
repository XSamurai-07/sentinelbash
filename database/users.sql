CREATE USER IF NOT EXISTS 'sentinel'@'localhost' IDENTIFIED VIA unix_socket;
GRANT SELECT, INSERT, UPDATE ON sentinelbash.* TO 'sentinel'@'localhost';

CREATE USER IF NOT EXISTS 'www-data'@'localhost' IDENTIFIED VIA unix_socket;
GRANT SELECT ON sentinelbash.* TO 'www-data'@'localhost';
GRANT UPDATE (status) ON sentinelbash.security_alerts TO 'www-data'@'localhost';
GRANT INSERT ON sentinelbash.audit_logs TO 'www-data'@'localhost';

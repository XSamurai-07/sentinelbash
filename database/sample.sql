USE sentinelbash;
START TRANSACTION;
INSERT INTO servers (server_id, hostname, private_ip)
  VALUES (1, 'ubuntu-lab', '192.168.1.100');
INSERT INTO authentication_logs
  (event_id, server_id, source_key, time_utc, peer_ip, account, result) VALUES
  (1, 1, 'demo-1', '2026-12-27 14:50:02', '192.168.1.50', 'admin', 'FAIL'),
  (2, 1, 'demo-2', '2026-12-27 14:51:41', '192.168.1.50', 'admin', 'FAIL'),
  (3, 1, 'demo-3', '2026-12-27 14:52:15', '192.168.1.50', 'admin', 'FAIL'),
  (4, 1, 'demo-4', '2026-12-27 14:53:49', '192.168.1.50', 'admin', 'FAIL'),
  (5, 1, 'demo-5', '2026-12-27 14:54:20', '192.168.1.50', 'admin', 'FAIL'),
  (6, 1, 'demo-6', '2026-12-27 14:46:01', '192.168.1.20', 'operator', 'PASS'),
  (7, 1, 'demo-7', '2026-12-27 12:55:11', '192.168.1.20', 'operator', 'FAIL'),
  (8, 1, 'demo-8', '2026-12-27 11:09:25', '192.168.1.20', 'operator', 'FAIL'),
  (9, 1, 'demo-9', '2026-12-27 09:35:16', '192.168.1.20', 'operator', 'FAIL');
INSERT INTO security_alerts (alert_id, server_id, message_id, rule_id, subject,
  opened_utc, severity, status, policy_version) VALUES
  (102, 1, 'demo-102', 'SYS-01', '/var', '2026-12-27 12:08:00',
   'low', 'resolved', 'demo'),
  (103, 1, 'demo-103', 'NET-01', '0.0.0.0:8080', '2026-12-27 14:25:00',
   'medium', 'open', 'demo'),
  (104, 1, 'demo-104', 'SSH-01', '192.168.1.50', '2026-12-27 14:54:20',
   'high', 'open', 'demo');
INSERT INTO alert_events (alert_id, event_id)
  VALUES (104, 1), (104, 2), (104, 3), (104, 4), (104, 5);
COMMIT;

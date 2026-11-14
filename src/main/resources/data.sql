-- Datos de prueba locales (solo corre con SEED_MODE=always). Idempotente.
-- building_id = edificios de Residential; user_id = usuarios de IAM.
-- Dispositivos (mismos codigos en IoT-Telemetry y en el firmware via DEVICE_ID_OVERRIDE):
--   1 esp32-acc-01   Puerta principal Los Olivos (edificio 1, FREE_ACCESS)  -> edge-gateway-01 (el que corre en local)
--   2 esp32-gym-01   Puerta gimnasio Los Olivos   (edificio 1, RESERVED)     -> edge-gateway-01
--   3 esp32-tower-01 Lobby Torre Miraflores       (edificio 2, OFFLINE)      -> edge-gateway-02 (no corre en local)
-- api_key_hash = SHA-256 de EDGE_SYNC_API_KEY del .env del IoT-Gateway (si rotas la clave, actualiza este hash).

INSERT INTO edge_gateways (id, created_at, updated_at, api_key_hash, building_id, gateway_code, last_sync_at, name, status, sync_version) VALUES
  (1, now(), now(), '927e9fb25758162afa8612c0fe0ff523cd64b0e42da451dcccc0b2a12d04a13b', 1, 'edge-gateway-01', NULL, 'Edge Los Olivos', 'PROVISIONED', 1),
  (2, now(), now(), 'fe3a4a2a2d3c63e4d4a5d8e1c0b9f8a7e6d5c4b3a2918070605040302010f0e0', 2, 'edge-gateway-02', NULL, 'Edge Torre Miraflores', 'OFFLINE', 1)
ON CONFLICT DO NOTHING;

INSERT INTO iot_devices (id, created_at, updated_at, access_mode, active_reservation_id, device_code, device_type, firmware_version, last_seen_at, led_color, location, name, status, unlock_seconds, gateway_id) VALUES
  (1, now(), now(), 'FREE_ACCESS', NULL, 'esp32-acc-01',   'DOOR', 'seed', now(),                     NULL,      'Ingreso principal - Residencial Los Olivos', 'Puerta principal', 'ACTIVE',  5, 1),
  (2, now(), now(), 'RESERVED',    NULL, 'esp32-gym-01',   'DOOR', 'seed', now(),                     '#00FF88', 'Gimnasio - piso 1 - Residencial Los Olivos', 'Puerta gimnasio',  'ACTIVE',  5, 1),
  (3, now(), now(), 'FREE_ACCESS', NULL, 'esp32-tower-01', 'DOOR', 'seed', now() - interval '6 hours', NULL,      'Lobby - Torre Miraflores',                  'Puerta lobby',     'OFFLINE', 5, 2)
ON CONFLICT DO NOTHING;

-- Origen visible en la web/movil: firmware 'seed' = dato sembrado; '...-sim' = local/iot-simulator.ps1;
-- cualquier otro = nodo real (el heartbeat del ESP32 sobrescribe firmware_version con su version).
-- Nota: un ESP32 real con firmware v0.6.0 vuelve a verse "Seed" tras reiniciar el servicio hasta su siguiente heartbeat.
UPDATE iot_devices SET firmware_version = 'seed' WHERE id IN (1, 2, 3) AND firmware_version = 'v0.6.0';

INSERT INTO iot_device_capabilities (device_id, capability)
SELECT d.id, c.capability
FROM (VALUES (1), (2), (3)) AS d(id)
CROSS JOIN (VALUES ('RFID'), ('LOCK'), ('BUZZER'), ('OLED'), ('RGB_LED'), ('TEMPERATURE'), ('HUMIDITY')) AS c(capability)
ON CONFLICT DO NOTHING;

-- 04A1B2C3 es el UID por defecto del simulador del IoT-Gateway (python -m simulator tap)
INSERT INTO access_credentials (id, created_at, updated_at, building_id, edge_resident_ref, holder_name, origin, rfid_uid, status, suspension_reason, user_id, valid_from, valid_until) VALUES
  (1, now(), now(), 1, NULL, 'Propietario Demo',       'CLOUD', '04A1B2C3', 'ACTIVE',    NULL,         2, '2025-01-01 00:00:00', NULL),
  (2, now(), now(), 1, NULL, 'Ana Perez',              'CLOUD', '04B2C3D4', 'ACTIVE',    NULL,         3, '2025-03-01 00:00:00', NULL),
  (3, now(), now(), 1, NULL, 'Luis Gomez',             'CLOUD', '04C3D4E5', 'ACTIVE',    NULL,         4, '2026-02-01 00:00:00', '2027-01-31 23:59:59'),
  (4, now(), now(), 2, NULL, 'Maria Rojas',            'CLOUD', '04D4E5F6', 'SUSPENDED', 'DELINQUENT', 5, '2024-06-01 00:00:00', NULL),
  (5, now(), now(), 1, NULL, 'Ana Perez (extraviada)', 'CLOUD', '04E5F6A7', 'LOST',      NULL,         3, '2025-03-01 00:00:00', NULL),
  (6, now(), now(), 1, NULL, 'Administrador Edifika',  'CLOUD', '04F6A7B8', 'ACTIVE',    NULL,         1, '2025-01-01 00:00:00', NULL)
ON CONFLICT DO NOTHING;

INSERT INTO resident_statuses (id, building_id, checked_at, delinquent, last_error, overdue_debt_count, user_id) VALUES
  (1, 1, now(), false, NULL, 0, 2),
  (2, 1, now(), false, NULL, 0, 3),
  (3, 1, now(), false, NULL, 0, 4),
  (4, 2, now(), true,  NULL, 2, 5)
ON CONFLICT DO NOTHING;

INSERT INTO resident_status_units (resident_status_id, unit_id) VALUES (1, 1), (2, 2), (3, 3), (4, 4) ON CONFLICT DO NOTHING;

-- Reserva del gimnasio (puerta RESERVED) para Luis Gomez, manana 07:00-08:00 hora Lima
INSERT INTO door_reservations (id, created_at, updated_at, created_by, device_id, ends_at, holder_user_id, starts_at, status) VALUES
  (1, now(), now(), 1, 2,
   ((CURRENT_DATE + 1) + time '08:00') AT TIME ZONE 'America/Lima', 4,
   ((CURRENT_DATE + 1) + time '07:00') AT TIME ZONE 'America/Lima', 'SCHEDULED')
ON CONFLICT DO NOTHING;

-- Intentos de acceso de las ultimas 48 h: se regeneran en cada arranque (prefijo seed-) para que sigan vigentes.
DELETE FROM access_attempts WHERE source_event_id LIKE 'seed-%';

-- Puerta principal: cada 90 min, mezcla de accesos concedidos y denegados
INSERT INTO access_attempts (access_mode, attempt_id, building_id, created_at, device_code, device_id, occurred_at, reason, resident_name, result, rfid_uid, source_event_id, user_id)
SELECT 'FREE_ACCESS', 'seed-att-d1-' || g.n, 1, now(), 'esp32-acc-01', 1,
       date_trunc('minute', now()) - g.n * interval '90 minutes',
       p.reason, p.name, p.result, p.uid, 'seed-att-d1-' || g.n, p.user_id
FROM generate_series(1, 32) AS g(n)
JOIN (VALUES
  (0, 2,    'Propietario Demo',      '04A1B2C3', 'GRANTED', 'GRANTED'),
  (1, 3,    'Ana Perez',             '04B2C3D4', 'GRANTED', 'GRANTED'),
  (2, 4,    'Luis Gomez',            '04C3D4E5', 'GRANTED', 'GRANTED'),
  (3, NULL, NULL,                    'DEADBEEF', 'DENIED',  'NOT_REGISTERED'),
  (4, 1,    'Administrador Edifika', '04F6A7B8', 'GRANTED', 'GRANTED'),
  (5, 3,    'Ana Perez',             '04E5F6A7', 'DENIED',  'REVOKED'),
  (6, 2,    'Propietario Demo',      '04A1B2C3', 'GRANTED', 'GRANTED'),
  (7, 4,    'Luis Gomez',            '04C3D4E5', 'GRANTED', 'GRANTED')
) AS p(k, user_id, name, uid, result, reason) ON p.k = g.n % 8;

-- Puerta del gimnasio (RESERVED): Luis con reserva entra, Ana sin reserva es rechazada
INSERT INTO access_attempts (access_mode, attempt_id, building_id, created_at, device_code, device_id, occurred_at, reason, resident_name, result, rfid_uid, source_event_id, user_id)
SELECT 'RESERVED', 'seed-att-d2-' || g.n, 1, now(), 'esp32-gym-01', 2,
       date_trunc('minute', now()) - g.n * interval '4 hours' - interval '17 minutes',
       CASE WHEN g.n % 3 = 0 THEN 'NOT_AUTHORIZED' ELSE 'GRANTED' END,
       CASE WHEN g.n % 3 = 0 THEN 'Ana Perez' ELSE 'Luis Gomez' END,
       CASE WHEN g.n % 3 = 0 THEN 'DENIED' ELSE 'GRANTED' END,
       CASE WHEN g.n % 3 = 0 THEN '04B2C3D4' ELSE '04C3D4E5' END,
       'seed-att-d2-' || g.n,
       CASE WHEN g.n % 3 = 0 THEN 3 ELSE 4 END
FROM generate_series(1, 11) AS g(n);

-- Lobby Torre Miraflores: Maria (morosa) rechazada; sin datos en las ultimas 6 h (dispositivo offline)
INSERT INTO access_attempts (access_mode, attempt_id, building_id, created_at, device_code, device_id, occurred_at, reason, resident_name, result, rfid_uid, source_event_id, user_id)
SELECT 'FREE_ACCESS', 'seed-att-d3-' || g.n, 2, now(), 'esp32-tower-01', 3,
       date_trunc('minute', now()) - interval '6 hours' - g.n * interval '5 hours',
       CASE WHEN g.n % 2 = 0 THEN 'DELINQUENT' ELSE 'NOT_REGISTERED' END,
       CASE WHEN g.n % 2 = 0 THEN 'Maria Rojas' ELSE NULL END,
       'DENIED',
       CASE WHEN g.n % 2 = 0 THEN '04D4E5F6' ELSE '0A0B0C0D' END,
       'seed-att-d3-' || g.n,
       CASE WHEN g.n % 2 = 0 THEN 5 ELSE NULL END
FROM generate_series(1, 8) AS g(n);

SELECT setval(pg_get_serial_sequence('edge_gateways', 'id'), (SELECT MAX(id) FROM edge_gateways));
SELECT setval(pg_get_serial_sequence('iot_devices', 'id'), (SELECT MAX(id) FROM iot_devices));
SELECT setval(pg_get_serial_sequence('access_credentials', 'id'), (SELECT MAX(id) FROM access_credentials));
SELECT setval(pg_get_serial_sequence('resident_statuses', 'id'), (SELECT MAX(id) FROM resident_statuses));
SELECT setval(pg_get_serial_sequence('door_reservations', 'id'), (SELECT MAX(id) FROM door_reservations));

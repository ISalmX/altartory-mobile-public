BEGIN;
SELECT pg_advisory_xact_lock(7042031);
CREATE TABLE IF NOT EXISTS ev2.mobile_vehicle_connectors113(
 vehicle_id bigint PRIMARY KEY REFERENCES ev2.vehicles(id),
 connector_type text NOT NULL CHECK(connector_type IN ('GBT','CCS1','CCS2','NACS','Type2')),
 updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS ev2.mobile_queue_vehicles113(
 queue_id bigint PRIMARY KEY REFERENCES ev2.queue_entries(id),
 vehicle_id bigint NOT NULL REFERENCES ev2.vehicles(id),
 connector_type text NOT NULL CHECK(connector_type IN ('GBT','CCS1','CCS2','NACS','Type2'))
);
COMMIT;
BEGIN;
SELECT pg_advisory_xact_lock(7042031);
CREATE TABLE IF NOT EXISTS ev2.mobile_requests113(
 id uuid PRIMARY KEY,customer_id bigint NOT NULL REFERENCES ev2.customers(id),
 kind text NOT NULL CHECK(kind IN ('help','rescue','rating')),message text NOT NULL,
 charger_id text REFERENCES ev2.chargers(id),session_id bigint REFERENCES ev2.sessions(id),vehicle_id bigint REFERENCES ev2.vehicles(id),
 latitude double precision CHECK(latitude BETWEEN -90 AND 90),longitude double precision CHECK(longitude BETWEEN -180 AND 180),
 rating integer CHECK(rating BETWEEN 1 AND 5),photo bytea,photo_mime text,payload_hash text NOT NULL,
 status text NOT NULL DEFAULT 'new' CHECK(status IN ('new','in_progress','resolved','rejected')),staff_note text NOT NULL DEFAULT '',
 created_at timestamptz NOT NULL DEFAULT now(),updated_at timestamptz NOT NULL DEFAULT now(),updated_by text,
 CHECK((latitude IS NULL)=(longitude IS NULL)),CHECK(kind<>'rating' OR (rating IS NOT NULL AND session_id IS NOT NULL)),
 CHECK(kind<>'rescue' OR (latitude IS NOT NULL AND longitude IS NOT NULL AND vehicle_id IS NOT NULL)),
 CHECK(photo IS NULL OR octet_length(photo)<=1500000)
);
CREATE INDEX IF NOT EXISTS mobile_requests113_customer ON ev2.mobile_requests113(customer_id,created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS mobile_requests113_one_rating ON ev2.mobile_requests113(customer_id,session_id) WHERE kind='rating';
CREATE TABLE IF NOT EXISTS ev2.mobile_coupons113(
 id uuid PRIMARY KEY,session_id bigint NOT NULL UNIQUE REFERENCES ev2.sessions(id),customer_id bigint NOT NULL REFERENCES ev2.customers(id),
 title text NOT NULL,choices jsonb NOT NULL,created_at timestamptz NOT NULL DEFAULT now(),expires_at timestamptz NOT NULL,
 used_at timestamptz,used_by text,used_choice text
);
COMMIT;
BEGIN;
SELECT pg_advisory_xact_lock(7042031);
ALTER TABLE ev2.mobile_queue_vehicles113 ADD COLUMN IF NOT EXISTS last_called_at timestamptz;
ALTER TABLE ev2.mobile_queue_vehicles113 ADD COLUMN IF NOT EXISTS call_deadline timestamptz;
CREATE TABLE IF NOT EXISTS ev2.mobile_settings113(id integer PRIMARY KEY CHECK(id=1),queue_grace_minutes integer NOT NULL DEFAULT 5 CHECK(queue_grace_minutes BETWEEN 2 AND 30));
INSERT INTO ev2.mobile_settings113(id) VALUES(1) ON CONFLICT DO NOTHING;
COMMIT;

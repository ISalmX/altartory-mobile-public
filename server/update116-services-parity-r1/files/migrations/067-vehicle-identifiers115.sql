BEGIN;
SELECT pg_advisory_xact_lock(7042031);
ALTER TABLE ev2.mac_vehicle_registry ADD COLUMN IF NOT EXISTS retired_at115 timestamptz;
ALTER TABLE ev2.mac_vehicle_registry DROP CONSTRAINT IF EXISTS mac_vehicle_registry_vin_check;
ALTER TABLE ev2.mac_vehicle_registry ADD CONSTRAINT mac_vehicle_registry_vin_check CHECK (
 vin ~ '^[A-HJ-NPR-Z0-9]{17}$' OR vin ~ '^([0-9A-F]{12}|([0-9A-F]{2}[.:-]){5}[0-9A-F]{2}|[0-9A-F]{4}([.][0-9A-F]{4}){2})$'
);
ALTER TABLE ev2.vehicles ADD COLUMN IF NOT EXISTS mac_address115 text;
CREATE UNIQUE INDEX IF NOT EXISTS vehicles_mac115_unique ON ev2.vehicles(upper(regexp_replace(mac_address115,'[:.-]','','g'))) WHERE mac_address115 IS NOT NULL;
COMMIT;

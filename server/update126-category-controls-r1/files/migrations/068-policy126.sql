BEGIN;
SELECT pg_advisory_xact_lock(1262026);
CREATE TABLE IF NOT EXISTS ev2.policy_meta126 (
 id integer PRIMARY KEY CHECK(id=1), installed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 dispatcher_ready boolean NOT NULL DEFAULT false,worker_seen_at timestamptz
);
INSERT INTO ev2.policy_meta126(id) VALUES(1) ON CONFLICT DO NOTHING;
CREATE TABLE IF NOT EXISTS ev2.policy_versions126 (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,effective_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 config jsonb NOT NULL,actor text NOT NULL
);
CREATE TABLE IF NOT EXISTS ev2.policy_sessions126 (
 session_id integer PRIMARY KEY REFERENCES ev2.sessions(id),
 version_id bigint NOT NULL REFERENCES ev2.policy_versions126(id),
 connector_type text,category text,policy jsonb NOT NULL,
 low_state jsonb NOT NULL DEFAULT '{}',limits_cancelled boolean NOT NULL DEFAULT false,
 alerts_cancelled boolean NOT NULL DEFAULT false,captured_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE IF NOT EXISTS ev2.policy_events126 (
 id uuid PRIMARY KEY,session_id integer NOT NULL REFERENCES ev2.sessions(id),
 kind text NOT NULL CHECK(kind IN ('limit_soc','limit_time','low_current','current_recovered')),
 episode integer,command_id uuid,details jsonb NOT NULL,
 at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE UNIQUE INDEX IF NOT EXISTS policy_one_stop126 ON ev2.policy_events126(session_id)
 WHERE kind IN ('limit_soc','limit_time');
CREATE UNIQUE INDEX IF NOT EXISTS policy_one_alert126 ON ev2.policy_events126(session_id,episode,kind)
 WHERE kind IN ('low_current','current_recovered');
CREATE INDEX IF NOT EXISTS policy_events_date126 ON ev2.policy_events126(at DESC);
CREATE INDEX IF NOT EXISTS policy_versions_date126 ON ev2.policy_versions126(effective_at DESC,id DESC);
COMMIT;

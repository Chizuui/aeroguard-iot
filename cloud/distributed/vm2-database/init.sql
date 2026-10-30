CREATE TABLE IF NOT EXISTS telemetry_logs (
    id SERIAL PRIMARY KEY,
    node_id VARCHAR(50) NOT NULL,
    smoke_adc INT NOT NULL,
    co_adc INT NOT NULL,
    temperature NUMERIC(5,2) NOT NULL,
    humidity NUMERIC(5,2) NOT NULL,
    status VARCHAR(20) NOT NULL,
    recorded_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS incident_events (
    id SERIAL PRIMARY KEY,
    event_type VARCHAR(50) NOT NULL,
    severity VARCHAR(20) NOT NULL,
    description TEXT,
    fan_triggered BOOLEAN DEFAULT FALSE,
    siren_triggered BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_telemetry_time ON telemetry_logs (recorded_at DESC);
CREATE INDEX IF NOT EXISTS idx_telemetry_node ON telemetry_logs (node_id, recorded_at DESC);
CREATE INDEX IF NOT EXISTS idx_incident_time ON incident_events (created_at DESC);

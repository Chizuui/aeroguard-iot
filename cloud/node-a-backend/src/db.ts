import { Pool } from 'pg';

export const pool = new Pool({
  host: process.env.DB_HOST || 'localhost',
  port: parseInt(process.env.DB_PORT || '5432', 10),
  user: process.env.DB_USER || 'aeroguard_user',
  password: process.env.DB_PASS || 'SecretAeroPass123',
  database: process.env.DB_NAME || 'aeroguard_db',
  max: 10,
});

import mysql from 'mysql2/promise';

export const pool = mysql.createPool({
  host: process.env.DB_HOST || 'localhost',
  port: parseInt(process.env.DB_PORT || '3306', 10),
  user: process.env.DB_USER || 'aeroguard_user',
  password: process.env.DB_PASS || 'SecretAeroPass123',
  database: process.env.DB_NAME || 'aeroguard_db',
  waitForConnections: true,
  connectionLimit: 10,
});

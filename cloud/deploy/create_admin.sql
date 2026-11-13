-- Membuat akun admin pertama tanpa lewat API.
-- Jalankan sekali setelah tabel `users` dibuat:
--   docker exec -i aeroguard_node_b_db psql -U aeroguard_user -d aeroguard_db \
--     -v email="'admin@contoh.id'" -v hash="'..." -v name="'Admin'" \
--     -f /path/create_admin.sql
--
-- Hash bcrypt dibuat dengan:
--   docker run --rm -w /app cloud-node-a-backend:latest node \
--     -e "console.log(require('bcryptjs').hashSync('KataSandi123', 10))"
INSERT INTO users (email, password_hash, display_name, role)
VALUES (:email, :hash, :name, 'admin')
ON CONFLICT (email) DO NOTHING;

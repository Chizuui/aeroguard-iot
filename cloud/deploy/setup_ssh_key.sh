#!/usr/bin/env bash
# ==============================================================================
# AeroGuard — Setup SSH Key Login Otomatis Tanpa Password
# ==============================================================================
# Script ini dijalankan SEKALI di dalam masing-masing VM baru.
# Script akan menambahkan Public Key laptop kamu ke authorized_keys
# dan mengatur permission SSH dengan benar.
# ==============================================================================

set -euo pipefail

PUB_KEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHSYbKvAFd2OfTErF5EcNZeciVyCFbA7v7dgKl2JcTtU keju@chizui.dev"

echo "=== Menyiapkan Login SSH Tanpa Password ==="

# 1. Pastikan folder ~/.ssh ada
mkdir -p ~/.ssh
chmod 700 ~/.ssh

# 2. Cek apakah key sudah terdaftar, jika belum tambahkan
AUTH_FILE="$HOME/.ssh/authorized_keys"
touch "$AUTH_FILE"
chmod 600 "$AUTH_FILE"

if grep -qF "$PUB_KEY" "$AUTH_FILE"; then
  echo "[OK] Public key laptop kamu sudah terdaftar sebelumnya."
else
  echo "$PUB_KEY" >> "$AUTH_FILE"
  echo "[SUKSES] Public key laptop berhasil ditambahkan ke $AUTH_FILE."
fi

# 3. Pastikan konfigurasi sshd mengizinkan Public Key Authentication
SSHD_CONFIG="/etc/ssh/sshd_config"
if [ -w "$SSHD_CONFIG" ] || [ "$(id -u)" -eq 0 ]; then
  # Pastikan PubkeyAuthentication yes aktif
  if grep -q "^#PubkeyAuthentication yes" "$SSHD_CONFIG"; then
    sed -i 's/^#PubkeyAuthentication yes/PubkeyAuthentication yes/' "$SSHD_CONFIG"
  elif ! grep -q "^PubkeyAuthentication yes" "$SSHD_CONFIG"; then
    echo "PubkeyAuthentication yes" >> "$SSHD_CONFIG"
  fi

  # Izinkan root login jika yang dipakai adalah akun root
  if [ "$(id -u)" -eq 0 ]; then
    if grep -q "^#PermitRootLogin" "$SSHD_CONFIG"; then
      sed -i 's/^#PermitRootLogin.*/PermitRootLogin prohibit-password/' "$SSHD_CONFIG"
    elif ! grep -q "^PermitRootLogin" "$SSHD_CONFIG"; then
      echo "PermitRootLogin prohibit-password" >> "$SSHD_CONFIG"
    fi
  fi

  # Restart service SSH
  if command -v systemctl >/dev/null 2>&1; then
    systemctl restart ssh || systemctl restart sshd || true
  elif command -v service >/dev/null 2>&1; then
    service ssh restart || service sshd restart || true
  fi
  echo "[OK] Service SSH telah direstart."
fi

echo ""
echo "=== SELESAI ==="
echo "Kamu sekarang bisa login dari laptop tanpa password!"
echo "Tes dari terminal laptop: ssh $(whoami)@$(hostname -I | awk '{print $1}')"

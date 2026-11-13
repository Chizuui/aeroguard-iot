export const swaggerDocument = {
  openapi: "3.0.0",
  info: {
    title: "AeroGuard REST API Documentation",
    version: "1.0.0",
    description: "Dokumentasi interaktif REST API AeroGuard Platform (Node A Backend). Mendukung pengujian langsung (Try it out), pemantauan kesehatan node, data telemetri, dan kontrol aktuator.",
    contact: {
      name: "Tim Pengembang AeroGuard IoT",
      url: "https://chizuui.com"
    }
  },
  servers: [
    {
      url: "/",
      description: "Cloud Server (Domain Publik Cloudflare)"
    },
    {
      url: "http://localhost:3000",
      description: "Server Lokal VM"
    }
  ],
  components: {
    securitySchemes: {
      BearerAuth: {
        type: "http",
        scheme: "bearer",
        bearerFormat: "JWT",
        description: "Masukkan access token dari POST /api/v1/auth/login (format JWT Bearer)"
      }
    }
  },
  paths: {
    "/api/v1/health": {
      get: {
        tags: ["System Health"],
        summary: "Periksa status kesehatan seluruh node cluster",
        description: "Mengembalikan status database PostgreSQL (Node B), koneksi MQTT Broker (Node C), push notification, dan uptime server.",
        responses: {
          200: {
            description: "Server dan dependensi beroperasi normal",
            content: {
              "application/json": {
                schema: {
                  type: "object",
                  properties: {
                    status: { type: "string", example: "ok" },
                    database: { type: "string", example: "up" },
                    mqtt: { type: "string", example: "connected" },
                    push: { type: "string", example: "disabled" },
                    uptime_sec: { type: "integer", example: 1250 }
                  }
                }
              }
            }
          }
        }
      }
    },
    "/api/v1/app/version": {
      get: {
        tags: ["Application Updates"],
        summary: "Periksa versi terbaru aplikasi Android dan baca changelog",
        description: "Mengembalikan nomor versi rilis terbaru, URL unduhan APK, dan daftar catatan perubahan (changelog).",
        responses: {
          200: {
            description: "Informasi rilis aplikasi terbaru",
            content: {
              "application/json": {
                schema: {
                  type: "object",
                  properties: {
                    latest_version: { type: "string", example: "v2.5.0" },
                    version_code: { type: "integer", example: 25 },
                    min_supported_version: { type: "string", example: "v2.0.0" },
                    force_update: { type: "boolean", example: false },
                    release_date: { type: "string", example: "2026-11-08" },
                    download_url: { type: "string", example: "https://api.chizuui.com/api/v1/app/download" },
                    file_size_mb: { type: "number", example: 60.6 },
                    changelog: {
                      type: "array",
                      items: { type: "string" }
                    }
                  }
                }
              }
            }
          }
        }
      }
    },
    "/api/v1/app/download": {
      get: {
        tags: ["Application Updates"],
        summary: "Unduh langsung berkas instalasi APK Android rilis terbaru",
        description: "Streaming langsung berkas binary instalasi aeroguard-latest.apk.",
        responses: {
          200: {
            description: "Berkas APK biner aplikasi",
            content: {
              "application/vnd.android.package-archive": {
                schema: { type: "string", format: "binary" }
              }
            }
          },
          404: { description: "Berkas APK belum tersedia di server" }
        }
      }
    },
    "/api/v1/auth/register": {
      post: {
        tags: ["Authentication"],
        summary: "Daftarkan akun baru (email + kata sandi)",
        description: "Menyimpan pengguna baru di tabel `users`. Email yang terdaftar di ADMIN_EMAILS otomatis menjadi admin; selain itu viewer.",
        requestBody: {
          required: true,
          content: {
            "application/json": {
              schema: {
                type: "object",
                required: ["email", "password"],
                properties: {
                  email: { type: "string", example: "teknisi@aeroguard.id" },
                  password: { type: "string", example: "Rahasia123", description: "Minimal 8 karakter, memuat huruf dan angka" },
                  name: { type: "string", example: "Teknisi AeroGuard" }
                }
              }
            }
          }
        },
        responses: {
          201: { description: "Akun dibuat, mengembalikan access token" },
          400: { description: "Email atau kata sandi tidak valid" },
          409: { description: "Email sudah terdaftar" }
        }
      }
    },
    "/api/v1/auth/login": {
      post: {
        tags: ["Authentication"],
        summary: "Masuk dengan email dan kata sandi",
        description: "Memverifikasi kata sandi (bcrypt) lalu mengembalikan access token JWT yang berlaku 12 jam.",
        requestBody: {
          required: true,
          content: {
            "application/json": {
              schema: {
                type: "object",
                required: ["email", "password"],
                properties: {
                  email: { type: "string", example: "teknisi@aeroguard.id" },
                  password: { type: "string", example: "Rahasia123" }
                }
              }
            }
          }
        },
        responses: {
          200: {
            description: "Autentikasi berhasil",
            content: {
              "application/json": {
                schema: {
                  type: "object",
                  properties: {
                    token: { type: "string" },
                    user: {
                      type: "object",
                      properties: {
                        uid: { type: "string" },
                        name: { type: "string" },
                        email: { type: "string" },
                        role: { type: "string", example: "viewer" },
                        emailVerified: { type: "boolean" }
                      }
                    }
                  }
                }
              }
            }
          },
          400: { description: "idToken wajib diisi" },
          401: { description: "Token tidak valid atau kedaluwarsa" }
        }
      }
    },
    "/api/v1/auth/me": {
      get: {
        tags: ["Authentication"],
        summary: "Ambil informasi profil pengguna saat ini",
        security: [{ BearerAuth: [] }],
        responses: {
          200: { description: "Data profil pengguna pemilik token" },
          401: { description: "Sesi tidak valid atau belum menyertakan token" }
        }
      }
    },
    "/api/v1/telemetry/latest": {
      get: {
        tags: ["Telemetry Data"],
        summary: "Ambil satu rekaman data telemetri sensor paling baru",
        security: [{ BearerAuth: [] }],
        responses: {
          200: { description: "Data sensor terbaru dari database" },
          401: { description: "Memerlukan autentikasi" }
        }
      }
    },
    "/api/v1/telemetry/history": {
      get: {
        tags: ["Telemetry Data"],
        summary: "Ambil riwayat data telemetri untuk grafik analitik",
        security: [{ BearerAuth: [] }],
        parameters: [
          {
            name: "range",
            in: "query",
            description: "Rentang waktu data (1h, 6h, 24h, 7d)",
            schema: { type: "string", default: "24h" }
          },
          {
            name: "limit",
            in: "query",
            description: "Jumlah maksimum titik data yang diambil",
            schema: { type: "integer", default: 200 }
          }
        ],
        responses: {
          200: { description: "Daftar titik riwayat sensor" },
          401: { description: "Memerlukan autentikasi" }
        }
      }
    },
    "/api/v1/telemetry/summary": {
      get: {
        tags: ["Telemetry Data"],
        summary: "Ambil ringkasan statistik (suhu rata-rata, asap maks, insiden)",
        security: [{ BearerAuth: [] }],
        parameters: [
          {
            name: "range",
            in: "query",
            description: "Rentang waktu analisis (1h, 24h, 7d)",
            schema: { type: "string", default: "24h" }
          }
        ],
        responses: {
          200: { description: "Statistik ringkasan telemetri" },
          401: { description: "Memerlukan autentikasi" }
        }
      }
    },
    "/api/v1/telemetry/export-csv": {
      get: {
        tags: ["Telemetry Data"],
        summary: "Unduh seluruh rekaman database dalam format file CSV resmi",
        security: [{ BearerAuth: [] }],
        parameters: [
          {
            name: "range",
            in: "query",
            description: "Rentang waktu data yang diekspor",
            schema: { type: "string", default: "24h" }
          }
        ],
        responses: {
          200: {
            description: "File CSV telemetri siap diunduh",
            content: {
              "text/csv": {
                schema: { type: "string", format: "binary" }
              }
            }
          },
          401: { description: "Memerlukan autentikasi" }
        }
      }
    },
    "/api/v1/admin/users": {
      get: {
        tags: ["User Management (Admin Only)"],
        summary: "Daftar akun pengguna beserta role (admin/viewer)",
        description: "Membaca tabel `users` di PostgreSQL.",
        security: [{ BearerAuth: [] }],
        responses: {
          200: { description: "Daftar pengguna dan role-nya" },
          401: { description: "Memerlukan autentikasi" },
          403: { description: "Bukan admin" },
          409: { description: "Tidak dapat menurunkan role akun sendiri" }
        }
      }
    },
    "/api/v1/admin/users/{uid}/role": {
      patch: {
        tags: ["User Management (Admin Only)"],
        summary: "Ubah role satu akun",
        description: "Mengubah kolom `role` pada tabel `users`. Perubahan berlaku pada permintaan berikutnya tanpa perlu login ulang.",
        security: [{ BearerAuth: [] }],
        parameters: [
          {
            name: "uid",
            in: "path",
            required: true,
            schema: { type: "string" },
            description: "ID pengguna (kolom id pada tabel users)"
          }
        ],
        requestBody: {
          required: true,
          content: {
            "application/json": {
              schema: {
                type: "object",
                required: ["role"],
                properties: {
                  role: { type: "string", enum: ["admin", "viewer"], example: "admin" }
                }
              }
            }
          }
        },
        responses: {
          200: { description: "Role berhasil diubah" },
          400: { description: "Nilai role tidak valid" },
          403: { description: "Bukan admin" },
          404: { description: "Pengguna tidak ditemukan" },
          409: { description: "Tidak dapat menurunkan role akun sendiri" }
        }
      }
    },
    "/api/v1/devices/fan": {
      post: {
        tags: ["Actuator Controls (Admin Only)"],
        summary: "Kendalikan saklar relay Kipas Exhaust (ON / OFF / AUTO)",
        description: "Hanya dapat diakses oleh akun berstatus peran Administrator.",
        security: [{ BearerAuth: [] }],
        requestBody: {
          required: true,
          content: {
            "application/json": {
              schema: {
                type: "object",
                required: ["action"],
                properties: {
                  action: {
                    type: "string",
                    enum: ["ON", "OFF", "AUTO"],
                    example: "ON"
                  }
                }
              }
            }
          }
        },
        responses: {
          200: { description: "Perintah berhasil dikirim ke broker MQTT" },
          400: { description: "Parameter action tidak valid" },
          403: { description: "Akses ditolak. Memerlukan peran admin." }
        }
      }
    },
    "/api/v1/devices/siren": {
      post: {
        tags: ["Actuator Controls (Admin Only)"],
        summary: "Memicu bunyi alarm sirine darurat / pengujian",
        description: "Hanya dapat diakses oleh akun berstatus peran Administrator.",
        security: [{ BearerAuth: [] }],
        requestBody: {
          required: true,
          content: {
            "application/json": {
              schema: {
                type: "object",
                properties: {
                  action: { type: "string", enum: ["TEST", "ON", "OFF"], default: "TEST" },
                  duration_sec: { type: "integer", default: 3, description: "Durasi bunyi sirine dalam detik" }
                }
              }
            }
          }
        },
        responses: {
          200: { description: "Perintah sirine berhasil diterbitkan" },
          403: { description: "Akses ditolak. Memerlukan peran admin." }
        }
      }
    }
  }
};

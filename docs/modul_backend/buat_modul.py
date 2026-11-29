# -*- coding: utf-8 -*-
"""Membuat modul pembelajaran backend AeroGuard dalam format DOCX dan PDF.
Sumber teks tunggal: MODUL (dipakai dua format agar isinya sama).
Jalankan: python buat_modul.py"""
import os
from docx import Document
from docx.shared import Pt
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.lib import colors
from reportlab.lib.units import mm
from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle, ListFlowable, ListItem

OUT = os.path.dirname(os.path.abspath(__file__))

JUDUL = "Modul Belajar Backend AeroGuard"
SUB = "Cara kerja sistem dari login sampai data sensor, dijelaskan untuk pemula"

MODUL = [
    ("h1", "1. Apa itu backend?"),
    ("p", "Bayangkan sebuah restoran. Pelanggan (aplikasi) memesan makanan, tetapi tidak masuk ke dapur. Pelayan (backend) menerima pesanan, memeriksa apakah pelanggan boleh memesan, lalu mengambil barang dari dapur (database) dan mengantarkannya kembali."),
    ("p", "Backend AeroGuard adalah program yang berjalan di server (VM di Azure). Tugasnya: menerima permintaan dari aplikasi, memeriksa siapa yang meminta, lalu mengambil atau mengubah data."),
    ("h2", "Istilah dasar"),
    ("table", ["Istilah", "Arti sederhana"], [
        ["Endpoint", "Alamat tertentu di server untuk satu fungsi, misalnya /api/v1/auth/login untuk login."],
        ["Request", "Permintaan yang dikirim aplikasi ke backend."],
        ["Response", "Jawaban dari backend, biasanya berupa data JSON."],
        ["Database", "Tempat data disimpan permanen. Di AeroGuard memakai MySQL."],
        ["Token", "Tanda pengenal yang didapat setelah login. Dipakai untuk membuktikan identitas di setiap permintaan berikutnya."],
    ]),

    ("h1", "2. Peta sistem secara keseluruhan"),
    ("p", "Data mengalir dari alat fisik ke layar aplikasi lewat beberapa tahap:"),
    ("ul", [
        "Alat sensor (Device 1, ESP32) membaca asap dan api, lalu mengirim datanya lewat MQTT.",
        "Broker MQTT (EMQX) menjadi perantara pesan antara alat dan server.",
        "Backend membaca pesan itu, menyimpannya ke MySQL, dan menyediakan data lewat REST API.",
        "Aplikasi Flutter (HP dan web) dan dashboard meminta data dari backend lalu menampilkannya.",
        "Perintah ke kipas dan sirine berjalan kebalikannya: aplikasi, lalu backend, lalu broker, lalu Device 2.",
    ]),
    ("box", "Riwayat data diambil dari database lewat REST API, bukan dari MQTT. MQTT hanya membawa kondisi terkini."),

    ("h1", "3. Modul A: Login dan registrasi"),
    ("p", "Tujuan modul ini: memastikan hanya orang yang terdaftar yang bisa melihat data dan mengendalikan alat."),
    ("h2", "Alur registrasi (daftar akun baru)"),
    ("ol", [
        "Pengguna mengisi email, password, dan nama tampilan di aplikasi.",
        "Aplikasi mengirim data itu ke POST /api/v1/auth/register.",
        "Backend memeriksa format email dan panjang password.",
        "Password TIDAK disimpan apa adanya. Backend mengubahnya menjadi kode acak satu arah (bcrypt, 10 putaran). Kode ini tidak bisa dibalik menjadi password asli.",
        "Akun disimpan di tabel users. Jika email termasuk daftar ADMIN_EMAILS, perannya langsung admin. Selain itu perannya viewer.",
    ]),
    ("h2", "Alur login"),
    ("ol", [
        "Pengguna mengirim email dan password ke POST /api/v1/auth/login.",
        "Backend mencari akun berdasarkan email, lalu mencocokkan password dengan kode bcrypt yang tersimpan.",
        "Jika cocok dan akun tidak dinonaktifkan, backend membuat token JWT yang berlaku 12 jam.",
        "Aplikasi menyimpan token itu di perangkat (shared_preferences di HP, localStorage di web).",
        "Untuk setiap permintaan berikutnya, aplikasi menyertakan token di header Authorization: Bearer (token).",
    ]),
    ("box", "Analogi token: token seperti gelang konser. Setelah membeli tiket (login), gelang itu dipakai di seluruh area acara (endpoint lain). Petugas tidak perlu memeriksa tiket lagi setiap kali kamu lewat."),
    ("h2", "Cara backend memeriksa setiap permintaan (requireAuth)"),
    ("ul", [
        "Backend membaca token dari header. Jika tidak ada, jawabannya 401 (belum login).",
        "Backend memeriksa tanda tangan token dengan kunci rahasia JWT_SECRET.",
        "Backend membaca ulang data user dari database. Jadi jika admin menonaktifkan akun atau mengubah peran, efeknya langsung terasa tanpa menunggu token habis.",
    ]),
    ("h2", "Peran pengguna"),
    ("table", ["Peran", "Boleh apa"], [
        ["viewer", "Melihat data sensor, riwayat, grafik, dan ekspor CSV. Tidak bisa mengendalikan alat."],
        ["admin", "Semua yang viewer bisa, ditambah kontrol kipas dan sirine, serta kelola pengguna."],
    ]),
    ("box", "Belum ada fitur lupa password lewat email. Admin mereset password pengguna lewat dashboard."),

    ("h1", "4. Modul B: Data sensor (telemetri)"),
    ("p", "Empat endpoint ini hanya bisa diakses setelah login (membutuhkan token):"),
    ("table", ["Endpoint", "Fungsi", "Contoh pemakaian"], [
        ["GET /api/v1/telemetry/latest", "Data terbaru dari sensor", "Menampilkan angka di layar utama"],
        ["GET /api/v1/telemetry/history?range=&limit=", "Riwayat data", "Grafik per jam atau per hari"],
        ["GET /api/v1/telemetry/summary?range=", "Ringkasan (rata-rata, nilai tertinggi)", "Kartu ringkasan di halaman riwayat"],
        ["GET /api/v1/telemetry/export-csv?range=", "Unduh data sebagai file CSV", "Tombol ekspor"],
    ]),
    ("p", "Pilihan range yang didukung: 1h, 6h, 24h, 7d, dan 30d (1 jam sampai 30 hari)."),
    ("h2", "Apa yang terjadi di backend saat data sensor masuk"),
    ("ol", [
        "Backend menerima pesan MQTT dari Device 1 di topik aeroguard/room/smoke atau aeroguard/room/climate.",
        "Untuk asap, backend menghaluskan nilai dengan rata-rata 5 data terakhir (moving average) supaya grafik tidak naik turun terlalu liar.",
        "Jika kondisi berbahaya (misalnya status BAHAYA), backend mencatat kejadian ke tabel incident_events. Pencatatan yang sama tidak diulang dalam 30 detik.",
        "Data disimpan ke tabel telemetry_logs.",
    ]),
    ("box", "Untuk demo: nilai di riwayat bisa sedikit berbeda dari nilai di Serial Monitor, karena backend merata-ratakan nilai asap."),

    ("h1", "5. Modul C: Kontrol perangkat (kipas dan sirine)"),
    ("p", "Hanya admin yang boleh mengirim perintah ini. Setiap endpoint dicek dua kali: harus sudah login, dan perannya admin."),
    ("table", ["Endpoint", "Perintah yang tersedia"], [
        ["POST /api/v1/devices/fan", "ON (nyalakan), OFF (matikan), AUTO (kembali mengikuti status bahaya)"],
        ["POST /api/v1/devices/siren", "ON, OFF, TEST (bunyi sebentar 1 sampai 30 detik)"],
        ["POST /api/v1/devices/calibrate", "Perintah kalibrasi ulang sensor di udara bersih"],
    ]),
    ("ol", [
        "Admin menekan tombol di aplikasi atau dashboard.",
        "Aplikasi mengirim permintaan ke endpoint di atas.",
        "Backend mengubahnya menjadi pesan MQTT ke topik control/fan, control/siren, atau control/calibrate.",
        "Device 2 menerima pesan itu dan menjalankan perintahnya.",
        "Device 2 mengirim kembali status kipas dan sirine, sehingga aplikasi bisa menampilkan kondisi sebenarnya.",
    ]),
    ("box", "Pengaman: jika Device 2 kehilangan koneksi saat status BAHAYA, Device 2 menyalakan kipas dan sirine sendiri. Ini tidak bergantung pada backend."),

    ("h1", "6. Modul D: Manajemen pengguna (khusus admin)"),
    ("table", ["Fungsi", "Endpoint"], [
        ["Lihat semua pengguna", "GET /api/v1/admin/users"],
        ["Tambah pengguna", "POST /api/v1/admin/users"],
        ["Ubah peran", "PATCH /api/v1/admin/users/:uid/role"],
        ["Aktifkan atau nonaktifkan", "PATCH /api/v1/admin/users/:uid/status"],
        ["Hapus pengguna", "DELETE /api/v1/admin/users/:uid"],
        ["Reset password pengguna", "POST /api/v1/admin/users/:uid/password"],
        ["Ganti password sendiri", "POST /api/v1/auth/password (harus login dulu)"],
    ]),

    ("h1", "7. Modul E: Update aplikasi (OTA)"),
    ("p", "Aplikasi Android bisa memeriksa versi terbaru tanpa lewat Play Store:"),
    ("ol", [
        "Aplikasi memanggil GET /api/v1/app/version (tidak perlu login).",
        "Backend membaca file version.json, berisi nomor versi dan catatan perubahan.",
        "Jika versinya lebih baru, aplikasi menampilkan dialog dan bisa mengunduh APK lewat GET /api/v1/app/download.",
    ]),

    ("h1", "8. Modul F: Mengecek kesehatan sistem"),
    ("p", "GET /api/v1/health tidak butuh login. Jawabannya memberi tahu apakah backend, database, dan koneksi MQTT berjalan. Contoh jawaban sehat:"),
    ("code", '{"status": "ok", "database": "up", "mqtt": "connected"}'),
    ("p", "Jika ada yang tidak 'up' atau 'connected', periksa container yang bersangkutan di server."),

    ("h1", "9. Ringkasan alur dalam lima langkah"),
    ("ol", [
        "Daftar atau login, dapat token.",
        "Bawa token di setiap permintaan.",
        "Backend memeriksa token dan peran.",
        "Backend membaca atau menulis database.",
        "Backend mengirim jawaban (dan untuk kontrol, pesan MQTT ke alat).",
    ]),

    ("h1", "10. Latihan"),
    ("ol", [
        "Apa fungsi token setelah login, dan kenapa tidak perlu login ulang di setiap halaman?",
        "Kenapa password tidak disimpan langsung di database?",
        "Seorang viewer menekan tombol nyalakan kipas. Apa yang terjadi, dan di langkah mana?",
        "Sebutkan dua hal yang menyebabkan data di grafik tidak sama persis dengan Serial Monitor.",
        "Apa yang dilakukan Device 2 jika koneksi MQTT putus saat status BAHAYA?",
    ]),
    ("h2", "Kunci jawaban singkat"),
    ("ol", [
        "Token membuktikan identitas. Berlaku 12 jam, jadi pengguna tidak perlu login ulang selama masih berlaku.",
        "Supaya jika database bocor, password asli tidak ikut terbaca. Yang tersimpan hanya kode satu arah.",
        "Backend menolak dengan 403 karena peran viewer bukan admin. Perintah tidak sampai ke MQTT.",
        "Rata-rata 5 data pada asap, dan nilai di Serial Monitor adalah nilai sesaat.",
        "Device 2 menyalakan kipas dan sirine sendiri (fail-safe lokal setelah 15 detik).",
    ]),

    ("h1", "Glosarium"),
    ("table", ["Istilah", "Arti"], [
        ["API", "Cara program saling bicara lewat permintaan dan jawaban."],
        ["JWT", "Format token yang berisi identitas pengguna dan masa berlaku."],
        ["bcrypt", "Cara mengacak password supaya tidak bisa dibaca kembali."],
        ["MQTT", "Protokol pesan ringan untuk alat IoT. Pesan dikirim ke topik tertentu."],
        ["Broker", "Perantara pesan MQTT (di sini EMQX)."],
        ["OTA", "Update aplikasi lewat internet, bukan lewat toko aplikasi."],
    ]),
]


def build_docx(path):
    doc = Document()
    doc.styles["Normal"].font.name = "Calibri"
    doc.styles["Normal"].font.size = Pt(11)
    doc.add_heading(JUDUL, 0)
    doc.add_paragraph(SUB)
    for item in MODUL:
        kind = item[0]
        if kind == "h1":
            doc.add_heading(item[1], level=1)
        elif kind == "h2":
            doc.add_heading(item[1], level=2)
        elif kind == "p":
            doc.add_paragraph(item[1])
        elif kind == "box":
            r = doc.add_paragraph().add_run("Catatan: " + item[1])
            r.italic = True
        elif kind == "ul":
            for t in item[1]:
                doc.add_paragraph(t, style="List Bullet")
        elif kind == "ol":
            for t in item[1]:
                doc.add_paragraph(t, style="List Number")
        elif kind == "code":
            r = doc.add_paragraph().add_run(item[1])
            r.font.name = "Consolas"
        elif kind == "table":
            head, rows = item[1], item[2]
            t = doc.add_table(rows=1, cols=len(head))
            t.style = "Light Grid Accent 1"
            for i, h in enumerate(head):
                t.rows[0].cells[i].text = h
            for row in rows:
                cells = t.add_row().cells
                for i, v in enumerate(row):
                    cells[i].text = v
            doc.add_paragraph()
    doc.save(path)


def build_pdf(path):
    ss = getSampleStyleSheet()
    body = ParagraphStyle("b", parent=ss["BodyText"], fontName="Helvetica", fontSize=10.5, leading=14, spaceAfter=6)
    h1 = ParagraphStyle("h1", parent=ss["Heading1"], fontName="Helvetica-Bold", fontSize=15, spaceBefore=12, spaceAfter=6, textColor=colors.HexColor("#0f4c5c"))
    h2 = ParagraphStyle("h2", parent=ss["Heading2"], fontName="Helvetica-Bold", fontSize=12, spaceBefore=8, spaceAfter=4)
    title = ParagraphStyle("t", parent=h1, fontSize=20, spaceAfter=2)
    cell = ParagraphStyle("c", parent=body, fontSize=9.5, leading=12, spaceAfter=0)
    code = ParagraphStyle("code", parent=body, fontName="Courier", fontSize=9.5)
    box = ParagraphStyle("box", parent=body, backColor=colors.HexColor("#eef6f7"), borderPadding=6, borderColor=colors.HexColor("#0f4c5c"), borderWidth=0.6)

    def esc(s):
        return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")

    story = [Paragraph(esc(JUDUL), title), Paragraph(esc(SUB), body), Spacer(1, 10)]
    for item in MODUL:
        kind = item[0]
        if kind == "h1":
            story.append(Paragraph(esc(item[1]), h1))
        elif kind == "h2":
            story.append(Paragraph(esc(item[1]), h2))
        elif kind == "p":
            story.append(Paragraph(esc(item[1]), body))
        elif kind == "box":
            story += [Paragraph("<b>Catatan:</b> " + esc(item[1]), box), Spacer(1, 4)]
        elif kind in ("ul", "ol"):
            items = [ListItem(Paragraph(esc(t), body), leftIndent=14) for t in item[1]]
            if kind == "ul":
                story.append(ListFlowable(items, bulletType="bullet", leftIndent=14))
            else:
                story.append(ListFlowable(items, bulletType="1", start=1, leftIndent=14))
        elif kind == "code":
            story.append(Paragraph(esc(item[1]), code))
        elif kind == "table":
            head, rows = item[1], item[2]
            data = [[Paragraph("<b>%s</b>" % esc(h), cell) for h in head]]
            data += [[Paragraph(esc(v), cell) for v in r] for r in rows]
            t = Table(data, colWidths=[170 * mm / len(head)] * len(head), repeatRows=1)
            t.setStyle(TableStyle([
                ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#d7ebee")),
                ("GRID", (0, 0), (-1, -1), 0.4, colors.HexColor("#9fb8bd")),
                ("VALIGN", (0, 0), (-1, -1), "TOP"),
            ]))
            story += [t, Spacer(1, 8)]
    SimpleDocTemplate(path, pagesize=A4, leftMargin=20 * mm, rightMargin=20 * mm,
                      topMargin=18 * mm, bottomMargin=18 * mm, title=JUDUL).build(story)


if __name__ == "__main__":
    build_docx(os.path.join(OUT, "Modul_Backend_AeroGuard.docx"))
    build_pdf(os.path.join(OUT, "Modul_Backend_AeroGuard.pdf"))
    print("selesai")

focus_2fa: verifikasi dua langkah (TOTP) untuk Roundcube 1.7
============================================================

- User mengaktifkan sendiri: Settings → Two-step verification. Kode 6 digit, 10 kode cadangan, ingat perangkat 30 hari.
- Data per mailbox di tabel `focus_2fa` (`SQL/mysql.sql`). `focus_2fa_default_domain` WAJIB diisi bila server IMAP
  menerima login tanpa domain; tanpa itu `user` dan `user@domain` dianggap dua akun dan 2FA bisa dilewati.
- 5 kode salah = terkunci 5 menit, lalu 10, 20, 40, 60. Kegagalan database = akses ditutup.
- Hanya webmail. IMAP/POP3/SMTP tetap memakai password saja.
- Secret dienkripsi dengan `des_key`. Kalau `des_key` diganti, semua 2FA harus di-reset.
- Admin: `php bin/focus2fa.php status | reset <alamat>` (sebagai www-data). Log: `focus_2fa.log`.

Lisensi: GNU GPL versi 3 atau lebih baru.

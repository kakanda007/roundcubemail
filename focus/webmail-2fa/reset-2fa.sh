#!/bin/bash
# reset-2fa.sh — matikan 2FA webmail satu mailbox (HP hilang / kode cadangan hilang)
#
#   sudo bash reset-2fa.sh                              # tampilkan daftar, lalu ketik alamatnya
#   sudo bash reset-2fa.sh stive@focusolusi.co.id       # langsung (tetap minta konfirmasi)
#   sudo bash reset-2fa.sh stive@focusolusi.co.id -y    # tanpa konfirmasi
#
# Password email, isi email, dan pengaturan tidak berubah. User lain tidak terpengaruh.
set -uo pipefail
[ "$EUID" -eq 0 ] || { echo "Jalankan dengan sudo"; exit 1; }
TOOL=$(readlink -f "${RC_LINK:-/var/www/roundcube}")/plugins/focus_2fa/bin/focus2fa.php
[ -f "$TOOL" ] || { echo "Plugin 2FA belum terpasang"; exit 1; }
tool(){ sudo -u "${WEBUSER:-www-data}" php "$TOOL" "$@" --tz="$(timedatectl show -p Timezone --value 2>/dev/null || echo Asia/Jakarta)"; }

A=${1:-}
if [ -z "$A" ]; then
  tool status || exit 1
  read -rp "Alamat yang mau di-reset (kosong = batal): " A
  [ -n "$A" ] || { echo "Batal"; exit 0; }
fi
[[ "$A" =~ ^[A-Za-z0-9._+-]+(@[A-Za-z0-9.-]+)?$ ]] || { echo "Alamat tidak valid: $A"; exit 1; }

if [ "${2:-}" != -y ]; then
  echo "Pastikan permintaan ini benar dari pemilik akun (telepon atau temui langsung, jangan hanya lewat email)."
  read -rp "Matikan 2FA untuk $A? [y/N] " y; [[ "$y" =~ ^[Yy]$ ]] || { echo "Batal"; exit 0; }
fi

tool reset "$A" || exit 1
logger -t reset-2fa "$A oleh ${SUDO_USER:-root}" 2>/dev/null
echo "User sekarang bisa login dengan password saja. Minta segera aktifkan lagi di Settings → Two-step verification."
echo "Kalau HP-nya hilang atau dicuri, minta juga ganti password email."

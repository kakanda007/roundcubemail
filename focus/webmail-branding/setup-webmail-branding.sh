#!/bin/bash
# setup-webmail-branding.sh — logo & nama Focus di Roundcube (login, menu, favicon, judul tab, watermark)
#
#   sudo bash setup-webmail-branding.sh                # --check (default, READ-ONLY)
#   sudo bash setup-webmail-branding.sh --apply        # pasang (gagal verifikasi = kembali otomatis)
#   sudo bash setup-webmail-branding.sh --rollback     # kembali ke tampilan Roundcube
# Nama lain : sudo NAME="Focus Mail" bash setup-webmail-branding.sh --apply
# Logo lain : ganti fis-logo-512.png / fis-favicon-256.png di folder ini lalu --apply lagi
#
# File bawaan Roundcube tidak diubah: aset di plugins/focus_brand/ (bukan plugin aktif, hanya tempat file),
# setting di akhir config/config.inc.php. Keduanya perlu ikut disalin saat upgrade versi.
set -uo pipefail
[ "$EUID" -eq 0 ] || { echo "Jalankan dengan sudo"; exit 1; }
MODE=${1:---check}
NAME=${NAME:-Focus Webmail}
SRC=$(cd "$(dirname "$0")" && pwd)
RC=$(readlink -f "${RC_LINK:-/var/www/roundcube}")
CONF=$RC/config/config.inc.php
DIR=$RC/plugins/focus_brand
FPM=${FPM:-php8.5-fpm}
HOSTS=${HOSTS:-emailku.focusolusi.co.id emailku.focusolusi.id}
BAK=${BAK:-/root/webmail-branding-backup}
M1="// >>> focus branding"; M2="// <<< focus branding"
ok(){ echo -e "  \033[1;32mOK\033[0m   $*"; }
bad(){ echo -e "  \033[1;31mFAIL\033[0m $*"; NFAIL=$((NFAIL+1)); }
die(){ echo -e "  \033[1;31mFAIL\033[0m $*"; exit 1; }
hdr(){ echo -e "\n\033[1;36m=== $* ===\033[0m"; }
NFAIL=0
# langsung ke nginx lokal, tidak lewat Cloudflare (captcha)
get(){ if [ -n "${TESTBASE:-}" ]; then curl -s -m 20 "${@:3}" "$TESTBASE$2"; else curl -sk --noproxy '*' -m 20 --resolve "$1:443:127.0.0.1" "${@:3}" "https://$1$2"; fi; }
conf(){ F="$CONF" D="$RC" K="$1" php -r 'error_reporting(0); $d=getenv("D"); define("INSTALL_PATH","$d/"); define("RCUBE_INSTALL_PATH","$d/"); $config=[]; chdir("$d/config"); include getenv("F"); $v=$config[getenv("K")]??""; echo is_array($v)?json_encode($v,JSON_UNESCAPED_SLASHES):$v;'; }
strip(){ sed -i "\\#^$M1#,\\#^$M2#d" "$CONF"; }
title(){ grep -oP '<title>\K[^<]*' <<<"$1" | head -1; }
logo(){ grep -oP '<img[^>]*id="logo"[^>]*>' <<<"$1" | grep -oP 'src="\K[^"]+' | head -1; }

[ -f "$CONF" ] || die "$CONF tidak ada"
VER=$(grep -oP "RCMAIL_VERSION',\s*'\K[^']+" "$RC/program/include/iniset.php")
[[ "$NAME" =~ ^[A-Za-z0-9\ ._-]{1,60}$ ]] || die "NAME hanya boleh huruf, angka, spasi, titik, strip"

restore(){ # $1 = folder backup
  cat "$1/config.inc.php" > "$CONF" || return 1
  rm -rf "$DIR"; [ -d "$1/focus_brand" ] && cp -a "$1/focus_brand" "$DIR"
  systemctl reload "$FPM"; }

if [ "$MODE" = --rollback ]; then
  grep -qF "$M1" "$CONF" || die "branding tidak terpasang di $CONF"
  strip; php -l "$CONF" >/dev/null || die "config rusak, cek $CONF (backup: $BAK-*)"
  rm -rf "$DIR"; systemctl reload "$FPM"
  ok "tampilan kembali ke bawaan Roundcube"; exit 0
fi
[[ "$MODE" == --check || "$MODE" == --apply ]] || { sed -n 2,9p "$0"; exit 1; }

hdr "Sekarang"
echo "        Roundcube $VER ($RC)"
for h in $HOSTS; do b=$(get "$h" /); echo "        $h: judul '$(title "$b")', logo $(logo "$b")"; grep -q rcmloginuser <<<"$b" || bad "$h: halaman login tidak terbuka"; done
[[ "$VER" == 1.7.* ]] && ok "versi 1.7.x" || bad "script ini untuk 1.7.x"
for f in fis-logo-512.png fis-favicon-256.png; do
  [ "$(head -c 8 "$SRC/$f" 2>/dev/null | od -An -tx1 | tr -d ' \n')" = 89504e470d0a1a0a ] && ok "$f" || bad "$SRC/$f tidak ada / bukan PNG"
done
php -l "$CONF" >/dev/null 2>&1 && ok "config valid" || bad "config tidak valid"
tail -n 3 "$CONF" | grep -qF '?>' && bad "config diakhiri '?>', tidak bisa ditambah otomatis"
grep -qF "$M1" "$CONF" && echo "        branding sudah terpasang, akan diperbarui"
echo "        nama baru: $NAME"
[ $NFAIL -eq 0 ] || die "$NFAIL masalah, tidak ada yang diubah"
[ "$MODE" = --check ] && { echo; ok "siap --apply (belum ada yang diubah)"; exit 0; }

hdr "Pasang"
B=$BAK-$(date +%Y%m%d_%H%M%S); install -d -m 700 "$B" || die "folder backup"
cp -p "$CONF" "$B/config.inc.php" || die "backup config"
[ -d "$DIR" ] && cp -a "$DIR" "$B/focus_brand"
ok "backup $B"
abort(){ echo "  → dikembalikan"; restore "$B" && echo "  Tampilan lama aktif lagi. Kirim output ini." || echo "  Pengembalian gagal, backup: $B"; exit 1; }
# nama file memuat hash supaya cache browser/Cloudflare tidak menahan logo lama
L=logo-$(md5sum "$SRC/fis-logo-512.png" | cut -c1-8).png; I=favicon-$(md5sum "$SRC/fis-favicon-256.png" | cut -c1-8).png
rm -rf "$DIR"; install -d -m 755 "$DIR" && install -m 644 "$SRC/fis-logo-512.png" "$DIR/$L" && install -m 644 "$SRC/fis-favicon-256.png" "$DIR/$I" || { echo "salin aset gagal"; abort; }
# halaman kosong di panel baca: salinan watermark bawaan dengan logo Focus
sed "s#url(images/logo.svg)#url($L)#; s#background-size: 30%#background-size: min(30%, 260px)#" "$RC/skins/elastic/watermark.html" > "$DIR/watermark.html"; chmod 644 "$DIR/watermark.html"
grep -qF "url($L)" "$DIR/watermark.html" || { echo "watermark gagal dibuat"; abort; }
strip
cat >> "$CONF" <<PHP
$M1 (setup-webmail-branding.sh)
\$config['product_name'] = '$NAME';
\$config['skin_logo'] = ['*' => 'plugins/focus_brand/$L', '[favicon]' => 'plugins/focus_brand/$I'];
\$config['blankpage_url'] = 'plugins/focus_brand/watermark.html';
$M2
PHP
php -l "$CONF" >/dev/null || { echo "config tidak valid"; abort; }
[ "$(conf product_name)" = "$NAME" ] || { echo "setting tidak terbaca"; abort; }
systemctl reload "$FPM" || { echo "reload $FPM gagal"; abort; }
sleep 2; ok "aset & config"

hdr "Verifikasi"
for h in $HOSTS; do
  b=$(get "$h" /)
  grep -q rcmloginuser <<<"$b" && [[ "$(title "$b")" == "$NAME"* ]] && ok "$h: judul '$(title "$b")'" || bad "$h: halaman login / judul salah ('$(title "$b")')"
  grep -qi 'roundcube webmail' <<<"$b" && bad "$h: tulisan 'Roundcube Webmail' masih ada"
  src=$(logo "$b"); [[ "$src" == *"$L"* ]] || bad "$h: logo masih $src"
  ico=$(grep -oP '<link[^>]*shortcut icon[^>]*>' <<<"$b" | grep -oP 'href="\K[^"]+'); [[ "$ico" == *"$I"* ]] || bad "$h: favicon masih $ico"
  wm=$(grep -oP '"blankpage":"\K[^"]+' <<<"$b" | sed 's#\\/#/#g'); [ -n "$wm" ] || wm=/static.php/plugins/focus_brand/watermark.html
  for u in "$src" "$ico" "$wm" "/static.php/plugins/focus_brand/$L"; do
    [[ "$u" == /* ]] || u="/$u"
    r=$(get "$h" "$u" -o /dev/null -w '%{http_code} %{content_type}')
    [[ "$r" =~ ^200\ (image/png|text/html) ]] && ok "$h: $u → $r" || bad "$h: $u → $r"
  done
done
[ $NFAIL -eq 0 ] || abort
hdr "SELESAI"
echo "  Buka webmail lalu Cmd+Shift+R / Ctrl+Shift+R."
echo "  Kembali: sudo bash $0 --rollback   (backup: $B)"

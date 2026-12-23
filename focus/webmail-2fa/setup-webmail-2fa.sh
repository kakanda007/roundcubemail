#!/bin/bash
# setup-webmail-2fa.sh — plugin verifikasi dua langkah (focus_2fa) untuk Roundcube 1.7.x
#
#   sudo bash setup-webmail-2fa.sh                       # --check (default, READ-ONLY)
#   sudo bash setup-webmail-2fa.sh --apply               # pasang (tidak ada user yang langsung terkena; user aktifkan sendiri)
#   sudo bash setup-webmail-2fa.sh --status              # daftar mailbox yang memakai 2FA / terkunci
#   sudo bash setup-webmail-2fa.sh --reset <alamat>      # HP hilang: matikan 2FA mailbox itu
#   sudo bash setup-webmail-2fa.sh --rollback            # lepas plugin (SEMUA user kembali login dengan password saja)
set -uo pipefail
[ "$EUID" -eq 0 ] || { echo "Jalankan dengan sudo"; exit 1; }
MODE=${1:---check}
HERE=$(cd "$(dirname "$0")" && pwd); SRC=$HERE/plugins/focus_2fa; [ -d "$SRC" ] || SRC=$HERE/../../plugins/focus_2fa   # folder sendiri atau repo git
RC=$(readlink -f "${RC_LINK:-/var/www/roundcube}"); CONF=$RC/config/config.inc.php; DST=$RC/plugins/focus_2fa
DOMAIN=${DOMAIN:-focusolusi.co.id}      # = auth_default_domain di Dovecot
FPM=${FPM:-php8.5-fpm}; WEBUSER=${WEBUSER:-www-data}
HOSTS=${HOSTS:-emailku.focusolusi.co.id emailku.focusolusi.id}; BAK=${BAK:-/root/webmail-2fa-backup}
M1="// >>> focus 2fa"; M2="// <<< focus 2fa"
NFAIL=0
ok(){ echo -e "  \033[1;32mOK\033[0m   $*"; }
warn(){ echo -e "  \033[1;33mWARN\033[0m $*"; }
bad(){ echo -e "  \033[1;31mFAIL\033[0m $*"; NFAIL=$((NFAIL+1)); }
die(){ echo -e "  \033[1;31mFAIL\033[0m $*"; exit 1; }
hdr(){ echo -e "\n\033[1;36m=== $* ===\033[0m"; }
# langsung ke nginx lokal, tidak lewat Cloudflare (captcha)
get(){ if [ -n "${TESTBASE:-}" ]; then curl -s -m 20 "${@:3}" "$TESTBASE$2"; else curl -sk --noproxy '*' -m 20 --resolve "$1:443:127.0.0.1" "${@:3}" "https://$1$2"; fi; }
conf(){ F="$CONF" D="$RC" K="$1" php -r 'error_reporting(0); $d=getenv("D"); define("INSTALL_PATH","$d/"); define("RCUBE_INSTALL_PATH","$d/"); $config=[]; include "$d/config/defaults.inc.php"; chdir("$d/config"); include getenv("F"); $k=getenv("K"); if($k=="dbname"){$u=parse_url($config["db_dsnw"]??""); echo ltrim($u["path"]??"","/");} else {$v=$config[$k]??""; echo is_array($v)?implode(" ",$v):$v;}'; }
strip(){ sed -i "\\#^$M1#,\\#^$M2#d" "$CONF"; }
tool(){ sudo -u "$WEBUSER" php "$DST/bin/focus2fa.php" "$@" --tz="$(timedatectl show -p Timezone --value 2>/dev/null || echo Asia/Jakarta)"; }

[ -f "$CONF" ] || die "$CONF tidak ada"
DB=$(conf dbname); [ -n "$DB" ] || die "nama DB tidak terbaca"

case "$MODE" in
--status) [ -d "$DST" ] || die "belum terpasang"; tool status; exit $? ;;
--reset)  [ -d "$DST" ] || die "belum terpasang"; [ -n "${2:-}" ] || die "pakai: --reset <alamat>"; tool reset "$2"; exit $? ;;
--rollback)
  grep -qF "$M1" "$CONF" || die "plugin tidak aktif di $CONF"
  read -rp "  Semua user akan login dengan password saja. Lanjut? [y/N] " a; [[ "$a" =~ ^[Yy]$ ]] || exit 0
  B=$BAK-$(date +%Y%m%d_%H%M%S); install -d -m 700 "$B" && cp -p "$CONF" "$B/config.inc.php" || die "backup"
  strip; php -l "$CONF" >/dev/null || { cat "$B/config.inc.php" > "$CONF"; die "config tidak valid, dikembalikan"; }
  systemctl reload "$FPM"; rm -rf "$DST"
  ok "plugin dilepas. Data 2FA tetap di tabel focus_2fa ($DB), dipakai lagi kalau --apply dijalankan."; exit 0 ;;
--check|--apply) ;;
*) sed -n 2,8p "$0"; exit 1 ;;
esac

hdr "Cek"
VER=$(grep -oP "RCMAIL_VERSION',\s*'\K[^']+" "$RC/program/include/iniset.php")
[[ "$VER" == 1.7.* ]] && ok "Roundcube $VER" || bad "plugin ini untuk 1.7.x (sekarang $VER)"
for f in focus_2fa.php lib/focus_2fa_totp.php lib/focus_2fa_store.php bin/focus2fa.php localization/id_ID.inc localization/en_US.inc; do php -l "$SRC/$f" >/dev/null 2>&1 || bad "$f tidak ada / tidak valid"; done
[ -s "$SRC/SQL/mysql.sql" ] && [ $NFAIL = 0 ] && ok "file plugin lengkap" || bad "file plugin tidak lengkap"
php -m | grep -qix xmlwriter && ok "xmlwriter ada (kode QR)" || warn "xmlwriter tidak ada: QR tidak tampil, user mengetik kunci manual"
mysql -N -B "$DB" -e 'SELECT COUNT(*) FROM users' >/dev/null 2>&1 && ok "MariaDB, DB $DB" || bad "tidak bisa membuka DB $DB"
if command -v doveconf >/dev/null; then d=$(doveconf -h auth_default_domain 2>/dev/null || doveconf -h auth_default_realm 2>/dev/null)
  [ "$d" = "$DOMAIN" ] && ok "domain bawaan Dovecot = $DOMAIN" || bad "domain bawaan Dovecot '$d' ≠ '$DOMAIN' → jalankan dengan DOMAIN=…"; fi
[ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" = yes ] && ok "jam server sinkron" || warn "jam server tidak terkonfirmasi sinkron (kode bergantung pada jam)"
tail -n 3 "$CONF" | grep -qF '?>' && bad "config diakhiri '?>'"
php -l "$CONF" >/dev/null 2>&1 || bad "config tidak valid"
[ $NFAIL = 0 ] || die "$NFAIL masalah, tidak ada yang diubah"
[ "$MODE" = --apply ] || { echo; ok "siap --apply (belum ada yang diubah)"; exit 0; }

hdr "Pasang"
B=$BAK-$(date +%Y%m%d_%H%M%S); install -d -m 700 "$B" && cp -p "$CONF" "$B/config.inc.php" || die "backup"
[ ! -d "$DST" ] || cp -a "$DST" "$B/focus_2fa"
ok "backup $B"
abort(){ cat "$B/config.inc.php" > "$CONF"; rm -rf "$DST"; [ ! -d "$B/focus_2fa" ] || cp -a "$B/focus_2fa" "$DST"; systemctl reload "$FPM"
  echo "  → dikembalikan seperti semula. Kirim output ini."; exit 1; }
mysql "$DB" < "$SRC/SQL/mysql.sql" || { echo "membuat tabel gagal"; abort; }
rm -rf "$DST"; cp -r "$SRC" "$DST" && chown -R root:root "$DST" && find "$DST" -type d -exec chmod 755 {} + && find "$DST" -type f -exec chmod 644 {} + || { echo "salin gagal"; abort; }
tool status >/dev/null || { echo "plugin tidak bisa membaca tabel"; abort; }
ok "tabel & file plugin"
LD=$(conf log_dir); ERR=${LD:-$RC/logs/}; ERR=${ERR%/}/errors.log; E0=$(stat -c %s "$ERR" 2>/dev/null || echo 0)
strip
printf "%s (setup-webmail-2fa.sh)\n\$config['plugins'][] = 'focus_2fa';\n\$config['focus_2fa_default_domain'] = '%s';\n%s\n" "$M1" "$DOMAIN" "$M2" >> "$CONF"
php -l "$CONF" >/dev/null && [[ " $(conf plugins) " == *" focus_2fa "* ]] && [ "$(conf focus_2fa_default_domain)" = "$DOMAIN" ] || { echo "config tidak terbaca"; abort; }
systemctl reload "$FPM" || abort; sleep 2

hdr "Verifikasi"
for h in $HOSTS; do
  b=$(get "$h" / -w '\n%{http_code}'); [ "$(tail -1 <<<"$b")" = 200 ] && grep -q rcmloginuser <<<"$b" && ok "$h: halaman login normal" || bad "$h: halaman login bermasalah"
  r=$(get "$h" /static.php/plugins/focus_2fa/skins/elastic/focus_2fa.css -o /dev/null -w '%{http_code}'); [ "$r" = 200 ] || bad "$h: CSS plugin → $r"
  for p in focus_2fa.php bin/focus2fa.php SQL/mysql.sql; do r=$(get "$h" "/static.php/plugins/focus_2fa/$p" -o /dev/null -w '%{http_code}'); [[ "$r" =~ ^40[34]$ ]] || bad "$h: $p bisa dibuka dari web ($r)"; done
done
NEW=$(tail -c +$((E0+1)) "$ERR" 2>/dev/null | grep -iE 'focus_2fa|PHP (Fatal|Parse|Error)|DB Error' | head -3)
[ -z "$NEW" ] && ok "tidak ada error baru" || { bad "error baru di $ERR:"; cut -c1-300 <<<"$NEW"; }
[ $NFAIL = 0 ] || abort
hdr "SELESAI"
echo "  Aktifkan di akunmu dulu: Settings → Two-step verification."
echo "  HP hilang: sudo bash $0 --reset <alamat>"

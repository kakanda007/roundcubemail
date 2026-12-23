#!/bin/bash
# setup-webmail-tema.sh — pasang tema Focus Panel & Focus Ringkas di Roundcube 1.7.x
#
#   sudo bash setup-webmail-tema.sh                          # --check (default, READ-ONLY)
#   sudo bash setup-webmail-tema.sh --apply                  # pasang sebagai PILIHAN (tampilan user tidak berubah)
#   sudo bash setup-webmail-tema.sh --default focus_panel    # jadikan tema bawaan (juga: focus_ringkas, elastic)
#   sudo bash setup-webmail-tema.sh --force focus_panel      # WAJIB untuk semua user, pilihan tema di Settings hilang
#   sudo bash setup-webmail-tema.sh --rollback               # lepas kedua tema, kembali ke tema bawaan lama
#
# Tema bawaan berlaku untuk halaman login dan user yang belum pernah memilih tema sendiri.
# --force tidak mengubah database: jalankan --default lagi, pilihan tiap user kembali seperti semula.
set -uo pipefail
[ "$EUID" -eq 0 ] || { echo "Jalankan dengan sudo"; exit 1; }
MODE=${1:---check}; DEF=${2:-}
SRC=$(cd "$(dirname "$0")" && pwd)/skins; [ -d "$SRC" ] || SRC=$(cd "$(dirname "$0")/../.." && pwd)/skins   # folder sendiri atau repo git
RC=$(readlink -f "${RC_LINK:-/var/www/roundcube}"); CONF=$RC/config/config.inc.php
FPM=${FPM:-php8.5-fpm}; HOSTS=${HOSTS:-emailku.focusolusi.co.id emailku.focusolusi.id}; BAK=${BAK:-/root/webmail-tema-backup}
SKINS="focus_panel focus_ringkas"
M1="// >>> focus tema"; M2="// <<< focus tema"
NFAIL=0
ok(){ echo -e "  \033[1;32mOK\033[0m   $*"; }
bad(){ echo -e "  \033[1;31mFAIL\033[0m $*"; NFAIL=$((NFAIL+1)); }
die(){ echo -e "  \033[1;31mFAIL\033[0m $*"; exit 1; }
hdr(){ echo -e "\n\033[1;36m=== $* ===\033[0m"; }
# langsung ke nginx lokal, tidak lewat Cloudflare (captcha)
get(){ if [ -n "${TESTBASE:-}" ]; then curl -s -m 20 "${@:3}" "$TESTBASE$2"; else curl -sk --noproxy '*' -m 20 --resolve "$1:443:127.0.0.1" "${@:3}" "https://$1$2"; fi; }
conf(){ F="$CONF" D="$RC" K="$1" php -r 'error_reporting(0); $d=getenv("D"); define("INSTALL_PATH","$d/"); define("RCUBE_INSTALL_PATH","$d/"); $config=[]; include "$d/config/defaults.inc.php"; chdir("$d/config"); include getenv("F"); $v=$config[getenv("K")]??""; echo is_array($v)?implode(" ",$v):$v;'; }
strip(){ sed -i "\\#^$M1#,\\#^$M2#d" "$CONF"; }
backup(){ B=$BAK-$(date +%Y%m%d_%H%M%S); install -d -m 700 "$B" && cp -p "$CONF" "$B/config.inc.php" || die "backup gagal"; for s in $SKINS; do [ ! -d "$RC/skins/$s" ] || cp -a "$RC/skins/$s" "$B/"; done; ok "backup $B"; }
abort(){ cat "$B/config.inc.php" > "$CONF"; for s in $SKINS; do rm -rf "$RC/skins/$s"; [ ! -d "$B/$s" ] || cp -a "$B/$s" "$RC/skins/$s"; done
  systemctl reload "$FPM"; echo "  → dikembalikan seperti semula (backup: $B). Kirim output ini."; exit 1; }
login_ok(){ # $1 = tema yang harus dipakai halaman login
  local h b css r; for h in $HOSTS; do b=$(get "$h" /)
    css=$(grep -oP 'href="\K[^"]*/styles/styles[^"]*' <<<"$b" | head -1)
    grep -q rcmloginuser <<<"$b" && [[ "$css" == *"skins/$1/"* ]] && ok "$h: halaman login memakai $1" || { bad "$h: halaman login salah (css: ${css:-tidak ada})"; continue; }
    [[ "$css" == /* ]] || css="/$css"; r=$(get "$h" "$css" -o /dev/null -w '%{http_code} %{content_type}'); [[ "$r" == 200\ text/css* ]] || bad "$h: $css → $r"
  done; }

[ -f "$CONF" ] || die "$CONF tidak ada"
VER=$(grep -oP "RCMAIL_VERSION',\s*'\K[^']+" "$RC/program/include/iniset.php")

case "$MODE" in
--check|--apply)
  hdr "Cek"
  echo "        Roundcube $VER ($RC), tema bawaan: $(conf skin)"
  [[ "$VER" == 1.7.* ]] && ok "versi 1.7.x" || bad "tema ini untuk 1.7.x"
  [ -f "$RC/skins/elastic/meta.json" ] && ok "skin elastic ada" || bad "skin elastic tidak ada"
  for s in $SKINS; do [ -s "$SRC/$s/meta.json" ] && [ -s "$SRC/$s/styles/styles.css" ] && [ -s "$SRC/$s/styles/styles.min.css" ] && ok "file $s lengkap" || bad "file $s tidak lengkap di $SRC"; done
  cmp -s <(grep -v focus.js "$SRC/focus_ringkas/templates/includes/footer.html") "$RC/skins/elastic/templates/includes/footer.html" && ok "footer.html cocok dengan Elastic $VER" || bad "footer.html Elastic berbeda, tema perlu disesuaikan"
  A=$(conf skins_allowed); if [ -n "$A" ]; then for s in $SKINS; do [[ " $A " == *" $s "* ]] || bad "skins_allowed di config tidak memuat $s"; done; fi
  php -l "$CONF" >/dev/null 2>&1 && ok "config valid" || bad "config tidak valid"
  [ $NFAIL = 0 ] || die "$NFAIL masalah, tidak ada yang diubah"
  [ "$MODE" = --apply ] || { echo; ok "siap --apply (belum ada yang diubah)"; exit 0; }
  hdr "Pasang"; backup
  for s in $SKINS; do rm -rf "$RC/skins/$s"; cp -r "$SRC/$s" "$RC/skins/$s" && chown -R root:root "$RC/skins/$s" && find "$RC/skins/$s" -type d -exec chmod 755 {} + && find "$RC/skins/$s" -type f -exec chmod 644 {} + || { echo "salin $s gagal"; abort; }; done
  for h in $HOSTS; do for u in focus_panel/styles/styles.min.css focus_ringkas/styles/styles.min.css focus_ringkas/focus.js focus_panel/thumbnail.png focus_ringkas/thumbnail.png; do
    r=$(get "$h" "/static.php/skins/$u" -o /dev/null -w '%{http_code}'); [ "$r" = 200 ] || bad "$h: $u → $r"; done; done
  [ $NFAIL = 0 ] && ok "file tema bisa dibuka dari web" ; login_ok "$(conf skin)"
  [ $NFAIL = 0 ] || abort
  hdr "SELESAI"; echo "  Coba: Settings → Preferences → User Interface → Interface skin → Save."
  echo "  Jadikan bawaan: sudo bash $0 --default focus_panel" ;;
--default|--force)
  [[ "$DEF" =~ ^(focus_panel|focus_ringkas|elastic)$ ]] || die "pilih: focus_panel, focus_ringkas, atau elastic"
  [ -f "$RC/skins/$DEF/meta.json" ] || die "$DEF belum terpasang, jalankan --apply dulu"
  hdr "Tema $([ "$MODE" = --force ] && echo "wajib semua user" || echo bawaan): $(conf skin) → $DEF"; backup; strip
  tail -n 3 "$CONF" | grep -qF '?>' && { echo "config diakhiri '?>'"; abort; }
  { printf "%s (setup-webmail-tema.sh)\n\$config['skin'] = '%s';\n" "$M1" "$DEF"
    [ "$MODE" = --default ] || printf "\$config['dont_override'][] = 'skin';\n"
    printf "%s\n" "$M2"; } >> "$CONF"
  php -l "$CONF" >/dev/null && [ "$(conf skin)" = "$DEF" ] || { echo "config tidak terbaca"; abort; }
  [ "$MODE" = --default ] || [[ " $(conf dont_override) " == *" skin "* ]] || { echo "kunci tema tidak terbaca"; abort; }
  systemctl reload "$FPM" || abort; sleep 2; login_ok "$DEF"; [ $NFAIL = 0 ] || abort
  if [ "$MODE" = --force ]; then echo "  Semua user memakai $DEF mulai halaman berikutnya yang dibuka."; echo "  Buka lagi pilihannya: sudo bash $0 --default $DEF"
  else echo "  User yang pernah memilih tema sendiri tetap memakai pilihannya."; fi ;;
--rollback)
  hdr "Lepas tema"; backup; strip; php -l "$CONF" >/dev/null || abort
  for s in $SKINS; do rm -rf "$RC/skins/$s"; done
  systemctl reload "$FPM"; sleep 2; login_ok "$(conf skin)"; [ $NFAIL = 0 ] || die "cek halaman login"
  echo "  User yang memilih tema Focus otomatis memakai tema bawaan." ;;
*) sed -n 2,10p "$0"; exit 1 ;;
esac

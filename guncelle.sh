#!/usr/bin/env bash
# Pusula sunucusunu güvenle günceller (yedek alır, sağlık kontrolü yapar, bozulursa geri alır).
#   sudo bash guncelle.sh sunucu.zip site.zip   → elindeki zip'leri uygular (biri yeterli)
#   sudo bash guncelle.sh github                → GitHub'daki son sürümü indirip uygular (yalnız değiştiyse)
#   sudo bash guncelle.sh otomatik              → 10 dakikada bir "github" modunu çalıştıran zamanlayıcıyı kurar
#   sudo bash guncelle.sh otomatik-kapat        → zamanlayıcıyı kaldırır
# .env ve data/ klasörüne asla dokunmaz. Özel depo için .env içine GH_TOKEN=... ekle.
set -u
APP="${APP:-/opt/pusula}"; REPO="${REPO:-lionnhann/Pusula}"; BRANCH="${BRANCH:-main}"
RESTART="${RESTART_CMD:-systemctl restart pusula}"; HEALTH="${HEALTH_URL:-http://127.0.0.1:3000/api/health}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
say(){ echo "[guncelle] $*"; }
fail(){ echo "[guncelle] HATA: $*" >&2; exit 1; }
[ -d "$APP" ] || fail "$APP bulunamadı"
cd "$APP" || exit 1
[ -f .env ] && GH_TOKEN="${GH_TOKEN:-$(grep -E '^GH_TOKEN=' .env | head -1 | cut -d= -f2-)}"

modu="${1:-}"
case "$modu" in
 otomatik)
  cp "$0" "$APP/guncelle.sh" 2>/dev/null || true
  cat > /etc/systemd/system/pusula-guncelle.service <<UNIT
[Unit]
Description=Pusula otomatik güncelleme
[Service]
Type=oneshot
ExecStart=/usr/bin/env bash $APP/guncelle.sh github
UNIT
  cat > /etc/systemd/system/pusula-guncelle.timer <<UNIT
[Unit]
Description=Pusula otomatik güncelleme zamanlayıcısı
[Timer]
OnBootSec=3min
OnUnitActiveSec=10min
Persistent=true
[Install]
WantedBy=timers.target
UNIT
  systemctl daemon-reload && systemctl enable --now pusula-guncelle.timer && say "Otomatik güncelleme açık (10 dakikada bir). Kapatmak: guncelle.sh otomatik-kapat"; exit 0;;
 otomatik-kapat)
  systemctl disable --now pusula-guncelle.timer 2>/dev/null; rm -f /etc/systemd/system/pusula-guncelle.{service,timer}; systemctl daemon-reload; say "Otomatik güncelleme kapatıldı."; exit 0;;
esac

SRV=""; SITE=""
if [ "$modu" = "github" ]; then
  H=(); [ -n "${GH_TOKEN:-}" ] && H=(-H "Authorization: Bearer $GH_TOKEN")
  son="$(curl -fsS "${H[@]}" -H "Accept: application/vnd.github.sha" "https://api.github.com/repos/$REPO/commits/$BRANCH" 2>/dev/null)" || fail "GitHub'a ulaşılamadı (özel depo ise .env içine GH_TOKEN ekle)"
  [ ${#son} -ge 7 ] || fail "GitHub sürüm numarası okunamadı"
  [ "$(cat "$APP/.son-surum" 2>/dev/null)" = "$son" ] && { say "Zaten güncel ($son)"; exit 0; }
  curl -fsSL "${H[@]}" "https://codeload.github.com/$REPO/tar.gz/refs/heads/$BRANCH" -o "$TMP/r.tgz" || fail "İndirme başarısız"
  mkdir "$TMP/r" && tar xzf "$TMP/r.tgz" -C "$TMP/r" --strip-components=1 || fail "Arşiv açılamadı"
  for d in . sv server sunucu; do [ -f "$TMP/r/$d/server.js" ] && SRV="$TMP/r/$d" && break; done
  for d in public si site; do [ -f "$TMP/r/$d/index.html" ] && SITE="$TMP/r/$d" && break; done
  [ -z "$SITE" ] && [ -f "$TMP/r/index.html" ] && SITE="$TMP/r"
  [ -n "$SRV$SITE" ] || fail "Depoda server.js ya da index.html bulunamadı; hiçbir şey değiştirilmedi"
  say "Bulundu → sunucu: ${SRV:-yok}  site: ${SITE:-yok}"
else
  [ $# -ge 1 ] || fail "Kullanım: guncelle.sh sunucu.zip site.zip | github | otomatik"
  for z in "$@"; do [ -f "$z" ] || fail "$z yok"; unzip -tq "$z" >/dev/null || fail "$z bozuk"
    n="$(unzip -Z1 "$z" | head -300)"
    if echo "$n" | grep -qx "server.js"; then mkdir "$TMP/s" && unzip -q "$z" -d "$TMP/s" && SRV="$TMP/s"
    elif echo "$n" | grep -qx "index.html"; then mkdir "$TMP/w" && unzip -q "$z" -d "$TMP/w" && SITE="$TMP/w"
    else fail "$z ne sunucu ne site zip'i gibi"; fi; done
fi

# yedek (kod ve site; .env ve data hariç)
mkdir -p "$APP/data/kod-yedek"; Y="$APP/data/kod-yedek/kod-$(date +%Y%m%d-%H%M%S).tgz"
tar czf "$Y" --exclude=./data --exclude=./node_modules --exclude=./.env -C "$APP" . 2>/dev/null || fail "Yedek alınamadı"
ls -1t "$APP"/data/kod-yedek/kod-*.tgz 2>/dev/null | tail -n +6 | xargs -r rm -f
say "Yedek: $Y"

uygula(){ # kaynak hedef [hariç...]
  local s="$1" t="$2"; shift 2; mkdir -p "$t"
  (cd "$s" && tar cf - --exclude=./.env --exclude=./data --exclude=./node_modules --exclude='*.db' . ) | tar xf - -C "$t"; }
[ -n "$SRV" ] && uygula "$SRV" "$APP"
[ -n "$SITE" ] && uygula "$SITE" "$APP/public"
[ -n "$SRV$SITE" ] && chown -R pusula:pusula "$APP" 2>/dev/null
[ -n "$SRV" ] && { node --check "$APP/server.js" || { say "server.js bozuk, geri alınıyor"; tar xzf "$Y" -C "$APP"; fail "sunucu dosyası geçersiz"; }; }

[ -n "$SRV" ] && { say "Servis yeniden başlatılıyor"; $RESTART; sleep 4; }
if [ -n "$SRV" ] || true; then
  ok=""; for i in 1 2 3 4 5 6; do curl -fsS "$HEALTH" 2>/dev/null | grep -q '"ok":true' && ok=1 && break; sleep 2; done
  if [ -z "$ok" ] && [ -n "$SRV" ]; then say "Sağlık kontrolü başarısız, eski sürüme dönülüyor"; tar xzf "$Y" -C "$APP"; chown -R pusula:pusula "$APP" 2>/dev/null; $RESTART; fail "Güncelleme geri alındı"; fi
fi
[ "$modu" = "github" ] && echo "$son" > "$APP/.son-surum"
say "Tamam. $(curl -fsS "$HEALTH" 2>/dev/null | head -c 160)"

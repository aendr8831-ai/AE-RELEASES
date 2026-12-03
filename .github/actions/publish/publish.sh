#!/usr/bin/env bash
# Pubblica i file di una versione su AE-RELEASES. Ordine pensato per non lasciare mai
# apps/<APP>.json puntato a file mancanti: 1) carica i file nuovi, 2) aggiorna il json,
# 3) toglie i file delle versioni precedenti.
set -euo pipefail

if [ -z "${GH_TOKEN:-}" ]; then
  echo "::error::Manca il secret AE_RELEASES_TOKEN (token con Contents in scrittura su AE-RELEASES)"
  exit 1
fi
VC="${TAG##*.}"
case "$VC" in ''|*[!0-9]*) echo "::error::Tag $TAG non nel formato v1.0.N"; exit 1;; esac
MAC="${MAC:-}"
[ -n "$APK$ZIP$MAC" ] || { echo "::error::Nessun file da pubblicare"; exit 1; }

WORK="$(mktemp -d)"

# Release fissa con tag <APP> (creata alla prima pubblicazione).
if ! gh release view "$APP" -R "$REPO" >/dev/null 2>&1; then
  gh release create "$APP" -R "$REPO" --title "$APP" \
    --notes "File dell'ultima versione di $APP. Li aggiorna la CI: non modificarli a mano." >&2
fi

asset() { # <file> <nome pubblicato> → json dell'asset
  local src="$1" name="$2"
  [ -f "$src" ] || { echo "::error::File $src non trovato"; exit 1; }
  cp "$src" "$WORK/$name"
  gh release upload "$APP" "$WORK/$name" -R "$REPO" --clobber >&2
  jq -n --arg name "$name" \
        --arg url "https://github.com/$REPO/releases/download/$APP/$name" \
        --arg sha "$(sha256sum "$WORK/$name" | cut -d' ' -f1)" \
        --argjson size "$(stat -c%s "$WORK/$name")" \
        '{name: $name, url: $url, sha256: $sha, size: $size}'
}

APK_JSON=null
ZIP_JSON=null
MAC_JSON=null
KEEP=()
if [ -n "$APK" ]; then APK_JSON="$(asset "$APK" "$APP-$TAG.apk")"; KEEP+=("$APP-$TAG.apk"); fi
if [ -n "$ZIP" ]; then ZIP_JSON="$(asset "$ZIP" "$APP-$TAG-win-x64.zip")"; KEEP+=("$APP-$TAG-win-x64.zip"); fi
# La voce mac porta anche tag e versionCode dello zip: una release senza zip Mac (codice desktop
# invariato, job Mac saltato) tiene lo zip Mac precedente e AE-UPDATER per Mac non vede aggiornamenti.
if [ -n "$MAC" ]; then
  MAC_JSON="$(asset "$MAC" "$APP-$TAG-mac-arm64.zip" | jq --arg tag "$TAG" --argjson vc "$VC" '. + {tag: $tag, versionCode: $vc}')"
  KEEP+=("$APP-$TAG-mac-arm64.zip")
fi

# apps/<APP>.json nel ramo main (più workflow possono pubblicare insieme: push con riprova).
git clone --depth 1 "https://ae-ci:${GH_TOKEN}@github.com/$REPO.git" "$WORK/repo" >&2
cd "$WORK/repo"
git config user.name "AE-CI"
git config user.email "ae-ci@users.noreply.github.com"
mkdir -p apps
if [ -z "$MAC" ] && [ -f "apps/$APP.json" ]; then
  MAC_JSON="$(jq -c '.mac // null' "apps/$APP.json")"
  if [ "$MAC_JSON" != null ]; then
    # zip Mac di una versione precedente: resta pubblicato
    MAC_JSON="$(jq -c --arg tag "$(jq -r .tag "apps/$APP.json")" --argjson vc "$(jq .versionCode "apps/$APP.json")" \
      '{tag: $tag, versionCode: $vc} + .' <<<"$MAC_JSON")"
    KEEP+=("$(jq -r .name <<<"$MAC_JSON")")
    echo "Zip Mac invariato: resta $(jq -r .name <<<"$MAC_JSON")"
  fi
fi
jq -n --arg app "$APP" --arg tag "$TAG" --argjson vc "$VC" \
      --argjson apk "$APK_JSON" --argjson win "$ZIP_JSON" --argjson mac "$MAC_JSON" \
      '{name: $app, tag: $tag, versionCode: $vc, apk: $apk, windows: $win, mac: $mac}
       | with_entries(select(.value != null))' > "apps/$APP.json"
cat "apps/$APP.json"
git add "apps/$APP.json"
if git diff --cached --quiet; then
  echo "apps/$APP.json invariato"
else
  git commit -q -m "$APP $TAG"
  for i in 1 2 3 4 5 6; do
    if git push -q origin HEAD:main; then break; fi
    [ "$i" = 6 ] && { echo "::error::Push di apps/$APP.json non riuscito"; exit 1; }
    sleep $((RANDOM % 5 + 2))
    git pull -q --rebase origin main
  done
fi

# Toglie i file delle versioni precedenti.
gh release view "$APP" -R "$REPO" --json assets -q '.assets[].name' | while read -r name; do
  keep=0
  for k in "${KEEP[@]}"; do [ "$name" = "$k" ] && keep=1; done
  if [ "$keep" = 0 ]; then
    echo "Tolgo $name"
    gh release delete-asset "$APP" "$name" -R "$REPO" -y >&2
  fi
done
echo "Pubblicato $APP $TAG su $REPO"

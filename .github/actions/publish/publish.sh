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

# Funziona sia su Linux sia sul Mac (runner self-hosted dal 13/12/2026): niente sha256sum né stat -c.
sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
size() { wc -c < "$1" | tr -d ' '; }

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
        --arg sha "$(sha256 "$WORK/$name")" \
        --argjson size "$(size "$WORK/$name")" \
        '{name: $name, url: $url, sha256: $sha, size: $size}'
}

APK_JSON=null
ZIP_JSON=null
MAC_JSON=null
KEEP=()
if [ -n "$APK" ]; then APK_JSON="$(asset "$APK" "$APP-$TAG.apk")"; KEEP+=("$APP-$TAG.apk"); fi
# Anche la voce windows porta tag e versionCode propri: una release senza zip Windows (es. AE-UPDATER,
# il cui zip Windows si fa solo quando cambia il codice desktop) tiene lo zip Windows precedente.
if [ -n "$ZIP" ]; then
  ZIP_JSON="$(asset "$ZIP" "$APP-$TAG-win-x64.zip" | jq --arg tag "$TAG" --argjson vc "$VC" '. + {tag: $tag, versionCode: $vc}')"
  KEEP+=("$APP-$TAG-win-x64.zip")
fi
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
# Zip non rifatto in questa versione: resta pubblicato quello precedente, con la sua versione.
tieni() { # <voce: windows|mac> → json della voce precedente (o null)
  local key="$1" j
  [ -f "apps/$APP.json" ] || { echo null; return; }
  j="$(jq -c --arg k "$key" '.[$k] // null' "apps/$APP.json")"
  [ "$j" = null ] && { echo null; return; }
  jq -c --arg tag "$(jq -r .tag "apps/$APP.json")" --argjson vc "$(jq .versionCode "apps/$APP.json")" \
    '{tag: $tag, versionCode: $vc} + .' <<<"$j"
}
if [ -z "$MAC" ]; then
  MAC_JSON="$(tieni mac)"
  if [ "$MAC_JSON" != null ]; then KEEP+=("$(jq -r .name <<<"$MAC_JSON")"); echo "Zip Mac invariato: resta $(jq -r .name <<<"$MAC_JSON")"; fi
fi
if [ -z "$ZIP" ]; then
  ZIP_JSON="$(tieni windows)"
  if [ "$ZIP_JSON" != null ]; then KEEP+=("$(jq -r .name <<<"$ZIP_JSON")"); echo "Zip Windows invariato: resta $(jq -r .name <<<"$ZIP_JSON")"; fi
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

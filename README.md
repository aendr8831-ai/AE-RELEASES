# AE-RELEASES

Eseguibili pubblici della **suite AE** (APK Android, zip Windows e zip Mac Apple Silicon). Il codice delle app è nei
repository privati: qui arrivano solo i file pronti, caricati dalla CI di ogni app.

AE-UPDATER (Android e Windows) legge questo repository **senza token**.

## Contenuto
- `apps.json`: registro delle app (nome, pacchetto Android, vecchi pacchetti). Per aggiungere
  un'app alla suite si aggiunge qui.
- `apps/<APP>.json`: ultima versione di ogni app, scritto dalla CI. Esempio:
  ```json
  {
    "name": "AE-MEC", "tag": "v1.0.8", "versionCode": 8,
    "apk":     { "name": "AE-MEC-v1.0.8.apk", "url": "…", "sha256": "…", "size": 5242880 },
    "windows": { "name": "AE-MEC-v1.0.8-win-x64.zip", "url": "…", "sha256": "…", "size": 117440512 }
  }
  ```
  `windows` c'è solo per le app con versione Windows. `mac` (`<APP>-v1.0.N-mac-arm64.zip`) c'è solo per le app con versione Mac (dal 02/12/2026: AE-UPDATER, AE-SCAN) e ha `tag` e `versionCode` propri: se una release esce senza zip Mac (codice desktop invariato) resta quello precedente.
- Release con tag `<APP>` (una per app): contiene solo i file dell'ultima versione.
- `.github/actions/publish`: azione usata dai workflow delle app per pubblicare qui. Funziona su Linux e sul Mac.
  Senza `zip` o senza `mac` tiene lo zip precedente, con `tag` e `versionCode` propri nella voce.
- `.github/actions/win-exe`: icona e dati di versione nell'exe Windows di un'app Electron compilata sul Mac (resedit,
  senza Wine). Dal 13/12/2026 le build girano sul Mac di Alex (runner self-hosted).

## Uso nei workflow delle app
```yaml
- uses: aendr8831-ai/AE-RELEASES/.github/actions/publish@main
  with:
    app: AE-MEC
    tag: v1.0.${{ github.run_number }}
    apk: out/AE-MEC.apk
    zip: out/AE-MEC-win-x64.zip   # solo se c'è la versione Windows
    mac: out/AE-SCAN-mac-arm64.zip   # solo se c'è la versione Mac
    token: ${{ secrets.AE_RELEASES_TOKEN }}
```
`AE_RELEASES_TOKEN`: token fine-grained con Contents in lettura e scrittura **solo** su
AE-RELEASES, salvato con lo stesso nome nei secrets di ogni repository delle app.

Non modificare a mano `apps/` né le release: li aggiorna la CI.

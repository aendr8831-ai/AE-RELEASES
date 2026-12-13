// Mette icona e dati di versione in un .exe Windows senza Wine (solo JavaScript).
// Uso: node icona-exe.mjs <file.exe> <icona.ico> <nome> <versione> [autore]
import fs from 'node:fs';
import * as ResEdit from 'resedit';
import * as PELibrary from 'pe-library';

const [exePath, icoPath, nome, versione = '1.0.0', autore = 'AEndr'] = process.argv.slice(2);
const exe = PELibrary.NtExecutable.from(fs.readFileSync(exePath), { ignoreCert: true });
const res = PELibrary.NtExecutableResource.from(exe);

// Icona: sostituisce il gruppo d'icone principale dell'exe
const ico = ResEdit.Data.IconFile.from(fs.readFileSync(icoPath));
const gruppi = ResEdit.Resource.IconGroupEntry.fromEntries(res.entries);
const id = gruppi.length ? gruppi[0].id : 1;
const lang = gruppi.length ? gruppi[0].lang : 1033;
ResEdit.Resource.IconGroupEntry.replaceIconsForResource(
  res.entries, id, lang, ico.icons.map((i) => i.data));

// Dati di versione (Proprietà → Dettagli in Esplora file)
const vi = ResEdit.Resource.VersionInfo.fromEntries(res.entries)[0]
  ?? ResEdit.Resource.VersionInfo.createEmpty();
const [a, b, c] = versione.split('.').map(Number);
vi.setFileVersion(a, b, c, 0, 1033);
vi.setProductVersion(a, b, c, 0, 1033);
vi.setStringValues({ lang: 1033, codepage: 1200 }, {
  FileDescription: nome, ProductName: nome, InternalName: nome,
  OriginalFilename: `${nome}.exe`, FileVersion: versione, ProductVersion: versione,
  // Senza questi restano quelli dell'exe di Electron ("GitHub, Inc.")
  CompanyName: autore, LegalCopyright: `Copyright © ${new Date().getFullYear()} ${autore}`,
});
vi.outputToResourceEntries(res.entries);

res.outputResource(exe);
fs.writeFileSync(exePath, Buffer.from(exe.generate()));
console.log(`ok: ${exePath} → icona ${ico.icons.length} formati, ${nome} ${versione}`);

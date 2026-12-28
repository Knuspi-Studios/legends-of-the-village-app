#!/usr/bin/env node
// AltStore-Source aktualisieren, damit AltStore das Update anzeigt.
// Aufruf:
//   node scripts/update-source.mjs <version> <downloadURL> [ipaDatei] [beschreibung] [buildVersion]
// Beispiel:
//   node scripts/update-source.mjs 1.0.1 https://github.com/USER/REPO/releases/download/v1.0.1/Legends-of-the-Village-1.0.1.ipa ./Legends-of-the-Village-1.0.1.ipa "Bugfixes" 5
// buildVersion = CFBundleVersion aus der IPA (GitHub-Actions-Run-Nummer).
// Sie muss zur IPA passen, sonst erkennt AltStore das Update nicht sicher.
import { readFileSync, writeFileSync, statSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const [version, downloadURL, ipaPath, description, buildVersion] = process.argv.slice(2);
if (!version || !downloadURL) {
  console.error('Aufruf: node scripts/update-source.mjs <version> <downloadURL> [ipaDatei] [beschreibung] [buildVersion]');
  process.exit(1);
}

const sourcePath = join(dirname(fileURLToPath(import.meta.url)), '..', 'altstore', 'source.json');
const source = JSON.parse(readFileSync(sourcePath, 'utf8'));
const app = source.apps[0];

const size = ipaPath && existsSync(ipaPath) ? statSync(ipaPath).size : 0;
const entry = {
  version,
  date: new Date().toISOString().slice(0, 10),
  localizedDescription: description || `Version ${version}`,
  downloadURL,
  size,
  minOSVersion: '14.0',
};
if (buildVersion) entry.buildVersion = String(buildVersion);

app.name = 'Legends Village';
// Icon liegt im selben Release wie die IPA.
app.iconURL = downloadURL.replace(/\/[^/]+$/, '/icon-512.png');
source.iconURL = app.iconURL;

app.versions = [entry, ...app.versions.filter((v) => v.version !== version)];
writeFileSync(sourcePath, JSON.stringify(source, null, 2) + '\n');
console.log(`Source aktualisiert: ${app.name} ${version} Build ${entry.buildVersion || '?'} (${size} Bytes)`);
console.log('Jetzt source.json auf den Host hochladen (gleiche URL wie immer), dann zeigt AltStore das Update.');

### BackstopJS – Visual Regression POC

Prototype de régression visuelle (prod vs staging) avec:

- BackstopJS
- Puppeteer
- Baselines stockées sur S3
- Script bash 1-commande pour exécuter un run complet

### Commandes

- `npm install`
- `npm run vr:run`
- `npm run vr:run -- --update-reference`
- `npm run vr:test`
- `npm run reference`
- `npm run test`
- `npm run approve`
- `npm run s3:pull`
- `npm run s3:push:reference`
- `npm run s3:push:run`

Les rapports sont uploadés sur S3 et accessibles via URL publique.

### Usage avancé: multi-sites

Comparez plusieurs sites (hosts) contre une ou plusieurs `referenceUrl` dans un même run. Les sites sont définis en dur dans `scripts/sites.json`.

- **pairs**: liste `siteKey=referenceUrl` séparée par des virgules
- (Option legacy) **reference-url** + **sites**: une seule `referenceUrl` et une liste de `siteKey` (ou `name=host`)

Exemples:

- Plusieurs références différentes par site (préféré):

```
npm run vr:run -- --pairs=site1=https://dimensionexpedition.com/fr/,site2=https://foobar.com/fr/
```

- Mettre à jour les références puis tester (avec pairs):

```
npm run vr:run -- --update-reference --pairs=site1=https://dimensionexpedition.com/fr/,site2=https://foobar.com/fr/
```

- Legacy: une référence pour plusieurs sites (sites connus par `scripts/sites.json`):

```
npm run vr:run -- --reference-url=https://dimensionexpedition.com/fr/ --sites=site5
```

- Legacy: une référence pour plusieurs sites (paires explicites `name=host`):

```
npm run vr:run -- --reference-url=https://dimensionexpedition.com/fr/ --sites=siteA=siteA.staging.turbo.powergo.ca,siteB=siteB.staging.turbo.powergo.ca
```

Notes:

- Le chemin (ex: `/fr/`) et la query de chaque `referenceUrl` sont conservés et appliqués au host du `siteKey` correspondant.
- Les scénarios générés seront labellisés `siteKey-Home` (un par site).

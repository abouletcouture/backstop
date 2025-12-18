cat <<EOF > README.md

# BackstopJS – Visual Regression POC

Prototype de régression visuelle (prod vs staging) avec :

- BackstopJS
- Puppeteer
- Baselines stockées sur S3
- Script bash 1-commande pour exécuter un run complet

## Commandes

- \`npm install\`
- \`npm run vr:run\`
- \`npm run vr:run -- --update-reference\`

Les rapports sont uploadés sur S3 et accessibles via URL publique.
EOF

# Déployer ce site sur Vercel

Le site est **statique et sans build** : un seul fichier (`index.html`, CSS et JS
inclus), zéro dépendance, zéro image externe. Le déploiement tient en trois
réglages dans le tableau de bord Vercel.

## Étapes

1. **Importer le dépôt** : sur [vercel.com/new](https://vercel.com/new), importer
   `Vitalcheffe/wave-hunt` depuis GitHub.
2. **Root Directory** : régler le répertoire racine sur **`site/`** (champ
   « Root Directory », ou via *Project → Settings → General → Root Directory*).
3. **Framework Preset** : **Other**. **Build Command** : laisser vide.
   **Output Directory** : `.` (le répertoire racine `site/` lui-même).
4. Déployer. Vercel sert `site/index.html` à `/` et `site/robots.txt` à
   `/robots.txt`.

Le fichier `site/vercel.json` (lu depuis le répertoire racine sélectionné)
active `cleanUrls` : `index.html` est servi comme `/`, sans suffixe `.html`
sur les futurs sous-chemins.

## Après le déploiement

- Ajouter l'URL publique de l'expérience Roblox dans les deux boutons
  « Jouer sur Roblox » du fichier `index.html` (placeholder `roblox.com`).
- Aucune variable d'environnement, aucun secret, aucune donnée collectée :
  la page ne contient ni analytics, ni requête réseau.

## Local

```bash
python3 -m http.server 8901 --directory site
# ouvrir http://localhost:8901
```

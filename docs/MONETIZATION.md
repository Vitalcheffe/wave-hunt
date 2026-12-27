# WAVE HUNT — Guide de monétisation

## Vue d'ensemble

Le jeu embarque déjà toute la tuyauterie : **4 gamepasses** et **3 produits développeur**, prêts à
recevoir leurs identifiants. Tant qu'un identifiant vaut `0` dans `Config.lua`, l'article est
considéré comme **désactivé** — le serveur ne propose pas son achat. Les effets, eux, sont déjà
définis dans `Config.GamepassEffects` et `Config.DevProductRewards` : coller les identifiants suffit,
aucun code à écrire.

| Article | Type | Effet appliqué par le serveur |
| --- | --- | --- |
| LuckyCharm | gamepass | ×1,5 sur le LUCK de chaque tir (s'empile avec les dés et la potion) |
| DoubleCash | gamepass | ×2 sur tout le revenu du ranch |
| VIP | gamepass | ×1,5 sur le revenu du ranch + panneau de ranch doré (badge VIP) |
| SpeedBoost | gamepass | +25 % de vitesse de marche |
| CashPack1 | produit | +5 000 $ × 2^renaissances, versés immédiatement |
| CashPack2 | produit | +25 000 $ × 2^renaissances, versés immédiatement |
| LuckyPotion | produit | 10 minutes de ×2 LUCK |

## Créer les 4 gamepasses sur roblox.com

Pour chacun des quatre passes ci-dessus :

1. Connectez-vous sur roblox.com et ouvrez le **Creator Dashboard**.
2. Sélectionnez l'expérience WAVE HUNT (Creations → Experiences).
3. Ouvrez **Monetization → Passes** (gamepasses).
4. Cliquez sur **Create a Pass** : renseignez le nom, la description et l'icône (image carrée, au
   moins 512 × 512 px), puis validez. Nommez le passe exactement comme la clé de configuration
   (par ex. « LuckyCharm ») pour éviter toute confusion lors du collage.
5. Ouvrez la fiche du passe créé et **copiez son identifiant** (Pass ID, visible dans la fiche et
   dans l'URL).
6. **Collez l'identifiant** dans `src/ReplicatedStorage/Shared/Config.lua`, section
   `Config.Gamepasses`, à la clé correspondante — voir ci-dessous.

Recommencez pour les quatre : LuckyCharm, DoubleCash, VIP, SpeedBoost.

## Créer les 3 produits développeur sur roblox.com

1. Creator Dashboard → l'expérience WAVE HUNT → **Monetization → Developer Products**.
2. Cliquez sur **Create** (« Create a Developer Product »).
3. Renseignez le nom, la description, le prix en Robux et l'icône, puis validez. Le prix est fixé
   ici, sur le site : `Config.lua` ne stocke aucun prix, seulement des identifiants.
4. **Copiez le Product ID** de la fiche du produit.
5. Collez-le dans `Config.DevProducts` à la clé correspondante.

Recommencez pour les trois : CashPack1, CashPack2, LuckyPotion.

## Où coller les identifiants dans Config.lua

Section `MONETIZATION` de `src/ReplicatedStorage/Shared/Config.lua` — remplacez chaque `0` par
l'identifiant réel :

```lua
Config.Gamepasses = {
        DoubleCash = 0,   -- x2 income
        LuckyCharm = 0,   -- x1.5 LUCK on every roll
        VIP = 0,          -- x1.5 income + gold sign
        SpeedBoost = 0,   -- +25% walkspeed
}

Config.DevProducts = {
        CashPack1 = 0,    -- +5,000 cash
        CashPack2 = 0,    -- +25,000 cash
        LuckyPotion = 0,  -- 10 min of x2 LUCK
}
```

Règles :

- `0` = désactivé : le serveur répond « Ce gamepass n'est pas encore configure » si un client tente
  de le solliciter.
- Les effets ne se règlent pas ici : ils vivent dans `Config.GamepassEffects` (×2, ×1,5, ×1,5,
  +25 %) et `Config.DevProductRewards` (5 000 $, 25 000 $, 10 min de ×2). Ne les modifiez qu'en
  connaissance de cause — ils touchent l'équilibre économique entier.
- Après modification de `Config.lua`, relancez la partie : le module est chargé au démarrage du
  serveur, la synchronisation Rojo ne recharge pas une session en cours.

## Comportement de ProcessReceipt (MonetizationService)

À chaque achat de produit pendant que l'acheteur est en jeu :

1. Le serveur rapproche le `ProductId` du reçu avec les entrées non nulles de `Config.DevProducts`.
2. **CashPack1 / CashPack2** : verse `Amount × 2 ^ Rebirths` — les packs restent utiles après
   chaque renaissance au lieu d'être écrasés par l'inflation. Notification « +N $ » à l'acheteur.
3. **LuckyPotion** : 10 minutes de ×2 LUCK (tampon `LuckPotionUntil`, cumulé avec LuckyCharm :
   un tir peut alors atteindre ×2 ×1,5 = ×3 sur son LUCK de dés).
4. **Produit non reconnu** (créé sur le site mais jamais collé dans `Config.DevProducts`) : le
   serveur verse quand même un pack par défaut de 5 000 $ × 2^renaissances et valide le reçu —
   **un reçu n'est jamais annulé** : le joueur ne perd jamais son achat, même en cas d'oubli de
   configuration.
5. Joueur absent ou profil non chargé : `NotProcessedYet` — Roblox retentera le reçu plus tard.

Pour les gamepasses, la possession est vérifiée à l'arrivée via `UserOwnsGamePassAsync` (appel
`pcall`, résultat mis en cache par session de serveur), les prompts d'achat partent du menu du jeu,
et l'événement `PromptGamePassPurchaseFinished` rafraîchit le cache immédiatement après l'achat —
le boost est actif sans rejoin.

## Le coffre gratuit — crochet d'acquisition et de rétention

Copié pour l'essentiel du jeu de référence du genre, le coffre gratuit est le rituel de retour :

- Un coffre posé dans le monde ; il se réclame au contact.
- Disponible **toutes les 600 s** (`FreeChestInterval` = 10 minutes).
- Octroie **300 s** (`FreeChestBoostTime` = 5 minutes) de **×2 argent et ×2 gain de portée** —
  l'argent et l'entraînement en même temps, pour que le boost serve autant au ranch qu'à la chasse.
- **Aucun like-gate** : version compatible des conditions d'utilisation de Roblox — on touche, on
  reçoit.

Rôle dans la courbe : il rythme les sessions (un objectif visible toutes les 10 minutes), il
habitue le joueur aux multiplicateurs (donc aux potions et passes vendues), et il rend l'écart
« avec boost / sans boost » tangible. La contre-mesure cohérente est l'achat : DoubleCash superpose
son ×2 permanent à tout autre multiplicateur.

## Recommandation de prix (SUPPOSITIONS)

Le propriétaire n'a fixé aucun prix. Les fourchettes ci-dessous sont des **suggestions de départ
pour tester**, pas des données de marché — aucun chiffre externe n'est avancé ici. Le prix réel se
règle uniquement sur roblox.com au moment de la création de chaque article.

| Article | Prix suggéré (Robux) | Positionnement |
| --- | --- | --- |
| SpeedBoost | ~49 | entrée de gamme, confort pur |
| LuckyCharm | ~79 | permanent, moteur de jackpot — plus cher que tout consommable |
| DoubleCash | ~99 | levier principal d'économie, permanent |
| VIP | ~149 | statut + revenu, article premium |
| CashPack1 | ~19 | achat d'impulsion |
| CashPack2 | ~79 | pack intermédiaire, meilleur rapport par dollar virtuel |
| LuckyPotion | ~29 | consommable, rachetable en série sur un événement de chance |

Principe de lecture : les passes permanentes (LuckyCharm, DoubleCash, VIP) se vendent plus cher que
les consommables (potion, packs) qu'elles rendent progressivement inutiles ou redondants ; CashPack2
doit rester meilleur marché par dollar virtuel que CashPack1 pour faire monter le panier.

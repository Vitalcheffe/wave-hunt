# WAVE HUNT — Audit d'équilibrage

Document généré automatiquement par `scripts/balance_sim.py` le 2026-12-27 (graine aléatoire 42, reproductible). Toutes les valeurs proviennent de `src/ReplicatedStorage/Shared/Config.lua` (source unique de vérité) ; la table de provenance est en annexe. Les hypothèses de la simulation (non fixées par Config) sont listées section 4.1 et doivent être relues comme des hypothèses, pas des mesures.

---

## 1. Moteur de dés (`Config.Dice`, `Config.Weapons`)

Faces `{1, 2, 5, 10, 25, 50}`, pondérations `{40, 25, 18, 10, 5, 2}` (total 100). Un tir = un tirage pondéré par dé ; le **produit des faces** est la LUCK du tir (`WeaponService.ComputeLuck`).

| Face | Poids | Probabilité | Part du tir |
| --- | --- | --- | --- |
| x1 | 40 | 40,0 % | 40,0 % |
| x2 | 25 | 25,0 % | 25,0 % |
| x5 | 18 | 18,0 % | 18,0 % |
| x10 | 10 | 10,0 % | 10,0 % |
| x25 | 5 | 5,0 % | 5,0 % |
| x50 | 2 | 2,0 % | 2,0 % |

**Espérance par dé : x5,05** (le commentaire de Config annonce ~x5 ; chiffre exact : x5,05). Jackpot théorique d'une arme à 4 dés : 50^4 = x6 250 000 (probabilité 1,60 x 10^-7, soit 1 tir sur 6 250 000).

### Distribution de LUCK et multiplicateurs attendus par arme

Les tailles et matériaux sont tirés **indépendamment** à luck égale (`WeaponService.RollFactor` : tirage pondéré sur les chances scalées par la luck, renormalisées — voir section 2).

| Arme | Coût | Dés | E[LUCK] | P(LUCK=1) | E[mult taille] | E[mult matériau] | E[mult capture] |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Lance-Pierre Pro | 0 $ | 1 | 5,0 | 40,0 % | x2,28 | x2,19 | x5,3 |
| Carabine Savane | 250 $ | 1 | 5,0 | 40,0 % | x2,28 | x2,19 | x5,3 |
| Double Canon | 1,5K $ | 2 | 25,5 | 16,0 % | x2,66 | x3,00 | x8,9 |
| Fusil Jungle | 8K $ | 2 | 25,5 | 16,0 % | x2,66 | x3,00 | x8,9 |
| Bushwacker | 40K $ | 3 | 128,8 | 6,4 % | x3,05 | x3,85 | x13,1 |
| Fusil Desert | 200K $ | 3 | 128,8 | 6,4 % | x3,05 | x3,85 | x13,1 |
| Le Rugissant | 1M $ | 4 | 650,4 | 2,6 % | x3,40 | x4,61 | x17,0 |
| Magma Core | 5M $ | 4 | 650,4 | 2,6 % | x3,40 | x4,61 | x17,0 |

A luck 1 (aucun dé au-dessus de x1), une capture vaut en moyenne x3,18 sa valeur d'espèce (x2,02 taille x x1,57 matériau). Avec 4 dés, l'espérance monte à x17,0 — voir le constat n°2.

---

## 2. Facteurs de chance : tailles et matériaux (`Config.Sizes`, `Config.Materials`)

Formule du jeu (`Util.LuckChance`) : `chance_i(luck) = 1 - (1 - p_i)^luck`. Le tir effectif (`WeaponService.RollFactor`) est un **tirage pondéré renormalisé** sur les chances scalées : la probabilité effective du palier *i* vaut `chance_i(luck) / somme(chance_j(luck))`. C'est la sémantique réelle du code — les tables ci-dessous l'utilisent.

Échelle de luck simulée : 1 (base) · 1,5 (LuckyCharm) · 3 (charm + potion x2) · 6 (charm + potion + coffre x2) · 30 (fin de partie : un dé moyen x5,05 multiplié par les trois bonus).

### LUCK = 1,0 — base (tous les dés tombent sur x1)

| Taille | Mult | p Config | Proba effective | 1 sur |
| --- | --- | --- | --- | --- |
| Normale | x1 | 38,0 % | 50,0 % | 1 sur 2,0 |
| Grande | x2 | 25,0 % | 32,9 % | 1 sur 3,0 |
| Enorme | x4 | 10,0 % | 13,2 % | 1 sur 7,6 |
| Massive | x8 | 2,8 % | 3,7 % | 1 sur 27 |
| Colossale | x16 | 0,2 % | 0,3 % | 1 sur 380 |

| Matériau | Mult | p Config | Proba effective | 1 sur |
| --- | --- | --- | --- | --- |
| Standard | x1 | 84,0 % | 84,4 % | 1 sur 1,2 |
| Argent | x3 | 12,0 % | 12,1 % | 1 sur 8,3 |
| Or | x8 | 3,0 % | 3,0 % | 1 sur 33 |
| Rubis | x20 | 0,5 % | 0,5 % | 1 sur 199 |
| Prisme | x50 | 0,1 % | 0,1 % | 1 sur 1 991 |

E[mult] : taille x2,02 · matériau x1,57 · combiné x3,18 par capture.

### LUCK = 1,5 — LuckyCharm seul (gamepass x1,5)

| Taille | Mult | p Config | Proba effective | 1 sur |
| --- | --- | --- | --- | --- |
| Normale | x1 | 38,0 % | 48,6 % | 1 sur 2,1 |
| Grande | x2 | 25,0 % | 33,3 % | 1 sur 3,0 |
| Enorme | x4 | 10,0 % | 13,9 % | 1 sur 7,2 |
| Massive | x8 | 2,8 % | 4,0 % | 1 sur 25 |
| Colossale | x16 | 0,2 % | 0,3 % | 1 sur 351 |

| Matériau | Mult | p Config | Proba effective | 1 sur |
| --- | --- | --- | --- | --- |
| Standard | x1 | 84,0 % | 80,5 % | 1 sur 1,2 |
| Argent | x3 | 12,0 % | 15,0 % | 1 sur 6,7 |
| Or | x8 | 3,0 % | 3,8 % | 1 sur 26 |
| Rubis | x20 | 0,5 % | 0,6 % | 1 sur 155 |
| Prisme | x50 | 0,1 % | 0,1 % | 1 sur 1 551 |

E[mult] : taille x2,07 · matériau x1,72 · combiné x3,56 par capture.

### LUCK = 3,0 — LuckyCharm x potion de chance (x2)

| Taille | Mult | p Config | Proba effective | 1 sur |
| --- | --- | --- | --- | --- |
| Normale | x1 | 38,0 % | 44,8 % | 1 sur 2,2 |
| Grande | x2 | 25,0 % | 34,0 % | 1 sur 2,9 |
| Enorme | x4 | 10,0 % | 16,0 % | 1 sur 6,3 |
| Massive | x8 | 2,8 % | 4,8 % | 1 sur 21 |
| Colossale | x16 | 0,2 % | 0,4 % | 1 sur 284 |

| Matériau | Mult | p Config | Proba effective | 1 sur |
| --- | --- | --- | --- | --- |
| Standard | x1 | 84,0 % | 70,2 % | 1 sur 1,4 |
| Argent | x3 | 12,0 % | 22,5 % | 1 sur 4,5 |
| Or | x8 | 3,0 % | 6,2 % | 1 sur 16 |
| Rubis | x20 | 0,5 % | 1,1 % | 1 sur 95 |
| Prisme | x50 | 0,1 % | 0,1 % | 1 sur 946 |

E[mult] : taille x2,21 · matériau x2,13 · combiné x4,71 par capture.

### LUCK = 6,0 — LuckyCharm x potion x coffre gratuit (x2)

| Taille | Mult | p Config | Proba effective | 1 sur |
| --- | --- | --- | --- | --- |
| Normale | x1 | 38,0 % | 39,3 % | 1 sur 2,5 |
| Grande | x2 | 25,0 % | 34,2 % | 1 sur 2,9 |
| Enorme | x4 | 10,0 % | 19,5 % | 1 sur 5,1 |
| Massive | x8 | 2,8 % | 6,5 % | 1 sur 15 |
| Colossale | x16 | 0,2 % | 0,5 % | 1 sur 201 |

| Matériau | Mult | p Config | Proba effective | 1 sur |
| --- | --- | --- | --- | --- |
| Standard | x1 | 84,0 % | 57,6 % | 1 sur 1,7 |
| Argent | x3 | 12,0 % | 30,9 % | 1 sur 3,2 |
| Or | x8 | 3,0 % | 9,6 % | 1 sur 10 |
| Rubis | x20 | 0,5 % | 1,7 % | 1 sur 59 |
| Prisme | x50 | 0,1 % | 0,2 % | 1 sur 579 |

E[mult] : taille x2,46 · matériau x2,70 · combiné x6,64 par capture.

### LUCK = 30,0 — fin de partie : 1 de moyen (EV 5,05) x les trois bonus

| Taille | Mult | p Config | Proba effective | 1 sur |
| --- | --- | --- | --- | --- |
| Normale | x1 | 38,0 % | 27,9 % | 1 sur 3,6 |
| Grande | x2 | 25,0 % | 27,9 % | 1 sur 3,6 |
| Enorme | x4 | 10,0 % | 26,7 % | 1 sur 3,7 |
| Massive | x8 | 2,8 % | 16,0 % | 1 sur 6,3 |
| Colossale | x16 | 0,2 % | 1,6 % | 1 sur 62 |

| Matériau | Mult | p Config | Proba effective | 1 sur |
| --- | --- | --- | --- | --- |
| Standard | x1 | 84,0 % | 36,6 % | 1 sur 2,7 |
| Argent | x3 | 12,0 % | 35,8 % | 1 sur 2,8 |
| Or | x8 | 3,0 % | 21,9 % | 1 sur 4,6 |
| Rubis | x20 | 0,5 % | 5,1 % | 1 sur 20 |
| Prisme | x50 | 0,1 % | 0,5 % | 1 sur 183 |

E[mult] : taille x3,44 · matériau x4,49 · combiné x15,45 par capture.

---

## 3. Économie par zone (`Config.Zones`, `Config.Species`, `Config.Enclosure`)

Mix d'apparitions : `Config.RarityWeights` (60/27/10/3 %, une espèce par rareté et par zone — `SpeciesService`). Arme utilisée : celle que le joueur simulé (section 4) tient en entrant dans la zone. « Valeur capturée moyenne » = espérance d'espèce x E[multiplicateurs de capture] de cette arme. Revenu parqué = valeur / 60 (`Config.Enclosure.IncomeDivisor`). Enclos plein = 12 emplacements (Barriere Titan) de la meilleure espèce, aura comprise, sans renaissance ni niveau de base.

### Zone 1 — Prairie (portée 0)

| Espèce | Rareté | Valeur | Parqué ($/s) |
| --- | --- | --- | --- |
| Coq Eclair | Commun | 60 $ | 1 $ |
| Lapin Sprint | Rare | 240 $ | 4 $ |
| Vache Blindee | Epique | 600 $ | 10 $ |
| Taureau Titan | Legendaire | 1,5K $ | 25 $ |

- Arme simulée en entrant : **Lance-Pierre Pro à 1 dé** (E[mult capture] x5,3).
- Espérance de valeur d'espèce par capture (mix rareté) : **206 $**.
- **Valeur capturée moyenne par capture : 1,09K $** (à luck 1 stricte : 654 $).
- Meilleure espèce parquée : Taureau Titan (1,5K $, aura +25 %) → 25 $/s par animal.
- **Enclos plein (12 x Taureau Titan) : 375 $/s** (x2^N par renaissance).

| Cible d'achat | Coût | Temps au revenu plein de la zone |
| --- | --- | --- |
| Arme suivante : Double Canon (2 dés) | 1,5K $ | 4,00 s |
| Clôture suivante : Cloture Renforcee (7 empl.) | 2K $ | 5,33 s |
| Tapis (palier de zone, ex. niv. 1) | 1K $ | 2,67 s |
| Tapis niveau 10 (max) | 1,6B $ | 49,4 j |
| Renaissance 1 (seuil) | 1,5M $ | 1,1 h |

### Zone 2 — Savane (portée 200)

| Espèce | Rareté | Valeur | Parqué ($/s) |
| --- | --- | --- | --- |
| Zebre Fulgurant | Commun | 2K $ | 33 $ |
| Girafe Sismique | Rare | 8K $ | 133 $ |
| Rhinoceros Blinde | Epique | 20K $ | 333 $ |
| Lion Souverain | Legendaire | 50K $ | 833 $ |

- Arme simulée en entrant : **Double Canon à 2 dés** (E[mult capture] x8,9).
- Espérance de valeur d'espèce par capture (mix rareté) : **6,86K $**.
- **Valeur capturée moyenne par capture : 61,1K $** (à luck 1 stricte : 21,8K $).
- Meilleure espèce parquée : Lion Souverain (50K $, aura +25 %) → 833 $/s par animal.
- **Enclos plein (12 x Lion Souverain) : 12,5K $/s** (x2^N par renaissance).

| Cible d'achat | Coût | Temps au revenu plein de la zone |
| --- | --- | --- |
| Arme suivante : Bushwacker (3 dés) | 40K $ | 3,20 s |
| Clôture suivante : Palissade Pierre (9 empl.) | 20K $ | 1,60 s |
| Tapis (palier de zone, ex. niv. 2) | 5K $ | 0,40 s |
| Tapis niveau 10 (max) | 1,6B $ | 1,5 j |
| Renaissance 1 (seuil) | 1,5M $ | 2,0 min |

### Zone 3 — Jungle (portée 800)

| Espèce | Rareté | Valeur | Parqué ($/s) |
| --- | --- | --- | --- |
| Toucan Plasma | Commun | 60K $ | 1K $ |
| Panthere Ombre | Rare | 240K $ | 4K $ |
| Gorille Broyeur | Epique | 600K $ | 10K $ |
| Anaconda Royal | Legendaire | 1,5M $ | 25K $ |

- Arme simulée en entrant : **Bushwacker à 3 dés** (E[mult capture] x13,1).
- Espérance de valeur d'espèce par capture (mix rareté) : **206K $**.
- **Valeur capturée moyenne par capture : 2,69M $** (à luck 1 stricte : 654K $).
- Meilleure espèce parquée : Anaconda Royal (1,5M $, aura +25 %) → 25K $/s par animal.
- **Enclos plein (12 x Anaconda Royal) : 375K $/s** (x2^N par renaissance).

| Cible d'achat | Coût | Temps au revenu plein de la zone |
| --- | --- | --- |
| Arme suivante : Le Rugissant (4 dés) | 1M $ | 2,67 s |
| Clôture suivante : Barriere Titan (12 empl.) | 200K $ | 0,53 s |
| Tapis (palier de zone, ex. niv. 3) | 25K $ | 0,07 s |
| Tapis niveau 10 (max) | 1,6B $ | 1,2 h |
| Renaissance 1 (seuil) | 1,5M $ | 4,00 s |

### Zone 4 — Desert (portée 3 000)

| Espèce | Rareté | Valeur | Parqué ($/s) |
| --- | --- | --- | --- |
| Fennec Mirage | Commun | 2M $ | 33,3K $ |
| Vautour Tempete | Rare | 8M $ | 133K $ |
| Scorpion Cuirasse | Epique | 20M $ | 333K $ |
| Cobra Pharaon | Legendaire | 50M $ | 833K $ |

- Arme simulée en entrant : **Le Rugissant à 4 dés** (E[mult capture] x17,0).
- Espérance de valeur d'espèce par capture (mix rareté) : **6,86M $**.
- **Valeur capturée moyenne par capture : 117M $** (à luck 1 stricte : 21,8M $).
- Meilleure espèce parquée : Cobra Pharaon (50M $, aura +25 %) → 833K $/s par animal.
- **Enclos plein (12 x Cobra Pharaon) : 12,5M $/s** (x2^N par renaissance).

| Cible d'achat | Coût | Temps au revenu plein de la zone |
| --- | --- | --- |
| Arme suivante : Magma Core (4 dés, skin du même palier) | 5M $ | 0,40 s |
| Tapis (palier de zone, ex. niv. 4) | 120K $ | 0,01 s |
| Tapis niveau 10 (max) | 1,6B $ | 2,1 min |
| Renaissance 1 (seuil) | 1,5M $ | 0,12 s |

### Zone 5 — Toundra (portée 10 000)

| Espèce | Rareté | Valeur | Parqué ($/s) |
| --- | --- | --- | --- |
| Harfang Glacial | Commun | 60M $ | 1M $ |
| Loup Arctique | Rare | 240M $ | 4M $ |
| Mammouth Ancien | Epique | 600M $ | 10M $ |
| Yeti Ecarlate | Legendaire | 1,5B $ | 25M $ |

- Arme simulée en entrant : **Le Rugissant à 4 dés** (E[mult capture] x17,0).
- Espérance de valeur d'espèce par capture (mix rareté) : **206M $**.
- **Valeur capturée moyenne par capture : 3,5B $** (à luck 1 stricte : 654M $).
- Meilleure espèce parquée : Yeti Ecarlate (1,5B $, aura +25 %) → 25M $/s par animal.
- **Enclos plein (12 x Yeti Ecarlate) : 375M $/s** (x2^N par renaissance).

| Cible d'achat | Coût | Temps au revenu plein de la zone |
| --- | --- | --- |
| Arme suivante : Magma Core (4 dés, skin du même palier) | 5M $ | 0,01 s |
| Tapis (palier de zone, ex. niv. 5) | 600K $ | 0,00 s |
| Tapis niveau 10 (max) | 1,6B $ | 4,27 s |
| Renaissance 1 (seuil) | 1,5M $ | 0,00 s |

### Zone 6 — Marais (portée 30 000)

| Espèce | Rareté | Valeur | Parqué ($/s) |
| --- | --- | --- | --- |
| Croc Abyssal | Commun | 2B $ | 33,3M $ |
| Heron Spectral | Rare | 8B $ | 133M $ |
| Tortue Millenaire | Epique | 20B $ | 333M $ |
| Kraken Emeraude | Legendaire | 50B $ | 833M $ |

- Arme simulée en entrant : **Le Rugissant à 4 dés** (E[mult capture] x17,0).
- Espérance de valeur d'espèce par capture (mix rareté) : **6,86B $**.
- **Valeur capturée moyenne par capture : 117B $** (à luck 1 stricte : 21,8B $).
- Meilleure espèce parquée : Kraken Emeraude (50B $, aura +25 %) → 833M $/s par animal.
- **Enclos plein (12 x Kraken Emeraude) : 12,5B $/s** (x2^N par renaissance).

| Cible d'achat | Coût | Temps au revenu plein de la zone |
| --- | --- | --- |
| Arme suivante : Magma Core (4 dés, skin du même palier) | 5M $ | 0,00 s |
| Tapis (palier de zone, ex. niv. 6) | 3M $ | 0,00 s |
| Tapis niveau 10 (max) | 1,6B $ | 0,13 s |
| Renaissance 1 (seuil) | 1,5M $ | 0,00 s |

---

## 4. Simulation de progression

### 4.1 Hypothèses (rien de tout ceci n'est dans Config : à relire comme un modèle, pas une mesure)

- 6 captures/min (cycle de 10 s trajet + tir + portage x0,65 + livraison) ; le tapis raccourcit le cycle : vitesse 16 + 1,5/niveau.
- Grind de mannequin : 2 tirs/s acceptés (throttle Config.Range.DummyHitThrottle = 0,25 s) x gain du palier x1,25^renaissance.
- Le joueur grille le mannequin dès qu'il est sous le seuil de portée de la zone suivante, chasse sinon ; chasse forcée pour farmer un tribut exigible.
- Coffre gratuit réclamé dès que possible : 300 s de x2 argent + x2 gain de portée toutes les 600 s (moitié du temps en boost).
- Pertes de prises par la vague : 10 % (zones 1-3), 4,5 % (zone 4), 1,5 % (zones 5-6) ; récompenses de refuge moyennées en $/s de chasse.
- Politique d'achat (ordre) : arme (si plus de dés) > mannequin > clôture > tapis > base > renaissance ; les tributs consomment l'animal éligible le moins cher ; pas de gamepass ni potion achetée.
- Les caisses mystère (5 % d'apparitions, espèce d'une zone supérieure) ne sont pas simulées : léger biais haussier non chiffré.

### 4.2 Jalons

| Temps (min) | Événement | Détail |
| --- | --- | --- |
| 0,8 | Mannequin : Mannequin Paille (+2/tir) | coût 500 $ |
| 1,4 | Arme : Double Canon (2 dés) | coût 1,5K $ |
| 1,4 | Zone 2 : Savane | portée 200 requise ; arme : Double Canon |
| 1,6 | Mannequin : Mannequin Cuir (+4/tir) | coût 2,5K $ |
| 1,6 | Clôture : Cloture Renforcee (7 emplacements) | coût 2K $ |
| 1,8 | Mannequin : Mannequin Acier (+8/tir) | coût 12K $ |
| 1,9 | Clôture : Palissade Pierre (9 emplacements) | coût 20K $ + tribut 1 Rare |
| 2,3 | Arme : Bushwacker (3 dés) | coût 40K $ |
| 2,4 | Mannequin : Mannequin Or (+16/tir) | coût 60K $ |
| 2,6 | Clôture : Barriere Titan (12 emplacements) | coût 200K $ + tribut 1 Epique |
| 3,2 | Mannequin : Mannequin Legendaire (+32/tir) | coût 300K $ |
| 3,4 | Enclos plein (12 emplacements) | revenu passif à pleine puissance |
| 4,5 | Zone 3 : Jungle | portée 800 requise ; arme : Bushwacker |
| 4,5 | Arme : Le Rugissant (4 dés) | coût 1M $ |
| 4,6 | Renaissance 1 | seuil 1,5M $ franchi ; revenu avant reset : 508K $/s |
| 4,6 | Clôture : Cloture Renforcee (7 emplacements) | coût 2K $ |
| 5,0 | Clôture : Palissade Pierre (9 emplacements) | coût 20K $ + tribut 1 Rare |
| 5,5 | Renaissance 2 | seuil 3,6M $ franchi ; revenu avant reset : 238K $/s |
| 5,5 | Clôture : Cloture Renforcee (7 emplacements) | coût 2K $ |
| 5,5 | Clôture : Palissade Pierre (9 emplacements) | coût 20K $ + tribut 1 Rare |
| 5,6 | Clôture : Barriere Titan (12 emplacements) | coût 200K $ + tribut 1 Epique |
| 6,0 | Base niveau 5 (+6 %/niveau, cumulé) | coût 5M $ + tribut Legendaire |
| 6,2 | Renaissance 3 | seuil 8,64M $ franchi ; revenu avant reset : 726K $/s |
| 6,3 | Clôture : Cloture Renforcee (7 emplacements) | coût 2K $ |
| 6,5 | Base niveau 5 (+6 %/niveau, cumulé) | coût 5M $ + tribut Legendaire |
| 6,6 | Clôture : Palissade Pierre (9 emplacements) | coût 20K $ + tribut 1 Rare |
| 6,8 | Clôture : Barriere Titan (12 emplacements) | coût 200K $ + tribut 1 Epique |
| 6,9 | Renaissance 4 | seuil 20,7M $ franchi ; revenu avant reset : 1,06M $/s |
| 6,9 | Clôture : Cloture Renforcee (7 emplacements) | coût 2K $ |
| 6,9 | Clôture : Palissade Pierre (9 emplacements) | coût 20K $ + tribut 1 Rare |
| 7,2 | Base niveau 5 (+6 %/niveau, cumulé) | coût 5M $ + tribut Legendaire |
| 7,4 | Clôture : Barriere Titan (12 emplacements) | coût 200K $ + tribut 1 Epique |
| 7,7 | Renaissance 5 | seuil 49,8M $ franchi ; revenu avant reset : 1,6M $/s |
| 7,8 | Clôture : Cloture Renforcee (7 emplacements) | coût 2K $ |
| 7,8 | Clôture : Palissade Pierre (9 emplacements) | coût 20K $ + tribut 1 Rare |
| 7,8 | Base niveau 5 (+6 %/niveau, cumulé) | coût 5M $ + tribut Legendaire |
| 8,0 | Clôture : Barriere Titan (12 emplacements) | coût 200K $ + tribut 1 Epique |
| 9,5 | Zone 4 : Desert | portée 3 000 requise ; arme : Le Rugissant |
| 12,1 | Tapis niveau 10 (vitesse max) | coût 1,6B $ + tribut Legendaire |
| 12,8 | Zone 5 : Toundra | portée 10 000 requise ; arme : Le Rugissant |
| 17,5 | Zone 6 : Marais | portée 30 000 requise ; arme : Le Rugissant |
| 17,5 | Fin de simulation | contenu de base bouclé : 5 renaissances, zones 1-6, tapis 10, base 5 ; revenu max observé : 90,9B $/s |

### 4.3 Courbe de revenu (revenu passif de l'enclos, $/s)

Les creux sont les resets de renaissance (animaux vidés, enclos à re-remplir) ; la colonne Cash montre le sawtooth des seuils.

| Temps (min) | Revenu ($/s) | Cash |
| --- | --- | --- |
| 0,0 | 0 $ | 30 $ |
| 4,6 | 508K $ | 1,89M $ |
| 5,0 | 57,2K $ | 1,95M $ |
| 5,5 | 238K $ | 3,68M $ |
| 6,2 | 726K $ | 8,74M $ |
| 6,9 | 1,06M $ | 21,7M $ |
| 7,7 | 1,6M $ | 51M $ |
| 10,0 | 117M $ | 1,18B $ |
| 15,0 | 45,4B $ | 8,28T $ |
| 17,5 | 56,8B $ | 16,5T $ |

---

## 5. Renaissance (`Config.Rebirth`)

Seuil : `floor(500 000 x 1,9^N)` (N = renaissances déjà faites). Effets cumulatifs : revenu x2^N, gain de portée x1,25^N. Reset : cash, animaux, clôture, base. Garde : armes, tapis, mannequin (et la portée acquise).

| Renaissance | Seuil à franchir | Revenu cumulé | Gain de portée cumulé | Temps de retour observé (sim) |
| --- | --- | --- | --- | --- |
| 1 | 1,5M $ | x2 | x1,25 | 4,6 min (depuis le départ) |
| 2 | 3,6M $ | x4 | x1,56 | 0,9 min |
| 3 | 8,64M $ | x8 | x1,95 | 0,8 min |
| 4 | 20,7M $ | x16 | x2,44 | 0,6 min |
| 5 | 49,8M $ | x32 | x3,05 | 0,9 min |
| 6 | 119M $ | x64 | x3,81 | — |

- Revenu plafond d'un enclos plein (12 x Kraken Emeraude, aura Legendaire +25 %) : **12,5B $/s** — x2 par renaissance.
- Temps pour franchir le seuil de la renaissance 11 (9,51B $) au revenu plafond : **0,00 s** — le seuil ne rattrape jamais le revenu (2 > 1,9).
- Temps pour franchir le seuil de la renaissance 21 (60,3T $) au revenu plafond : **0,00 s** — le seuil ne rattrape jamais le revenu (2 > 1,9).
- Temps pour franchir le seuil de la renaissance 31 (382321T $) au revenu plafond : **0,03 s** — le seuil ne rattrape jamais le revenu (2 > 1,9).
- Temps pour franchir le seuil de la renaissance 41 (2424046394T $) au revenu plafond : **0,18 s** — le seuil ne rattrape jamais le revenu (2 > 1,9).
- Le seul plancher restant est le remplissage de l'enclos après reset : 12 captures x 10 s = **2,0 min**.

---

## 6. Verdict — constats chiffrés

### 1. Les armes tardives cessent d'être un puits d'argent dès la Jungle

Au revenu plein de la zone 2 (12,5K $/s), le Bushwacker (40K $, 3 dés) se finance en 3,20 s ; au revenu plein de la zone 3 (375K $/s), le Fusil Desert (200K $) coûte 0,53 s de revenu ; le Le Rugissant (1M $) se finance en 0,08 s au revenu plein de la zone 4 (12,5M $/s). Les valeurs d'espèces montent de x25-x33 par zone (60 $ -> 2 k$ -> 60 k$ -> 2 M$ -> 60 M$ -> 2 Md$) alors que les armes montent de x8-x12,5 par palier : l'arbre d'armes est économique pendant ~15 minutes de jeu puis devient décoratif.

**Recommandation :** soit assumer les 4 dernières armes comme des skins et l'afficher dans l'UI, soit rescaler les coûts d'armes sur la courbe des zones (ex. x25 par palier : 40 k$ -> 1 M$ -> 25 M$ -> 600 M$).

### 2. Saturation de la chance : à 4 dés, les paliers rares deviennent banaux

Avec une arme à 4 dés, 7,8 % des tirs (1 tir sur 13) produisent une LUCK ≥ x50 ; à LUCK x50, le tirage renormalisé de RollFactor sort Colossale x16 avec 2,5 % (1 sur 40) et le matériau Prisme x50 avec 0,8 % (1 sur 123). À la LUCK moyenne mathématique (x650 = 5,05^4), Colossale passe à 15,4 % et Prisme à 6,5 % (1 sur 15) — contre 1 sur 1 991 à luck 1. L'espérance de multiplicateur par capture grimpe de x5,32 (1 dé) à x17,0 (4 dés). Le jackpot extrême reste réel et sain : 4 faces x50 = LUCK x6 250 000 (1 tir sur 6 250 000), Prisme + Colossale quasi garantis (x800) ; sur un Kraken, cette seule capture vaut 40T $ — une fois parquée, 667B $/s de revenu, soit x53 l'enclos plein optimal. À luck 1, Prisme = 1 sur 1 992 captures : correct. Le problème n'est pas la base, c'est la renormalisation qui écrase les écarts quand la luck explose : la rareté visuelle disparaît en fin de partie.

**Recommandation :** plafonner la LUCK utile (ex. clamp à x50-x100 dans WeaponService.ComputeLuck) ou tirer chaque palier indépendamment (meilleur palier réussi) pour que Prisme reste rare en fin de partie ; et afficher le OneIn réel (renormalisé) au lieu de 1/(p_taille x p_materiau).

### 3. La chaîne de renaissances s'emballe : x2 revenu contre x1,9 de seuil

Le multiplicateur de revenu par renaissance (x2) dépasse la croissance du seuil (x1,9) : le temps de retour décroît indéfiniment. Observé en simulation : renaissance 1 à 4,6 min, puis les temps de retour enchaînent : 4,6 min -> 0,9 min -> 0,8 min -> 0,6 min -> 0,9 min. Au sommet, le seuil de la renaissance 21 (60,3T $) se franchit en 0,00 s de revenu plafond : seul le remplissage de l'enclos (2,0 min) borne la cadence. La renaissance devient un bouton toutes les 2 minutes, sans décision.

**Recommandation :** monter CostGrowth à 2,2-2,5, ou rendre le multiplicateur additif (+50 % par renaissance au lieu de x2), ou verrouiller la renaissance sur un tribut d'animaux vivants (le design dispose déjà de ce levier).

### 4. Première renaissance prématurée face à la cible de 45 min du GDD

Le joueur simulé franchit 500 000 $ à 4,6 min (cible GDD : ~45 min). Cause : un enclos plein de Jungle (375K $/s) franchit le seuil en 4,00 s — le seuil est calibré sur un revenu de Prairie/Savane alors que la Jungle (portée 800, atteignable en quelques minutes de mannequin) multiplie le revenu par 25. L'écart avec la cible vient du modèle (6 captures/min soutenues, aucune perte majeure) mais le seuil reste trop bas d'au moins un ordre de grandeur par rapport à la courbe de zones.

**Recommandation :** porter BaseCost à 2-5 M$ (le seuil doit coûter ~1-2 min du revenu plein de la zone où l'on veut voir la première renaissance), ou conditionner la première renaissance à la zone 4+.

### 5. Le vrai métronome n'est pas l'argent, c'est le mannequin

A 2 tirs/s (throttle 0,25 s), la montée 80 -> 30 000 de portée demande environ 25,8 min de mannequin pur avec les paliers achetables (1,0 min, 2,5 min, 4,6 min, 7,3 min, 10,4 min par zone, hors bonus de coffre, +1 par animal touché et x1,25 par renaissance qui l'abrègent encore). Toute la progression temporelle du jeu vit dans Config.Training + Config.Zones ; les achats cash, eux, sont franchis en secondes dès la Jungle. La courbe de difficulté à régler est donc celle des gains de mannequin, pas celle des prix.

**Recommandation :** régler les seuils de zones / gains de mannequin comme la courbe principale (ex. viser 5/10/20/35/50 min de grind cumulé), et afficher au joueur son progrès vers le prochain seuil.

### 6. Trois armes sont des doublons économiques (208K $ sans effet)

La Carabine Savane (250 $, 1 dé), le Fusil Jungle (8K $, 2 dés) et le Fusil Desert (200K $, 3 dés) ont exactement autant de dés que l'arme moins chère avant eux : aucun effet économique ni de chance ne les distingue (Config.Weapons ne porte que Nom/Coût/Dés/Couleur). Ce sont 208K $ de cosmétique non annoncé : un acheteur optimisant n'a aucune raison de les prendre.

**Recommandation :** leur donner un effet (ex. +1 poids de face haute par palier, ou un dé garanti), ou les marquer clairement comme skins dans l'UI, ou réduire l'arbre à 5 armes (1/2/3/4 dés).

### 7. L'aura à espèces distinctes est presque décorative au sommet

Un enclos 12 x Kraken (aura Legendaire +25 %, compte une seule fois) rapporte 12,5B $/s. Le meilleur mix (11 Kraken + 1 Tortue Millenaire Epique pour +10 % d'aura supplémentaire) rapporte 12,8B $/s, soit +2,6 % seulement. L'aura maximale théorique (une Epique + une Legendaire de chaque zone = 12 animaux, aura cumulée +210 %) rapporte x3,1 sur des animaux si dépressifs que le total reste inférieur au plein Kraken. En zone 1-2 en revanche, l'aura oriente bien le choix des captures.

**Recommandation :** si l'aura doit peser en fin de partie, la rendre multiplicative par espèce distincte (x1,10^nombre d'espèces à aura) ou proportionnelle à la valeur de l'animal porteur ; sinon l'assumer comme un levier du tout début.

### 8. Au sommet, le tribut vivant coûte plus cher que le cash qu'il débloque

Le tribut Legendaire (tapis niveau 10 : 1,6B $ + 1 Legendaire ; base niveau 5 : 50M $ + 1 Legendaire) consomme l'animal éligible le moins cher — au Marais, un Kraken dont la valeur capturée moyenne est 851B $ (x17,0 en moyenne avec 4 dés). Sacrifier cet animal retire aussi son revenu (14,2B $/s). Le tribut vaut donc ~532 fois le prix cash du tapis : le coût réel de l'upgrade est presque entièrement l'animal.

**Recommandation :** autant assumer (et afficher la valeur du tribut dans l'UI d'achat), autant prélever le tribut sur une capture future plutôt que sur l'enclos (livraison directe), ou plafonner la valeur consommable du tribut.

---

## 7. Les couches de profondeur v1.1 (Alphas, Codex, Heure d'Or, hors-ligne)

### Alphas — cadence et valeur

Spawn : 0,8 % par tentative, 6 zones, tentatives toutes les 3 s par zone sous cap (10) → ≈ 1,2 tentative/s
serveur → **un Alpha quelque part toutes les ~21 s** en moyenne, max 1 vivant par zone, durée de vie 90 s →
1-2 Alphas vivants simultanément sur la carte en permanence. Chacun demande **8 tirs acceptés** (0,30 s de
cooldown → ≥ 2,4 s de tir minimum par joueur, plus le temps de le rattraper : il fuit à 14,4 studs/s).

Valeur d'un Alpha par rapport à la capture normale de la même espèce : planchers Grande ×2 / Or ×8 /
multiplicateur ×3 → **multiple garanti ×48** de la valeur de base de l'espèce (vs espérance x5,3-x17 par
capture normale selon l'arme). Un Alpha Kraken légendaire (base 50B $) vaut au minimum **2,4T $**, et
l'enclos correspondant rapporte 40B $/s. C'est LE jackpot du milieu de partie : rare, chassable, annoncé.

### Heure d'Or — espérance sur 90 s

Chance ×2 avant cap : à 4 dés, la part de tirs à LUCK ≥ 50 passe de 7,8 % à ~15 % (le cap x100 reste le
vrai limiteur — voir constat 2). Revenus ×1,5 : sur un enclos plein, 90 s de vague + 50 % de revenu ≈
135 s de revenu plein de cadeau. Toutes les 15-25 min : ~10 % du temps de session en surge — assez pour
être un événement, pas assez pour devenir la norme. Coût serveur nul (un booléen + deux multiplicateurs).

### Production hors-ligne — enveloppe maximale

Plafond 2 h + 0,5 h par renaissance (max 8 h) à mi-taux → au revenu plein du Marais (12,5B $/s) et 8
rebirths (cap 8 h à mi-taux), une nuit de 8 h rapporte `12,5B × 0,5 × 28 800 ≈ 180T $` — l'ordre de
grandeur de la 2ᵉ renaissance tardive (61T $) : le retour quotidien finance un bout de progression sans
casser la courbe (le revenu live reste x2 supérieur au hors-ligne).

### Codex — coût de complétion

24 espèces × 4 variantes de taille + 4 de matériau utiles = 120 variantes finissables ; à ~6
captures/min, la complétion 100 % demande ~2 h de chasse ciblée — les jalons (25/60/120) s'étalent sur la
première semaine de jeu. Les récompenses (25 K → 1 M $) sont calibrées comme des bonus de fin de session
de zone 2-3, pas comme des moteurs de progression.

---

## Annexe — provenance des constantes (Config.lua)

| Constante du script | Valeur | Emplacement Config |
| --- | --- | --- |
| DICE_FACES / DICE_WEIGHTS | {1,2,5,10,25,50} / {40,25,18,10,5,2} | Config.Dice |
| RARITY_WEIGHTS | 60/27/10/3 % | Config.RarityWeights |
| SIZES | x1..x16, 38 %..0,2 % | Config.Sizes |
| MATERIALS | x1..x50, 84 %..0,05 % | Config.Materials |
| ZONES | 0/200/800/3 000/10 000/30 000 | Config.Zones[*].RangeRequired |
| WEAPONS | 8 armes, 0 $..5 M$, 1..4 dés | Config.Weapons |
| TRAINING | 6 paliers, 0..300 000 $, +1..+32 | Config.Training |
| SPECIES | 24 espèces, 60 $..50 Md$ | Config.Species |
| FENCE / INCOME_DIVISOR / SELL_RATIO | 0..200 000 $, 5..12, /60, 60 % | Config.Enclosure |
| TREADMILL_COSTS / TREADMILL_SPEED | 10 niveaux, +1,5/niveau | Config.Treadmill |
| BASE_COSTS / BASE_INCOME_BONUS | 5 niveaux, +6 % | Config.BaseLevels |
| REBIRTH_* | 500 K$, x1,9, x2, x1,25 | Config.Rebirth |
| START_RANGE / DUMMY_BASE_GAIN / RANGE_PER_SHOT | 80 / 1 / +1 | Config.Range |
| STARTING_CASH | 30 $ | Config.Economy.StartingCash |
| MYSTERY_CHANCE | 5 % | Config.Game.MysteryChance |
| FREE_CHEST_INTERVAL / BOOST | 600 s / 300 s | Config.Game |
| WAVE_TYPES / intervalles | 55/30/15 %, 75..125 s | Config.Wave.Types / Config.Wave |
| LUCKY_CHARM / POTION / COFFRE / VIP / DOUBLECASH | x1,5 / x2 / x2 / x1,5 / x2 | Config.GamepassEffects, Config.DevProductRewards |

*Fin de l'audit — `python3 scripts/balance_sim.py` régénère ce document.*

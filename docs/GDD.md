# WAVE HUNT — Game Design Document

## Vision

WAVE HUNT est un jeu de chasse et de ranch où la tension vient d'une horloge visible : la vague. Le joueur
n'achète pas sa progression, il la tire au fusil. La portée se gagne coup par coup sur un mannequin, la
chance se multiplie sous ses yeux en dés qui défilent, et chaque prise doit être portée à travers un monde
qui la convoite — une vague déferlante toutes les 75 à 125 secondes, et des chasseurs rivaux qui peuvent
ramasser ce qu'elle vous fait tomber des mains. Le confort (revenus du ranch) et le risque (la chasse) sont
le même geste : l'animal parqué vaut de l'argent, l'animal vivant vaut un tribut.

Direction : naturelle, lumineuse, professionnelle. Le monde est un couloir de six biomes en plein jour,
l'interface est du charbon chaud aux accents laiton. Aucun néon-sur-noir, aucun emoji (voir `docs/DA.md`).

## Formules fondamentales (source : `Config.lua`)

| Formule | Expression |
| --- | --- |
| Valeur d'une capture | `Valeur_espece × mult_taille × mult_materiau` |
| Revenu d'un animal parqué | `Valeur_capture / 60` par seconde |
| Revenu du ranch | `somme revenus × (1 + aura) × 1,06^(niveau_base - 1) × 2^renaissances × multiplicateurs de passes` |
| Chance d'un facteur | `chance_i = 1 - (1 - p_i) ^ luck`, jetée indépendamment pour la taille et le matériau |
| LUCK d'un tir | produit des faces des dés de l'arme (×1,5 LuckyCharm, ×2 potion active) |
| Gain de portée | `+1 × gain_mannequin × 1,25^renaissances` par tir de mannequin ; +1 par animal touché |

## Boucle de cœur

```text
   revendiquer un ranch (place de départ, 8 pads)
        |
        v
   s'entraîner : tir sur le mannequin  -->  la portée grimpe, ouvre les zones
        |
        v
   chasser : tir sur un animal sauvage de la zone atteignable
        |
        v
   dés : 1 à 4 dés se multiplient en LUCK  -->  taille × matériau --> valeur
        |
        v
   porter la prise (vitesse ×0,65)   <----  klaxon : la vague arrive dans 10 s
        |
        v
   refuge creusé, ou sprint jusqu'au pad LIVRAISON du ranch
        |            (le front touche un porteur : recul + la prise tombe, ramassable)
        v
   livraison : l'animal est parqué dans un emplacement de clôture
        |
        v
   revenu = Valeur / 60 par seconde et par animal (auras, base, renaissance s'empilent)
        |
        v
   acheter : armes, clôture, base, tapis, mannequin  (cash + tributs d'animaux vivants)
        |
        v
   renaissance : seuil 500 000 $ puis ×1,9  -->  ×2 revenu, ×1,25 gain de portée
        |
        +----> la boucle repart, courbe relancée
```

Une boucle courte (vague à vague, 75–125 s) imbrique une boucle moyenne (l'animal du jour vers l'upgrade du
jour) et une boucle longue (la renaissance). Le danger est constant, la sortie de secours est visible : les
refuges balisés tous les 100 studs.

## Les six leviers différenciants

1. **Le métronome des vagues.** Toutes les 75 à 125 s (`BaseInterval` 100 × aléa 0,8–1,2, borné
   75/125), un front de 12 studs balaye le couloir : Prime (55 %, 55 studs/s, zones 1 à 3),
   Rapide (30 %, 95 studs/s, zones 1 à 4), Mega (15 %, 75 studs/s, tout le couloir). Avertissement klaxon
   et bandeau 10 s avant l'impact. La vague n'est pas un décor : elle balaie le couloir, détruit les prises
   au sol et fait tomber celles qui sont portées.
2. **La distance active.** La portée (80 studs au départ) est la monnaie de progression : elle ouvre les
   zones (200 / 800 / 3 000 / 10 000 / 30 000) et se gagne en tirant — +1 × gain du mannequin par tir
   d'entraînement (+1 à +32 selon le palier, ×1,25 par renaissance), +1 par animal touché. Aucun menu ne
   remplace le geste.
3. **Les tributs vivants.** Les plus beaux upgrades coûtent du cash **et des animaux parqués** : clôture
   Palissade Pierre (20 000 $ + 1 Rare), Barriere Titan (200 000 $ + 1 Epique), tapis niveaux 4/7/10
   (120 000 $ + 1 Rare ; 15 000 000 $ + 1 Epique ; 1 600 000 000 $ + 1 Legendaire), base niveau 5
   (50 000 000 $ + 1 Legendaire). L'enclos devient une réserve de matière première, pas seulement une
   banque.
4. **Les refuges.** Creusés tous les 100 studs (26 de large, 18 de fond), sûrs au passage du front. Le
   porteur réfugié qui survit encaisse la prime : 250 $ (Rapide), 1 000 $ (Mega). La fuite devient un
   mini-jeu de placement, pas une punition.
5. **Les dés multiplicateurs visibles.** Chaque arme porte 1 à 4 dés ; chaque dé roule une face de
   {1, 2, 5, 10, 25, 50} (pondérations 40/25/18/10/5/2, espérance ≈ 5× par dé) ; leur produit est le LUCK
   du tir. L'overlay fait tourner les dés ~1,2 s puis éclate en `LUCK ×N` avant la bannière de capture.
   Le jackpot théorique de 4 dés est 50^4 = ×6 250 000 (×18 750 000 avec LuckyCharm et potion). La
   machine à sous est diégétique : c'est l'arme qui roule.
6. **Le vol de prises.** Le tueur a 10 s d'exclusivité sur sa prise ; ensuite n'importe qui peut la ramasser.
   Une vague qui traverse un porteur lui arrache sa prise : recul de 40, la capture tombe à terre et devient
   ramassable par tous pendant 15 s (`DropGrabWindow`) avant de disparaître. Le risque social est un levier de
   rétention, pas un bug.

## Les quatre couches de profondeur (v1.1 — implémentées)

1. **Les Alphas.** Un boss par zone au maximum, 0,8 % par tentative de spawn : variante gonflée (×1,35) d'une
   espèce de la zone (pondérée vers le Legendaire), anneau cramoisi, barre de vie au-dessus. **8 tirs** pour
   l'abattre ; chaque tir le fait fuir 90 studs plus profond dans sa zone — la chasse est un mini-jeu de
   poursuite. Récompense garantie : taille ≥ Grande, matériau ≥ Or, valeur ×3. Annonces de spawn et de mise à
   mort au serveur entier : la poursuite est un événement social.
2. **Le Codex.** Chaque tir marque sa combinaison (espèce × taille × matériau) dans le recueil de collection
   (touche `C`). Jalons auto-accordés à 6/12/18/24 espèces et 25/60/120 variantes. Les « ??? » non découverts
   rendent la collection visible et désirable.
3. **L'Heure d'Or.** Toutes les 15–25 min, 90 s de chance ×2 (avant le cap) et de revenus ×1,5 pour tout le
   serveur, bannière dorée et lumière ambrée. Ne démarre jamais pendant une vague (on survit d'abord, on
   chasse ensuite). Le pic est **communautaire** : tout le serveur chasse en même temps.
4. **La production hors-ligne.** Le ranch produit à mi-taux pendant l'absence, plafonné (2 h de base,
   +30 min par renaissance, max 8 h). Rejoindre le jeu après une nuit doit toujours se sentir bien.

## Zones et bestiaire

| Zone | Portée requise | Espèces (valeur de base) |
| --- | --- | --- |
| Prairie | 0 | Coq Eclair 60 $ (Commun) · Lapin Sprint 240 $ (Rare) · Vache Blindee 600 $ (Epique, aura +10 %) · Taureau Titan 1 500 $ (Legendaire, aura +25 %) |
| Savane | 200 | Zebre Fulgurant 2 000 $ (Commun) · Girafe Sismique 8 000 $ (Rare) · Rhinoceros Blinde 20 000 $ (Epique, aura +10 %) · Lion Souverain 50 000 $ (Legendaire, aura +25 %) |
| Jungle | 800 | Toucan Plasma 60 000 $ (Commun) · Panthere Ombre 240 000 $ (Rare) · Gorille Broyeur 600 000 $ (Epique, aura +10 %) · Anaconda Royal 1 500 000 $ (Legendaire, aura +25 %) |
| Désert | 3 000 | Fennec Mirage 2 000 000 $ (Commun) · Vautour Tempete 8 000 000 $ (Rare) · Scorpion Cuirasse 20 000 000 $ (Epique, aura +10 %) · Cobra Pharaon 50 000 000 $ (Legendaire, aura +25 %) |
| Toundra | 10 000 | Harfang Glacial 60 000 000 $ (Commun) · Loup Arctique 240 000 000 $ (Rare) · Mammouth Ancien 600 000 000 $ (Epique, aura +10 %) · Yeti Ecarlate 1 500 000 000 $ (Legendaire, aura +25 %) |
| Marais | 30 000 | Croc Abyssal 2 000 000 000 $ (Commun) · Heron Spectral 8 000 000 000 $ (Rare) · Tortue Millenaire 20 000 000 000 $ (Epique, aura +10 %) · Kraken Emeraude 50 000 000 000 $ (Legendaire, aura +25 %) |

Règles d'échelle des valeurs : dans une zone, Commun → Rare vaut ×4, puis Rare → Epique et Epique →
Legendaire valent ×2,5 chacun (le Legendaire vaut ×25 le Commun de sa zone). D'une zone à la suivante, le
Commun vaut ×1,2 à ×1,33 le Legendaire de la zone précédente — le franchissement reste un saut de pouvoir
net. Les facteurs de capture s'y superposent : tailles ×1 → ×16 (38 % → 0,2 %), matériaux ×1 → ×50
(84 % → 0,05 %), cumul extrême ×800. Dix animaux vivants au maximum par zone, apparitions espacées de 3 s,
5 % de caisses mystère qui roulent une espèce d'une zone supérieure.

## Rythme visé

Toutes les durées ci-dessous sont des **cibles de conception**, pas des mesures.

| Phase | Contenu visé | Durée cible |
| --- | --- | --- |
| Ouverture | Claim du ranch, mannequin, premier Coq Eclair (60 $ → 1 $/s), Carabine Savane (250 $) | 0–5 min |
| Premier palier | Double Canon (1 500 $), clôture renforcée (2 000 $, 7 emplacements), portée 200 → Savane, Zebre Fulgurant (2 000 $ → 33 $/s) | 5–20 min |
| Première renaissance | Seuil 500 000 $, tributs Rare consommés, tapis niveau 4 | ~45 min (CIBLE) |
| Relance | ×2 revenu et ×1,25 gain de portée, re-parcours accéléré des zones | +15 min |
| Fin de partie | Toundra puis Marais, Yeti Ecarlate 1 500 000 000 $, Kraken Emeraude 50 000 000 000 $ → 833 333 333 $/s | long terme |

Le métronome des vagues (75–125 s) découpe chaque phase en micro-sessions : le joueur apprend vite qu'un
chargement de plus de 100 studs se paie en prises échouées.

## Indicateurs (SUPPOSITIONS)

Aucune de ces valeurs n'est mesurée ; ce sont des hypothèses de travail à confronter aux données réelles
après lancement. Aucune donnée de marché externe n'est avancée dans ce document.

| Indicateur | Hypothèse de travail |
| --- | --- |
| Durée de session | cible 20–30 min par session (SUPPOSITION) |
| Rétention J1 | cible indicative, à définir après mesure du funnel claim → première livraison (SUPPOSITION) |
| ARPDAU | piloté par les 4 gamepasses, 3 produits et le coffre gratuit ; aucune valeur de référence avancée — à mesurer (SUPPOSITION) |

Les leviers de conversion prévus : le coffre gratuit (10 min de cycle, 5 min de ×2 argent et ×2 gain de
portée) comme crochet d'acquisition et de rétention, les dés visibles comme moteur d'envie, la potion de
chance (10 min de ×2 LUCK) comme achat d'impulsion sur un jackpot raté (voir `docs/MONETIZATION.md`).

## Feuille de route

| Version | Contenu |
| --- | --- |
| v1.1 — Couches de profondeur | **LIVRÉ** : Alphas (boss de zone à 8 tirs), Codex de collection (24 espèces × tailles × matériaux + jalons), Heure d'Or serveur (chance ×2 / revenus ×1,5, 90 s toutes les 15–25 min), production hors-ligne plafonnée. |
| v1.2 — Le chasseur de primes | Un PNJ quêteur sur la place (comme dans le jeu de référence) : quêtes de chasse quotidiennes (« abats 5 Lapin Sprint », « livre un Legendaire »), récompenses en cash et caisses mystère ; s'appuie sur le roster existant, aucune espèce nouvelle |
| v1.3 — Auras et saisons | Familiers d'aura qui accompagnent le joueur (extension additive du système d'aura existant Epique +10 % / Legendaire +25 %) ; variantes saisonnières des palettes des 6 zones sans toucher aux valeurs |
| v2.0 — Chasse sociale | Extensions du vol de prises : primes affichées sur les porteurs, chasses communautaires à objectif partagé (l'Heure d'Or et les annonces d'Alpha en posent déjà les bases), événements Mega à récompense majorée |

## Anti-triche

- **Tir autoritaire.** Le client n'envoie qu'une intention (`RE_Fire : {TargetKind, TargetId, Distance}`).
  Le serveur valide : throttle de 0,30 s par joueur, distance à la cible ≤ portée du joueur, portée requise
  de la zone de la cible ≤ portée du joueur, cible vivante et située dans la zone visée. Le client ne calcule
  jamais un résultat économique.
- **Économie serveur.** Revenus (tick de 1 s par ranch), achats, tributs, renaissance et `ProcessReceipt`
  sont calculés exclusivement côté serveur ; les leaderstats sont un miroir serveur.
- **Appels protégés.** Tout appel externe (DataStore, Marketplace, Humanoid d'un autre joueur) est
  enveloppé dans `pcall` ; `HttpService` est interdit par le vérificateur statique.
- **Monde 100 % procédural.** `Instance.new` uniquement : aucun mesh importé, aucune image externe, pas de
  surface d'injection d'assets.
- **Persistance.** DataStore `WaveHunt_v1`, clé `Player_<UserId>`, autosave 60 s, 3 tentatives, vidage
  `BindToClose` — les pertes de serveur n'effacent pas les ranchs.

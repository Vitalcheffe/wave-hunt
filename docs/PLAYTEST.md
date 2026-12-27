# WAVE HUNT — Playtest QA (Roblox Studio)

Guide de test manuel après `rojo serve` + connexion Studio (plugin Rojo) ou après ouverture de `dist/wave-hunt.rbxlx`.
Objectif : valider chaque boucle de gameplay en 15 minutes avant chaque publication.

## 0. Préparation
1. Studio → File → Open from file → `dist/wave-hunt.rbxlx` (ou `rojo serve` + Connect).
2. Game Settings → Security → **Enable Studio Access to API Services** (DataStore requis pour la persistance).
3. Play (F5). Vérifier l'Output : `[WH-TEST] 10/10 checks passed` puis `[WaveHunt] server bootstrap complete` puis `[WaveHunt] client bootstrap complete`.

## 1. Boot & HUD
- [ ] Spawn sur la place, 8 ranchs visibles, panneau WAVE HUNT à l'entrée du couloir.
- [ ] HUD : Cash, +$/s, barre de Portee avec "Zone suivante : Savane (200)", hotbar armes (Lance-Pierre Pro allumé), wave pill (compte à rebours).
- [ ] Panneau QUÊTES (bouton ou touche Q) : badge affiche 1 (bonus du jour) ; onglets QUÊTES/SUCCÈS/BONUS/CODES naviguent.

## 2. Tir & capture (boucle cœur)
- [ ] Viser une bestiole Prairie : le crosshair passe à l'or avec "CIBLE - {distance}".
- [ ] Tirer : tracer + puff, son Fire, hitmarker ; dés 3D qui tombent au-dessus de la prise, faces révélées, "LUCK x{N}" coloré selon palier ; capture banner espèce/taille/matériau/valeur/1-in-X.
- [ ] Tirer trop loin : hitmarker rouge + "TROP LOIN" + toast erreur. (Portée de départ 80.)
- [ ] Tirer à travers un rocher : refus silencieux (LOS serveur) — pas de capture.
- [ ] Ramasser la prise (marcher dessus) : banner TRANSPORTE, vitesse réduite.
- [ ] Livrer sur le tapis de collecte de SON ranch : toast succès, $/s augmente, enclos +1 animal visible (mini-créature).

## 3. Tutoriel
- [ ] Nouveau compte (Studio : changer UserId via LocalPlayer simulate) : carte étape 1 "Premier tir" en bas-centre, dots pulsés.
- [ ] Enchaîner tir → ramassage → claim ranch → livraison : chaque action fait avancer la carte (sons Quest).
- [ ] Survis à une vague dans un refuge → étape 5 validée → carte 6 "Quêtes et succès" → auto-close après 12 s avec +500 $ + Potion Chance 3 min (badge LUCK x2 au HUD).

## 4. Vagues
- [ ] 10 s avant : 3 coups de klaxon depuis la place, wave pill ambre.
- [ ] Sweep : mur 4 couches + embruns + débris qui défilent + nappe de mousse derrière + roar spatial.
- [ ] Porté + touché : knockback, lâcher de la prise, n'importe qui peut la ramasser pendant 15 s (vol de tag).
- [ ] Dans un refuge : intact, +WaveSurvived (quete "wave2" progresse), surf bonus si porté sur Rapide/Mega.
- [ ] Mega (15 %) : traverse les 6 zones, animaux du chemin despawn puis repop.

## 5. Économie & upgrades
- [ ] Shop (F) : acheter Carabine Savane (250) → hotbar s'allume, équip = cooldown plus court visible.
- [ ] Ranch (R) : vendre un animal (60 %), EQUIP BEST trie par valeur.
- [ ] Zone gate Savane : le pad se déverrouille quand Portee >= 200 (tirs mannequin = gains x tier).
- [ ] Mannequin : 30 touches → quête dummy30 complétée → RÉCLAMER → toast + cash.
- [ ] Code BIENVENUE dans l'onglet CODES → +1.5K $ ; re-tenter → "Code deja utilise".
- [ ] Rebirth quand Cash >= 1.5M : wipe cash/animaux/fence/base, garde armes/tapis/entraînement, revenus x2.

## 6. Mobile (Device Emulator, iPhone)
- [ ] Bouton TIR (ContextActionService) fonctionne, thumbstick + caméra intactes.
- [ ] Bouton VISEE : zoom + crosshair reserré.
- [ ] HUD/QuestUI réduits par UIScale (0.72) : rien ne déborde.

## 7. Persistance & sortie
- [ ] Stop puis re-Play : Cash/Range/armes/ranch retrouvés ; quêtes du jour conservées ; streak incrémenté le lendemain UTC.
- [ ] Les 2 joueurs (Test → Clients and Servers 2 players) : leaderboards plaza se remplissent ; ramasser la prise de l'autre pendant sa fenêtre de drop compte comme STEAL (quete steal3).

## 8. Anti-cheat (sanity)
- [ ] Fire RE_Fire en spam depuis la command bar (client) : > 1 tir / cooldown ignoré.
- [ ] RF_ClaimReward("Quest", id non complété) → {Ok=false, Err="NOT_COMPLETE"} sans reward.
- [ ] WalkSpeed forcé à 100 côté client → corrigé vers la vitesse attendue en ~2 s.

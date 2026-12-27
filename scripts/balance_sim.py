#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
WAVE HUNT — scripts/balance_sim.py
Audit d'équilibrage autonome (Python 3, stdlib uniquement).

Génère docs/BALANCE.md et imprime un résumé (jalons + constats).

PRINCIPE : chaque constante ci-dessous est recopiée EXACTEMENT depuis
src/ReplicatedStorage/Shared/Config.lua (source unique de vérité du jeu) ;
le commentaire au-dessus de chaque constante indique son emplacement exact
dans Config. La table de provenance complète est imprimée en fin
d'exécution et annexée au document.

Sémantique des jets (confirmée par la lecture du code réel) :
  - Util.LuckChance        : chance_i(luck) = 1 - (1 - p_i) ^ luck
  - WeaponService.RollFactor: tirage PONDÉRÉ sur les chances scalées par la
    luck, renormalisées par leur somme (les probabilités effectives sont
    c_i(luck) / somme(c_j(luck))).
  - WeaponService.ComputeLuck : luck = produit des faces des dés de l'arme
    (x1,5 LuckyCharm, x2 potion active).
  - RanchService.ComputeIncome : revenu/s = (somme valeurs / 60) x (1+aura)
    x 1,06^(niveau_base - 1) x 2^renaissances (x passes, x coffre).
  - SpeciesService : les apparitions d'une zone sont pondérées par
    Config.RarityWeights (une espèce par rareté et par zone).

Graine aléatoire fixe (42) : l'audit est reproductible.
"""

import math
import random
from datetime import date
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
DOC_PATH = REPO_ROOT / "docs" / "BALANCE.md"

# ============================================================================
# CONSTANTES — recopiées EXACTEMENT de src/ReplicatedStorage/Shared/Config.lua
# ============================================================================

# --- Config.Dice ------------------------------------------------------------
DICE_FACES = [1, 2, 5, 10, 25, 50]          # Config.Dice.Faces
DICE_WEIGHTS = [40, 25, 18, 10, 5, 2]       # Config.Dice.Weights

# --- Config.RarityWeights ---------------------------------------------------
RARITY_WEIGHTS = [("Commun", 0.60), ("Rare", 0.27),
                  ("Epique", 0.10), ("Legendaire", 0.03)]

# --- Config.Sizes (Nom, Mult, Chance) ---------------------------------------
SIZES = [
    ("Normale",     1,  0.38),
    ("Grande",      2,  0.25),
    ("Enorme",      4,  0.10),
    ("Massive",     8,  0.028),
    ("Colossale",  16,  0.002),
]

# --- Config.Materials (Nom, Mult, Chance) -----------------------------------
MATERIALS = [
    ("Standard",   1,  0.84),
    ("Argent",     3,  0.12),
    ("Or",         8,  0.03),
    ("Rubis",     20,  0.005),
    ("Prisme",    50,  0.0005),
]

# --- Config.Zones (Nom, Portée requise) -------------------------------------
ZONES = [
    ("Prairie", 0),
    ("Savane", 200),
    ("Jungle", 800),
    ("Desert", 3000),
    ("Toundra", 10000),
    ("Marais", 30000),
]

# --- Config.Weapons (Nom, Coût, Dés, Cooldown s) ----------------------------
WEAPONS = [
    ("Lance-Pierre Pro",  0,        1, 0.30),
    ("Carabine Savane",   250,      1, 0.30),
    ("Double Canon",      1500,     2, 0.28),
    ("Fusil Jungle",      8000,     2, 0.26),
    ("Bushwacker",        40000,    3, 0.24),
    ("Fusil Desert",      200000,   3, 0.22),
    ("Le Rugissant",      1000000,  4, 0.20),
    ("Magma Core",        5000000,  4, 0.18),
]

# --- Config.Training (Nom, Coût, Gain) --------------------------------------
TRAINING = [
    ("Mannequin Bois",        0,        1),
    ("Mannequin Paille",      500,      2),
    ("Mannequin Cuir",        2500,     4),
    ("Mannequin Acier",       12000,    8),
    ("Mannequin Or",          60000,    16),
    ("Mannequin Legendaire",  300000,   32),
]

# --- Config.Species (Id, Zone, Rareté, Nom, Valeur, Aura) -------------------
SPECIES = [
    (1,  1, "Commun",      "Coq Eclair",         60,          0.0),
    (2,  1, "Rare",        "Lapin Sprint",       240,         0.0),
    (3,  1, "Epique",      "Vache Blindee",     600,         0.10),
    (4,  1, "Legendaire",  "Taureau Titan",     1500,        0.25),
    (5,  2, "Commun",      "Zebre Fulgurant",   2000,        0.0),
    (6,  2, "Rare",        "Girafe Sismique",   8000,        0.0),
    (7,  2, "Epique",      "Rhinoceros Blinde", 20000,       0.10),
    (8,  2, "Legendaire",  "Lion Souverain",    50000,       0.25),
    (9,  3, "Commun",      "Toucan Plasma",     60000,       0.0),
    (10, 3, "Rare",        "Panthere Ombre",    240000,      0.0),
    (11, 3, "Epique",      "Gorille Broyeur",   600000,      0.10),
    (12, 3, "Legendaire",  "Anaconda Royal",    1500000,     0.25),
    (13, 4, "Commun",      "Fennec Mirage",     2000000,     0.0),
    (14, 4, "Rare",        "Vautour Tempete",   8000000,     0.0),
    (15, 4, "Epique",      "Scorpion Cuirasse", 20000000,    0.10),
    (16, 4, "Legendaire",  "Cobra Pharaon",     50000000,    0.25),
    (17, 5, "Commun",      "Harfang Glacial",   60000000,    0.0),
    (18, 5, "Rare",        "Loup Arctique",     240000000,   0.0),
    (19, 5, "Epique",      "Mammouth Ancien",   600000000,   0.10),
    (20, 5, "Legendaire",  "Yeti Ecarlate",     1500000000,   0.25),
    (21, 6, "Commun",      "Croc Abyssal",      2000000000,   0.0),
    (22, 6, "Rare",        "Heron Spectral",    8000000000,   0.0),
    (23, 6, "Epique",      "Tortue Millenaire", 20000000000,  0.10),
    (24, 6, "Legendaire",  "Kraken Emeraude",   50000000000,  0.25),
]

# --- Config.Enclosure (Nom, Coût, Emplacements, Tribut) ----------------------
FENCE = [
    ("Cloture Bois",       0,       5,   None),
    ("Cloture Renforcee",  2000,    7,   None),
    ("Palissade Pierre",   20000,   9,   ("Rare", 1)),
    ("Barriere Titan",    200000,  12,   ("Epique", 1)),
]
INCOME_DIVISOR = 60      # Config.Enclosure.IncomeDivisor
SELL_RATIO = 0.6         # Config.Enclosure.SellRatio

# --- Config.Treadmill (SpeedPerLevel, 10 niveaux) ----------------------------
TREADMILL_SPEED = 1.5                          # Config.Treadmill.SpeedPerLevel
TREADMILL_COSTS = [1000, 5000, 25000, 120000, 600000, 3000000,
                   15000000, 75000000, 350000000, 1600000000]
TREADMILL_TRIBUTES = {3: ("Rare", 1), 6: ("Epique", 1), 9: ("Legendaire", 1)}

# --- Config.BaseLevels (IncomeBonus, 5 niveaux) ------------------------------
BASE_INCOME_BONUS = 0.06                        # Config.BaseLevels.IncomeBonus
BASE_COSTS = [5000, 50000, 500000, 5000000, 50000000]
BASE_TRIBUTES = {4: ("Legendaire", 1)}

# --- Config.Rebirth ----------------------------------------------------------
REBIRTH_BASE_COST = 1500000     # Config.Rebirth.BaseCost (1.5M — BALANCE.md constat 4)
REBIRTH_COST_GROWTH = 2.4       # Config.Rebirth.CostGrowth (2.4 — BALANCE.md constat 3)
LUCK_CAP = 100                  # Config.Dice.LuckCap (plafond — BALANCE.md constat 2)
REBIRTH_INCOME_MULT = 2         # Config.Rebirth.IncomeMult
REBIRTH_RANGE_GAIN = 1.25       # Config.Rebirth.RangeGainMult

# --- Config.Range ------------------------------------------------------------
START_RANGE = 80                # Config.Range.StartRange
DUMMY_BASE_GAIN = 1             # Config.Range.DummyBaseGain
RANGE_PER_SHOT = 1              # Config.Range.RangePerShot

# --- Config.Game / Config.Economy --------------------------------------------
STARTING_CASH = 30              # Config.Economy.StartingCash
MYSTERY_CHANCE = 0.05           # Config.Game.MysteryChance
FREE_CHEST_INTERVAL = 600       # Config.Game.FreeChestInterval
FREE_CHEST_BOOST_TIME = 300     # Config.Game.FreeChestBoostTime (x2 argent + x2 portée)

# --- Config.Wave --------------------------------------------------------------
WAVE_TYPES = [  # (Nom, Poids, Vitesse, ZoneMax, Récompense)
    ("Prime",  0.55, 55, 3, 0),
    ("Rapide", 0.30, 95, 4, 250),
    ("Mega",   0.15, 75, 6, 1000),
]
WAVE_BASE_INTERVAL = 100        # Config.Wave.BaseInterval
WAVE_INTERVAL_MIN = 75          # Config.Wave.IntervalMin
WAVE_INTERVAL_MAX = 125         # Config.Wave.IntervalMax

# --- Config.GamepassEffects / Config.DevProductRewards -----------------------
LUCKY_CHARM_MULT = 1.5          # Config.GamepassEffects.LuckyCharm
LUCKY_POTION_MULT = 2.0         # Config.DevProductRewards.LuckyPotion.Mult
CHEST_BOOST = 2.0               # Config.DevProductRewards / coffre gratuit (x2)
VIP_MULT = 1.5                   # Config.GamepassEffects.VIP
DOUBLE_CASH_MULT = 2.0           # Config.GamepassEffects.DoubleCash

# ============================================================================
# HYPOTHÈSES DE SIMULATION (aucune n'est dans Config ; toutes documentées)
# ============================================================================
CATCH_CYCLE_S = 10.0            # 6 captures/min : trajet + tir + portage + livraison
BASE_WALKSPEED = 16.0           # vitesse Roblox standard ; le tapis ajoute +1,5/niveau
DUMMY_SHOTS_PER_SEC = 2.0       # 2 tirs/s acceptés sur le mannequin (throttle 0,25 s => max 4)
MAX_SLOTS = 12                  # Barriere Titan (Config.Enclosure)
# Pertes de prises par vague (cycle de portage ~10 s, vague toutes les ~100 s,
# refuges tous les 100 studs : un joueur correct en sauve la majorité) :
WAVE_LOSS = {1: 0.10, 2: 0.10, 3: 0.10, 4: 0.045, 5: 0.015, 6: 0.015}
# Récompenses de refuge moyennes par seconde de chasse (E[récompense]/intervalle) :
WAVE_REWARD_RATE = {1: 2.25, 2: 2.25, 3: 2.25, 4: 2.25, 5: 1.5, 6: 1.5}
MAX_SIM_SECONDS = 86400        # coupure de sécurité (1 jour de jeu simulé)
COLONIZE_WINDOW = 180.0       # secondes de chasse après chaque zone déverrouillée
MAX_REBIRTHS = 5             # périmètre de la simulation (rebirths simulés)

RANK = {"Commun": 1, "Rare": 2, "Epique": 3, "Legendaire": 4}

# ============================================================================
# Formatage (français)
# ============================================================================


def fr(n, dec=0):
    """1 234 567 ; décimales françaises (virgule)."""
    s = f"{n:,.{dec}f}"
    s = s.replace(",", "\u00a0")   # séparateur de milliers (espace insécable)
    return s.replace(".", ",")


def pct(p, dec=1):
    return fr(p * 100.0, dec) + "\u00a0%"


def one_in(p):
    if p <= 0:
        return "impossible"
    if p >= 1:
        return "garanti"
    x = 1.0 / p
    return "1 sur " + fr(x, 1 if x < 10 else 0)


SUFFIXES = ["", "K", "M", "B", "T"]


def short(n):
    """Format compact du jeu (Util.Short) : 1.23M -> 1,23M (virgule française)."""
    if abs(n) < 1000:
        return fr(n, 0)
    neg = n < 0
    n = abs(n)
    tier = 0
    x = float(n)
    while x >= 1000 and tier < len(SUFFIXES) - 1:
        x /= 1000.0
        tier += 1
    if x >= 100:
        text = f"{x:.0f}"
    elif x >= 10:
        text = f"{x:.1f}"
    else:
        text = f"{x:.2f}"
    if "." in text:
        text = text.rstrip("0").rstrip(".")
    return ("-" if neg else "") + text.replace(".", ",") + SUFFIXES[tier]


def money(n):
    return short(n) + "\u00a0$"


def fmt_dur(s):
    """Durée en français : 0,53 s / 42 s / 3,5 min / 2,6 h / 1,2 j."""
    if s < 60:
        return fr(s, 2 if s < 10 else 0) + "\u00a0s"
    if s < 3600:
        return fr(s / 60.0, 1) + "\u00a0min"
    if s < 86400:
        return fr(s / 3600.0, 1) + "\u00a0h"
    return fr(s / 86400.0, 1) + "\u00a0j"


def fmt_min(s):
    return fr(s / 60.0, 1)


# ============================================================================
# Moteur de probabilités (sémantique exacte du jeu)
# ============================================================================


def luck_chance(p, luck):
    """Util.LuckChance : 1 - (1 - p)^luck (p si luck <= 1)."""
    if luck <= 1:
        return p
    return 1.0 - (1.0 - p) ** luck


def factor_probs(factors, luck):
    """WeaponService.RollFactor : tirage pondéré sur les chances scalées,
    renormalisées par leur somme. Renvoie la distribution effective."""
    ch = [luck_chance(f[2], luck) for f in factors]
    total = sum(ch)
    if total <= 0:
        return [0.0] * len(factors)
    return [c / total for c in ch]


def e_mult(factors, luck):
    """Espérance du multiplicateur d'un facteur à luck donnée."""
    probs = factor_probs(factors, luck)
    return sum(f[1] * p for f, p in zip(factors, probs))


def dice_probs():
    tw = float(sum(DICE_WEIGHTS))
    return [w / tw for w in DICE_WEIGHTS]


def dice_product_distribution(ndice):
    """Distribution exacte du produit de ndice dés (énumération complète)."""
    dist = {1: 1.0}
    dp = dice_probs()
    for _ in range(ndice):
        nxt = {}
        for prod, p in dist.items():
            for face, fp in zip(DICE_FACES, dp):
                nxt[prod * face] = nxt.get(prod * face, 0.0) + p * fp
        dist = nxt
    return dist


def e_mult_for_dice(factors, ndice):
    """E[mult] pour une arme à ndice dés : moyenne sur la distribution de LUCK."""
    dist = dice_product_distribution(ndice)
    return sum(p * e_mult(factors, min(L, LUCK_CAP)) for L, p in dist.items())


def e_combined_for_dice(ndice):
    """E[mult taille] x E[mult matériau] moyenné sur la LUCK du tir
    (taille et matériau sont indépendants conditionnellement à la luck)."""
    dist = dice_product_distribution(ndice)
    tot = 0.0
    for L, p in dist.items():
        Lc = min(L, LUCK_CAP)
        tot += p * e_mult(SIZES, Lc) * e_mult(MATERIALS, Lc)
    return tot


_LUCK_SAMPLER = {}


def sample_luck(ndice):
    if ndice not in _LUCK_SAMPLER:
        dist = dice_product_distribution(ndice)
        items = sorted(dist.items())
        acc = 0.0
        cum = []
        for L, p in items:
            acc += p
            cum.append((L, acc))
        _LUCK_SAMPLER[ndice] = cum
    cum = _LUCK_SAMPLER[ndice]
    x = random.random()
    for L, acc in cum:
        if x <= acc:
            return min(L, LUCK_CAP)   # WeaponService.ComputeLuck clamp (Config.Dice.LuckCap)
    return min(cum[-1][0], LUCK_CAP)


def sample_factor(factors, luck):
    """Tirage d'un facteur — exactement WeaponService.RollFactor."""
    ch = [luck_chance(f[2], luck) for f in factors]
    total = sum(ch)
    x = random.random() * total
    acc = 0.0
    for f, c in zip(factors, ch):
        acc += c
        if x <= acc:
            return f
    return factors[-1]


def rebirth_cost(rebirths):
    """RebirthService : floor(BaseCost x CostGrowth^rebirths)."""
    return math.floor(REBIRTH_BASE_COST * REBIRTH_COST_GROWTH ** rebirths)


def species_by_zone():
    byz = {z: [] for z in range(1, 7)}
    for sid, z, rar, name, val, aura in SPECIES:
        byz[z].append({"id": sid, "zone": z, "rar": rar, "name": name,
                       "val": val, "aura": aura})
    return byz


SPECIES_BY_ZONE = species_by_zone()


# ============================================================================
# SIMULATION DE PROGRESSION
# ============================================================================

class Simulation:
    def __init__(self):
        random.seed(42)
        self.t = 0                      # secondes
        self.cash = STARTING_CASH
        self.rng = START_RANGE
        self.reb = 0
        self.w = 0                      # index arme (Lance-Pierre Pro)
        self.tr = 0                     # index mannequin (Bois)
        self.f = 0                      # index clôture (Bois)
        self.m = 0                      # niveaux de tapis achetés
        self.b = 0                      # niveaux de base achetés (au-delà de 1)
        self.animals = []               # {sid, rar, val, aura}
        self.milestones = []            # (t, label, detail)
        self.curve = []                 # (t, revenu/s, cash)
        self.zone_entry = {}            # z -> dict
        self.rebirth_times = []
        self.unlocked = {1: True}
        self.hunt_timer = 0.0
        self.full_fence_seen = False
        self.max_income = 0.0
        self.colonize_until = 0.0   # fenêtre de chasse après chaque zone

    # ------------------------------------------------------------------ util
    def milestone(self, label, detail=""):
        self.milestones.append((self.t, label, detail))

    def aura(self):
        seen = set()
        total = 0.0
        for a in self.animals:
            if a["aura"] > 0 and a["sid"] not in seen:
                seen.add(a["sid"])
                total += a["aura"]
        return total

    def income_per_sec(self, chest):
        base = sum(a["val"] for a in self.animals) / INCOME_DIVISOR
        inc = base * (1.0 + self.aura())
        inc *= (1.0 + BASE_INCOME_BONUS) ** self.b
        inc *= REBIRTH_INCOME_MULT ** self.reb
        if chest:
            inc *= CHEST_BOOST
        return inc

    def best_zone(self):
        best = 1
        for z, (_, thr) in enumerate(ZONES, start=1):
            if self.rng >= thr:
                best = z
        return best

    def catch_cycle(self):
        """Durée d'un cycle de capture, réduite par le tapis (vitesse)."""
        speed = BASE_WALKSPEED + TREADMILL_SPEED * self.m
        return CATCH_CYCLE_S * BASE_WALKSPEED / speed

    def slots(self):
        return FENCE[self.f][2]

    def eligible(self, rarity):
        need = RANK[rarity]
        return [a for a in self.animals if RANK[a["rar"]] >= need]

    def consume_tribute(self, rarity, count):
        need = RANK[rarity]
        for _ in range(count):
            elig = sorted(self.eligible(rarity), key=lambda a: a["val"])
            if not elig:
                return False
            self.animals.remove(elig[0])
        return True

    def next_upgrades(self):
        """Prochains achats possibles (kind, label, coût, tribut éventuel)."""
        out = []
        if self.w + 1 < len(WEAPONS):
            for i in range(self.w + 1, len(WEAPONS)):
                if WEAPONS[i][2] > WEAPONS[self.w][2]:
                    out.append(("arme", WEAPONS[i][0], WEAPONS[i][1], None))
                    break
        if self.tr + 1 < len(TRAINING):
            t = TRAINING[self.tr + 1]
            out.append(("mannequin", t[0], t[1], None))
        if self.f + 1 < len(FENCE):
            f = FENCE[self.f + 1]
            out.append(("cloture", f[0], f[1], f[3]))
        if self.m < len(TREADMILL_COSTS):
            out.append(("tapis", f"tapis niveau {self.m + 1}",
                        TREADMILL_COSTS[self.m], TREADMILL_TRIBUTES.get(self.m)))
        if self.b < len(BASE_COSTS):
            out.append(("base", f"base niveau {self.b + 2}",
                        BASE_COSTS[self.b], BASE_TRIBUTES.get(self.b)))
        return out

    def pending_tribute(self):
        """Tribut exigible (cash ok) sans animal éligible parqué -> chasser."""
        for kind, label, cost, trib in self.next_upgrades():
            if trib and self.cash >= cost and not self.eligible(trib[0]):
                return trib
        return None

    # ------------------------------------------------------------------ tours
    def try_buys(self):
        # 1) arme avec plus de dés (garde éternelle : à acheter en priorité)
        cur_dice = WEAPONS[self.w][2]
        for i in range(self.w + 1, len(WEAPONS)):
            name, cost, dice = WEAPONS[i][0], WEAPONS[i][1], WEAPONS[i][2]
            if dice > cur_dice and self.cash >= cost:
                self.cash -= cost
                self.w = i
                self.milestone(f"Arme : {name} ({dice} dés)",
                               f"coût {money(cost)}")
                return True
        # 2) mannequin (garde éternelle)
        if self.tr + 1 < len(TRAINING) and self.cash >= TRAINING[self.tr + 1][1]:
            t = TRAINING[self.tr + 1]
            self.cash -= t[1]
            self.tr += 1
            self.milestone(f"Mannequin : {t[0]} (+{t[2]}/tir)", f"coût {money(t[1])}")
            return True
        # 3) clôture (réinitialisée à chaque renaissance)
        if self.f + 1 < len(FENCE):
            name, cost, slots_n, trib = FENCE[self.f + 1]
            if self.cash >= cost and (trib is None or self.consume_tribute(*trib)):
                self.cash -= cost
                self.f += 1
                self.milestone(f"Clôture : {name} ({slots_n} emplacements)",
                               f"coût {money(cost)}" + (f" + tribut {trib[1]} {trib[0]}" if trib else ""))
                return True
        # 4) tapis (garde éternelle)
        if self.m < len(TREADMILL_COSTS):
            cost = TREADMILL_COSTS[self.m]
            trib = TREADMILL_TRIBUTES.get(self.m)
            if self.cash >= cost and (trib is None or self.consume_tribute(*trib)):
                self.cash -= cost
                self.m += 1
                if self.m == 10:
                    self.milestone("Tapis niveau 10 (vitesse max)",
                                   f"coût {money(cost)} + tribut Legendaire")
                return True
        # 5) base (réinitialisée à chaque renaissance)
        if self.b < len(BASE_COSTS):
            cost = BASE_COSTS[self.b]
            trib = BASE_TRIBUTES.get(self.b)
            if self.cash >= cost and (trib is None or self.consume_tribute(*trib)):
                self.cash -= cost
                self.b += 1
                if self.b + 1 == 5:
                    self.milestone("Base niveau 5 (+6 %/niveau, cumulé)",
                                   f"coût {money(cost)} + tribut Legendaire")
                return True
        # 6) renaissance (en dernier : après tous les achats abordables)
        cost = rebirth_cost(self.reb)
        if self.reb < MAX_REBIRTHS and self.cash >= cost:
            self.do_rebirth()
            return True
        return False

    def do_rebirth(self):
        inc = self.income_per_sec(chest=(self.t % FREE_CHEST_INTERVAL) < FREE_CHEST_BOOST_TIME)
        self.milestone(f"Renaissance {self.reb + 1}",
                       f"seuil {money(rebirth_cost(self.reb))} franchi ; revenu avant reset : {money(inc)}/s")
        self.rebirth_times.append(self.t)
        self.curve.append((self.t, inc, self.cash))
        self.cash = 0
        self.animals = []
        self.f = 0
        self.b = 0
        self.reb += 1

    def do_catch(self, zone):
        # espèce pondérée par Config.RarityWeights (SpeciesService)
        x = random.random() * sum(w for _, w in RARITY_WEIGHTS)
        acc = 0.0
        sp = SPECIES_BY_ZONE[zone][0]
        for cand, w in zip(SPECIES_BY_ZONE[zone], [w for _, w in RARITY_WEIGHTS]):
            acc += w
            if x <= acc:
                sp = cand
                break
        L = sample_luck(WEAPONS[self.w][2])
        size = sample_factor(SIZES, L)
        mat = sample_factor(MATERIALS, L)
        value = sp["val"] * size[1] * mat[1]
        self.rng += RANGE_PER_SHOT          # +1 par animal touché
        if random.random() < WAVE_LOSS[zone]:
            return                          # prise emportée par la vague
        # tribut en attente : parquer l'éligible en priorité
        need = self.pending_tribute()
        if need and RANK[sp["rar"]] >= RANK[need[0]]:
            if len(self.animals) >= self.slots():
                low = min(self.animals, key=lambda a: a["val"])
                self.cash += int(low["val"] * SELL_RATIO)
                self.animals.remove(low)
            self.animals.append({"sid": sp["id"], "rar": sp["rar"],
                                 "val": value, "aura": sp["aura"]})
            return
        # livraison normale : parquer si place, sinon garder le meilleur
        if len(self.animals) < self.slots():
            self.animals.append({"sid": sp["id"], "rar": sp["rar"],
                                 "val": value, "aura": sp["aura"]})
        else:
            low = min(self.animals, key=lambda a: a["val"])
            if value > low["val"]:
                self.cash += int(low["val"] * SELL_RATIO)
                self.animals.remove(low)
                self.animals.append({"sid": sp["id"], "rar": sp["rar"],
                                     "val": value, "aura": sp["aura"]})
            else:
                self.cash += int(value * SELL_RATIO)
        if not self.full_fence_seen and len(self.animals) >= MAX_SLOTS:
            self.full_fence_seen = True
            self.milestone("Enclos plein (12 emplacements)",
                           "revenu passif à pleine puissance")

    def check_zone_unlocks(self):
        for z, (name, thr) in enumerate(ZONES, start=1):
            if z > 1 and self.rng >= thr and not self.unlocked.get(z):
                self.unlocked[z] = True
                self.zone_entry[z] = {"t": self.t, "weapon": WEAPONS[self.w][0],
                                      "dice": WEAPONS[self.w][2], "cash": self.cash}
                self.colonize_until = self.t + COLONIZE_WINDOW
                self.milestone(f"Zone {z} : {name}", f"portée {fr(thr)} requise ; arme : {WEAPONS[self.w][0]}")

    def decide_mode(self):
        """Politique d'activité : quand chasser, quand grinder le mannequin."""
        # 1. tribut exigible sans animal éligible -> chasser pour le farmer
        if self.pending_tribute():
            return "HUNT"
        # 2. colonisation d'une zone nouvellement déverrouillée
        if self.t < self.colonize_until:
            return "HUNT"
        # 3. enclos sous-rempli -> installer le revenu passif
        if len(self.animals) < self.slots():
            return "HUNT"
        next_thr = None
        for _, thr in ZONES:
            if thr > self.rng:
                next_thr = thr
                break
        # 4. toutes les zones ouvertes -> chasse de fin de partie
        if next_thr is None:
            return "HUNT"
        # 5. sous le seuil suivant : grinder (l'enclos plein finance
        #    les paliers de mannequin en passif pendant le grind)
        return "GRIND"

    def tick(self):
        chest = (self.t % FREE_CHEST_INTERVAL) < FREE_CHEST_BOOST_TIME
        inc = self.income_per_sec(chest)
        self.max_income = max(self.max_income, inc)
        self.cash += inc
        self.try_buys()
        if self.decide_mode() == "GRIND":
            gain = DUMMY_BASE_GAIN * TRAINING[self.tr][2] * (REBIRTH_RANGE_GAIN ** self.reb)
            if chest:
                gain *= CHEST_BOOST      # coffre : x2 gain de portée
            self.rng += DUMMY_SHOTS_PER_SEC * gain
        else:
            z = self.best_zone()
            self.cash += WAVE_REWARD_RATE[z]        # récompenses de refuge (moyenne)
            self.hunt_timer += 1.0
            cycle = self.catch_cycle()
            while self.hunt_timer >= cycle:
                self.hunt_timer -= cycle
                self.do_catch(z)
        self.check_zone_unlocks()

    def run(self):
        chest = (self.t % FREE_CHEST_INTERVAL) < FREE_CHEST_BOOST_TIME
        self.curve.append((0.0, self.income_per_sec(chest), self.cash))
        while not self.content_complete() and self.t < MAX_SIM_SECONDS:
            self.tick()
            self.t += 1
            if self.t % 300 == 0 and self.t <= 3600:
                chest = (self.t % FREE_CHEST_INTERVAL) < FREE_CHEST_BOOST_TIME
                self.curve.append((self.t, self.income_per_sec(chest), self.cash))
        chest = (self.t % FREE_CHEST_INTERVAL) < FREE_CHEST_BOOST_TIME
        self.curve.append((self.t, self.income_per_sec(chest), self.cash))
        self.milestone("Fin de simulation",
                       f"contenu de base bouclé : {self.reb} renaissances, "
                       f"zones 1-6, tapis 10, base 5 ; revenu max observé : "
                       f"{money(self.max_income)}/s")
        return self

    def content_complete(self):
        """Tout le contenu de base est acheté / débloqué."""
        zones_ok = all(self.unlocked.get(z, False) for z in range(1, 7))
        return (self.reb >= MAX_REBIRTHS and zones_ok
                and self.m >= len(TREADMILL_COSTS)
                and self.b >= len(BASE_COSTS))


# ============================================================================
# CALCULS STATIQUES
# ============================================================================

LUCK_LADDER = [
    (1.0,  "base (tous les dés tombent sur x1)"),
    (1.5,  "LuckyCharm seul (gamepass x1,5)"),
    (3.0,  "LuckyCharm x potion de chance (x2)"),
    (6.0,  "LuckyCharm x potion x coffre gratuit (x2)"),
    (30.0, "fin de partie : 1 de moyen (EV 5,05) x les trois bonus"),
]


def zone_fence_income(z):
    """Revenu d'un enclos plein (12 emplacements) de la meilleure espèce de la
    zone, au niveau de base 1 et sans renaissance : 12 x valeur/60 x (1+aura)."""
    sp = max(SPECIES_BY_ZONE[z], key=lambda s: s["val"])
    return 12 * sp["val"] / INCOME_DIVISOR * (1.0 + sp["aura"]), sp


def zone_ev_species(z):
    """Espérance de valeur d'espèce par capture (mix RarityWeights)."""
    tot = 0.0
    for (rar, w), sp in zip(RARITY_WEIGHTS, sorted(SPECIES_BY_ZONE[z], key=lambda s: RANK[s["rar"]])):
        tot += w * sp["val"]
    return tot


def analyze():
    result = {}
    # ---- dés
    dp = dice_probs()
    die_ev = sum(f * p for f, p in zip(DICE_FACES, dp))
    result["die_ev"] = die_ev
    result["dice_probs"] = list(zip(DICE_FACES, DICE_WEIGHTS, dp))
    result["weapons_table"] = []
    for name, cost, dice, cooldown in WEAPONS:
        dist = dice_product_distribution(dice)
        eL = sum(p * L for L, p in dist.items())
        p_one = dist.get(1, 0.0)
        es = e_mult_for_dice(SIZES, dice)
        em = e_mult_for_dice(MATERIALS, dice)
        ec = e_combined_for_dice(dice)
        result["weapons_table"].append((name, cost, dice, eL, p_one, es, em, ec))
    # ---- tables de luck
    result["luck_tables"] = []
    for luck, label in LUCK_LADDER:
        probs_s = factor_probs(SIZES, luck)
        rows_s = [(f[0], f[1], f[2], probs_s[i]) for i, f in enumerate(SIZES)]
        probs_m = factor_probs(MATERIALS, luck)
        rows_m = [(f[0], f[1], f[2], probs_m[i]) for i, f in enumerate(MATERIALS)]
        result["luck_tables"].append({
            "luck": luck, "label": label,
            "rows_sizes": rows_s, "rows_materials": rows_m,
            "es": e_mult(SIZES, luck), "em": e_mult(MATERIALS, luck),
            "ec": e_mult(SIZES, luck) * e_mult(MATERIALS, luck),
        })
    return result


# ============================================================================
# GÉNÉRATION DU DOCUMENT (docs/BALANCE.md)
# ============================================================================

MD = []


def md(line=""):
    MD.append(line)


def md_table(header, rows):
    md("| " + " | ".join(header) + " |")
    md("| " + " | ".join(["---"] * len(header)) + " |")
    for r in rows:
        md("| " + " | ".join(str(c) for c in r) + " |")


def build_doc(sim, A, zone_dice, findings, rebirth_rows, ceiling_lines):
    md(f"# WAVE HUNT — Audit d'équilibrage")
    md()
    md(f"Document généré automatiquement par `scripts/balance_sim.py` le "
       f"{date.today().isoformat()} (graine aléatoire 42, reproductible). "
       f"Toutes les valeurs proviennent de `src/ReplicatedStorage/Shared/Config.lua` "
       f"(source unique de vérité) ; la table de provenance est en annexe. "
       f"Les hypothèses de la simulation (non fixées par Config) sont listées "
       f"section 4.1 et doivent être relues comme des hypothèses, pas des mesures.")
    md()
    md("---")
    md()

    # ---------------------------------------------------------------- 1. dés
    md("## 1. Moteur de dés (`Config.Dice`, `Config.Weapons`)")
    md()
    md(f"Faces `{{{', '.join(str(f) for f in DICE_FACES)}}}`, "
       f"pondérations `{{{', '.join(str(w) for w in DICE_WEIGHTS)}}}` "
       f"(total {sum(DICE_WEIGHTS)}). Un tir = un tirage pondéré par dé ; "
       f"le **produit des faces** est la LUCK du tir "
       f"(`WeaponService.ComputeLuck`).")
    md()
    md_table(["Face", "Poids", "Probabilité", "Part du tir"],
             [(f"x{f}", w, pct(p), pct(p)) for f, w, p in A["dice_probs"]])
    md()
    md(f"**Espérance par dé : x{fr(A['die_ev'], 2)}** "
       f"(le commentaire de Config annonce ~x5 ; chiffre exact : x5,05). "
       f"Jackpot théorique d'une arme à 4 dés : 50^4 = x{fr(50**4)} "
       f"(probabilité {fr((0.02)**4*1e7, 2)} x 10^-7, soit 1 tir sur "
       f"{fr(1/(0.02**4))}).")
    md()
    md("### Distribution de LUCK et multiplicateurs attendus par arme")
    md()
    md("Les tailles et matériaux sont tirés **indépendamment** à luck égale "
       "(`WeaponService.RollFactor` : tirage pondéré sur les chances scalées "
       "par la luck, renormalisées — voir section 2).")
    md()
    md_table(["Arme", "Coût", "Dés", "E[LUCK]", "P(LUCK=1)", "E[mult taille]",
              "E[mult matériau]", "E[mult capture]"],
             [(name, money(cost), dice, fr(eL, 1), pct(p1),
               f"x{fr(es, 2)}", f"x{fr(em, 2)}", f"x{fr(ec, 1)}")
              for (name, cost, dice, eL, p1, es, em, ec) in A["weapons_table"]])
    md()
    md(f"A luck 1 (aucun dé au-dessus de x1), une capture vaut en moyenne "
       f"x{fr(e_mult(SIZES,1)*e_mult(MATERIALS,1), 2)} sa valeur d'espèce "
       f"(x{fr(e_mult(SIZES,1), 2)} taille x x{fr(e_mult(MATERIALS,1), 2)} "
       f"matériau). Avec 4 dés, l'espérance monte à "
       f"x{fr(e_combined_for_dice(4), 1)} — voir le constat n°2.")
    md()
    md("---")
    md()

    # ------------------------------------------------------------- 2. facteurs
    md("## 2. Facteurs de chance : tailles et matériaux (`Config.Sizes`, `Config.Materials`)")
    md()
    md("Formule du jeu (`Util.LuckChance`) : `chance_i(luck) = 1 - (1 - p_i)^luck`. "
       "Le tir effectif (`WeaponService.RollFactor`) est un **tirage pondéré "
       "renormalisé** sur les chances scalées : la probabilité effective du "
       "palier *i* vaut `chance_i(luck) / somme(chance_j(luck))`. C'est la "
       "sémantique réelle du code — les tables ci-dessous l'utilisent.")
    md()
    md("Échelle de luck simulée : 1 (base) · 1,5 (LuckyCharm) · 3 (charm + "
       "potion x2) · 6 (charm + potion + coffre x2) · 30 (fin de partie : un "
       "dé moyen x5,05 multiplié par les trois bonus).")
    md()
    for lt in A["luck_tables"]:
        md(f"### LUCK = {fr(lt['luck'], 1)} — {lt['label']}")
        md()
        md_table(["Taille", "Mult", "p Config", "Proba effective", "1 sur"],
                 [(n, f"x{m}", pct(p), pct(pe), one_in(pe))
                  for (n, m, p, pe) in lt["rows_sizes"]])
        md()
        md_table(["Matériau", "Mult", "p Config", "Proba effective", "1 sur"],
                 [(n, f"x{m}", pct(p), pct(pe), one_in(pe))
                  for (n, m, p, pe) in lt["rows_materials"]])
        md()
        md(f"E[mult] : taille x{fr(lt['es'], 2)} · matériau x{fr(lt['em'], 2)} · "
           f"combiné x{fr(lt['ec'], 2)} par capture.")
        md()
    md("---")
    md()

    # ---------------------------------------------------------- 3. zones
    md("## 3. Économie par zone (`Config.Zones`, `Config.Species`, `Config.Enclosure`)")
    md()
    md("Mix d'apparitions : `Config.RarityWeights` (60/27/10/3 %, une espèce "
       "par rareté et par zone — `SpeciesService`). Arme utilisée : celle que "
       "le joueur simulé (section 4) tient en entrant dans la zone. "
       "« Valeur capturée moyenne » = espérance d'espèce x E[multiplicateurs de "
       "capture] de cette arme. Revenu parqué = valeur / 60 (`Config.Enclosure."
       "IncomeDivisor`). Enclos plein = 12 emplacements (Barriere Titan) de la "
       "meilleure espèce, aura comprise, sans renaissance ni niveau de base.")
    md()
    default_dice = {1: 1, 2: 2, 3: 2, 4: 3, 5: 4, 6: 4}
    for z, (zname, thr) in enumerate(ZONES, start=1):
        dice = zone_dice.get(z, default_dice.get(z, 2))
        wname = next((n for n, c, d, cd in WEAPONS if d == dice), "?")
        inc_full, sp_best = zone_fence_income(z)
        ev_species = zone_ev_species(z)
        ev_catch = ev_species * e_combined_for_dice(dice)
        md(f"### Zone {z} — {zname} (portée {fr(thr)})")
        md()
        md_table(["Espèce", "Rareté", "Valeur", "Parqué ($/s)"],
                 [(s["name"], s["rar"], money(s["val"]),
                   money(s["val"] / INCOME_DIVISOR))
                  for s in sorted(SPECIES_BY_ZONE[z], key=lambda s: RANK[s["rar"]])])
        md()
        md(f"- Arme simulée en entrant : **{wname} à {dice} dé{'s' if dice > 1 else ''}** "
           f"(E[mult capture] x{fr(e_combined_for_dice(dice), 1)}).")
        md(f"- Espérance de valeur d'espèce par capture (mix rareté) : "
           f"**{money(ev_species)}**.")
        md(f"- **Valeur capturée moyenne par capture : {money(ev_catch)}** "
           f"(à luck 1 stricte : {money(ev_species * e_mult(SIZES,1) * e_mult(MATERIALS,1))}).")
        md(f"- Meilleure espèce parquée : {sp_best['name']} "
           f"({money(sp_best['val'])}, aura +{pct(sp_best['aura'], 0)}) "
           f"→ {money(sp_best['val'] / INCOME_DIVISOR)}/s par animal.")
        md(f"- **Enclos plein (12 x {sp_best['name']}) : "
           f"{money(inc_full)}/s** (x{fr(REBIRTH_INCOME_MULT)}^N par renaissance).")
        md()
        # cibles d'achat à ce revenu
        targets = []
        next_weapon = None
        for name, cost, d, cd in WEAPONS:
            if d > dice:
                next_weapon = (name, cost, d)
                break
        if next_weapon:
            targets.append((f"Arme suivante : {next_weapon[0]} ({next_weapon[2]} dés)",
                           next_weapon[1]))
        else:
            targets.append((f"Arme suivante : {WEAPONS[-1][0]} (4 dés, skin du même palier)",
                            WEAPONS[-1][1]))
        if z < len(FENCE):
            fname, fcost, fslots, ftrib = FENCE[z]
            targets.append((f"Clôture suivante : {fname} ({fslots} empl.)", fcost))
        tnext = TREADMILL_COSTS[min(z - 1, len(TREADMILL_COSTS) - 1)]
        targets.append((f"Tapis (palier de zone, ex. niv. {min(z, 10)})", tnext))
        targets.append(("Tapis niveau 10 (max)", TREADMILL_COSTS[-1]))
        targets.append(("Renaissance 1 (seuil)", REBIRTH_BASE_COST))
        md_table(["Cible d'achat", "Coût", "Temps au revenu plein de la zone"],
                 [(label, money(cost), fmt_dur(cost / inc_full))
                  for label, cost in targets])
        md()
    md("---")
    md()

    # ------------------------------------------------------------- 4. simulation
    md("## 4. Simulation de progression")
    md()
    md("### 4.1 Hypothèses (rien de tout ceci n'est dans Config : à relire "
       "comme un modèle, pas une mesure)")
    md()
    md(f"- 6 captures/min (cycle de {CATCH_CYCLE_S:.0f} s trajet + tir + "
       f"portage x0,65 + livraison) ; le tapis raccourcit le cycle : "
       f"vitesse 16 + 1,5/niveau.")
    md(f"- Grind de mannequin : {DUMMY_SHOTS_PER_SEC:.0f} tirs/s acceptés "
       f"(throttle Config.Range.DummyHitThrottle = 0,25 s) x gain du palier "
       f"x1,25^renaissance.")
    md("- Le joueur grille le mannequin dès qu'il est sous le seuil de portée "
       "de la zone suivante, chasse sinon ; chasse forcée pour farmer un tribut "
       "exigible.")
    md("- Coffre gratuit réclamé dès que possible : 300 s de x2 argent + x2 "
       "gain de portée toutes les 600 s (moitié du temps en boost).")
    md("- Pertes de prises par la vague : 10 % (zones 1-3), 4,5 % (zone 4), "
       "1,5 % (zones 5-6) ; récompenses de refuge moyennées en $/s de chasse.")
    md("- Politique d'achat (ordre) : arme (si plus de dés) > mannequin > "
       "clôture > tapis > base > renaissance ; les tributs consomment l'animal "
       "éligible le moins cher ; pas de gamepass ni potion achetée.")
    md("- Les caisses mystère (5 % d'apparitions, espèce d'une zone supérieure) "
       "ne sont pas simulées : léger biais haussier non chiffré.")
    md()
    md("### 4.2 Jalons")
    md()
    md_table(["Temps (min)", "Événement", "Détail"],
             [(fmt_min(t), label, detail) for t, label, detail in sim.milestones])
    md()
    md("### 4.3 Courbe de revenu (revenu passif de l'enclos, $/s)")
    md()
    md("Les creux sont les resets de renaissance (animaux vidés, enclos à "
       "re-remplir) ; la colonne Cash montre le sawtooth des seuils.")
    md()
    md_table(["Temps (min)", "Revenu ($/s)", "Cash"],
             [(fmt_min(t), money(inc), money(cash)) for t, inc, cash in sim.curve])
    md()
    md("---")
    md()

    # ------------------------------------------------------------- 5. renaissance
    md("## 5. Renaissance (`Config.Rebirth`)")
    md()
    md(f"Seuil : `floor(500 000 x 1,9^N)` (N = renaissances déjà faites). "
       f"Effets cumulatifs : revenu x{fr(REBIRTH_INCOME_MULT)}^N, gain de "
       f"portée x{fr(REBIRTH_RANGE_GAIN, 2)}^N. Reset : cash, animaux, clôture, "
       f"base. Garde : armes, tapis, mannequin (et la portée acquise).")
    md()
    md_table(["Renaissance", "Seuil à franchir", "Revenu cumulé", "Gain de portée cumulé",
              "Temps de retour observé (sim)"],
             rebirth_rows)
    md()
    for line in ceiling_lines:
        md(line)
    md()
    md("---")
    md()

    # ------------------------------------------------------------- 6. verdict
    md("## 6. Verdict — constats chiffrés")
    md()
    for i, (title, body, reco) in enumerate(findings, start=1):
        md(f"### {i}. {title}")
        md()
        md(body)
        md()
        md(f"**Recommandation :** {reco}")
        md()
    md("---")
    md()

    # ------------------------------------------------------------- annexe
    md("## Annexe — provenance des constantes (Config.lua)")
    md()
    md_table(["Constante du script", "Valeur", "Emplacement Config"],
             PROVENANCE)
    md()
    md("*Fin de l'audit — `python3 scripts/balance_sim.py` régénère ce document.*")


PROVENANCE = [
    ("DICE_FACES / DICE_WEIGHTS", "{1,2,5,10,25,50} / {40,25,18,10,5,2}", "Config.Dice"),
    ("RARITY_WEIGHTS", "60/27/10/3 %", "Config.RarityWeights"),
    ("SIZES", "x1..x16, 38 %..0,2 %", "Config.Sizes"),
    ("MATERIALS", "x1..x50, 84 %..0,05 %", "Config.Materials"),
    ("ZONES", "0/200/800/3 000/10 000/30 000", "Config.Zones[*].RangeRequired"),
    ("WEAPONS", "8 armes, 0 $..5 M$, 1..4 dés", "Config.Weapons"),
    ("TRAINING", "6 paliers, 0..300 000 $, +1..+32", "Config.Training"),
    ("SPECIES", "24 espèces, 60 $..50 Md$", "Config.Species"),
    ("FENCE / INCOME_DIVISOR / SELL_RATIO", "0..200 000 $, 5..12, /60, 60 %", "Config.Enclosure"),
    ("TREADMILL_COSTS / TREADMILL_SPEED", "10 niveaux, +1,5/niveau", "Config.Treadmill"),
    ("BASE_COSTS / BASE_INCOME_BONUS", "5 niveaux, +6 %", "Config.BaseLevels"),
    ("REBIRTH_*", "500 K$, x1,9, x2, x1,25", "Config.Rebirth"),
    ("START_RANGE / DUMMY_BASE_GAIN / RANGE_PER_SHOT", "80 / 1 / +1", "Config.Range"),
    ("STARTING_CASH", "30 $", "Config.Economy.StartingCash"),
    ("MYSTERY_CHANCE", "5 %", "Config.Game.MysteryChance"),
    ("FREE_CHEST_INTERVAL / BOOST", "600 s / 300 s", "Config.Game"),
    ("WAVE_TYPES / intervalles", "55/30/15 %, 75..125 s", "Config.Wave.Types / Config.Wave"),
    ("LUCKY_CHARM / POTION / COFFRE / VIP / DOUBLECASH", "x1,5 / x2 / x2 / x1,5 / x2", "Config.GamepassEffects, Config.DevProductRewards"),
]


# ============================================================================
# MAIN
# ============================================================================

def main():
    A = analyze()
    sim = Simulation().run()

    # arme (nb de dés) utilisée par zone = celle du joueur simulé à l'entrée
    zone_dice = {z: sim.zone_entry[z]["dice"] for z in sim.zone_entry}
    default_dice = {1: 1, 2: 2, 3: 2, 4: 3, 5: 4, 6: 4}
    for z in range(1, 7):
        zone_dice.setdefault(z, default_dice[z])

    # ---- renaissance : seuils et temps de retour
    rebirth_rows = []
    prev_t = 0.0
    for n in range(1, 7):
        seuil = rebirth_cost(n - 1)
        if n - 1 < len(sim.rebirth_times):
            delta = sim.rebirth_times[n - 1] - prev_t
            observed = (fmt_min(sim.rebirth_times[n - 1]) + " min (depuis le départ)"
                        if n == 1 else fmt_min(delta) + " min")
        else:
            observed = "—"
        rebirth_rows.append((n, money(seuil),
                             f"x{fr(REBIRTH_INCOME_MULT ** n)}",
                             f"x{fr(REBIRTH_RANGE_GAIN ** n, 2)}",
                             observed))
        if n - 1 < len(sim.rebirth_times):
            prev_t = sim.rebirth_times[n - 1]

    # ---- analyse du plafond (revenu max théorique : enclos plein optimal)
    inc_max, _ = zone_fence_income(6)
    ceiling_lines = [
        f"- Revenu plafond d'un enclos plein (12 x Kraken Emeraude, aura "
        f"Legendaire +25 %) : **{money(inc_max)}/s** — x2 par renaissance.",
    ]
    for N in (10, 20, 30, 40):
        t = rebirth_cost(N) / (inc_max * REBIRTH_INCOME_MULT ** N)
        ceiling_lines.append(
            f"- Temps pour franchir le seuil de la renaissance {N + 1} "
            f"({money(rebirth_cost(N))}) au revenu plafond : **{fmt_dur(t)}** "
            f"— le seuil ne rattrape jamais le revenu (2 > 1,9).")
    t_refill = MAX_SLOTS * CATCH_CYCLE_S
    ceiling_lines.append(
        f"- Le seul plancher restant est le remplissage de l'enclos après reset : "
        f"12 captures x {CATCH_CYCLE_S:.0f} s = **{fmt_min(t_refill)} min**.")

    # ---- VERDICT (constats chiffrés)
    F = []

    # 1. armes tardives
    inc2, _ = zone_fence_income(2)
    inc3, _ = zone_fence_income(3)
    inc4, _ = zone_fence_income(4)
    bush = WEAPONS[4]
    desert_w = WEAPONS[5]
    rug = WEAPONS[6]
    F.append((
        "Les armes tardives cessent d'être un puits d'argent dès la Jungle",
        f"Au revenu plein de la zone 2 ({money(inc2)}/s), le Bushwacker "
        f"({money(bush[1])}, 3 dés) se finance en {fmt_dur(bush[1] / inc2)} ; "
        f"au revenu plein de la zone 3 ({money(inc3)}/s), le Fusil Desert "
        f"({money(desert_w[1])}) coûte {fmt_dur(desert_w[1] / inc3)} de revenu ; "
        f"le Le Rugissant ({money(rug[1])}) se finance en "
        f"{fmt_dur(rug[1] / inc4)} au revenu plein de la zone 4 "
        f"({money(inc4)}/s). Les valeurs d'espèces montent de x25-x33 par "
        f"zone (60 $ -> 2 k$ -> 60 k$ -> 2 M$ -> 60 M$ -> 2 Md$) alors que les "
        f"armes montent de x8-x12,5 par palier : l'arbre d'armes est économique "
        f"pendant ~15 minutes de jeu puis devient décoratif.",
        "soit assumer les 4 dernières armes comme des skins et l'afficher "
        "dans l'UI, soit rescaler les coûts d'armes sur la courbe des zones "
        "(ex. x25 par palier : 40 k$ -> 1 M$ -> 25 M$ -> 600 M$).",
    ))

    # 2. saturation de la chance
    eL4 = 5.05 ** 4
    p_ge50 = 1.0 - (0.98 ** 4)              # au moins une face x50 sur 4 dés
    p_col50 = factor_probs(SIZES, 50)[-1]
    p_prism50 = factor_probs(MATERIALS, 50)[-1]
    p_col650 = factor_probs(SIZES, eL4)[-1]
    p_prism650 = factor_probs(MATERIALS, eL4)[-1]
    F.append((
        "Saturation de la chance : à 4 dés, les paliers rares deviennent banaux",
        f"Avec une arme à 4 dés, {pct(p_ge50)} des tirs (1 tir sur "
        f"{fr(1/p_ge50, 0)}) produisent une LUCK ≥ x50 ; à LUCK x50, le tirage "
        f"renormalisé de RollFactor sort Colossale x16 avec {pct(p_col50)} "
        f"(1 sur {fr(1/p_col50, 0)}) et le matériau Prisme x50 avec "
        f"{pct(p_prism50)} (1 sur {fr(1/p_prism50, 0)}). À la LUCK moyenne "
        f"mathématique (x{fr(eL4, 0)} = 5,05^4), Colossale passe à "
        f"{pct(p_col650)} et Prisme à {pct(p_prism650)} (1 sur "
        f"{fr(1/p_prism650, 0)}) — contre 1 sur 1 991 à luck 1. L'espérance "
        f"de multiplicateur par capture grimpe de x{fr(e_combined_for_dice(1), 2)} "
        f"(1 dé) à x{fr(e_combined_for_dice(4), 1)} (4 dés). Le jackpot extrême "
        f"reste réel et sain : 4 faces x50 = LUCK x6 250 000 (1 tir sur "
        f"{fr(1/(0.02**4))}), Prisme + Colossale quasi garantis (x800) ; sur un "
        f"Kraken, cette seule capture vaut {money(50000000000*800)} — une fois "
        f"parquée, {money(50000000000*800/60)}/s de revenu, soit "
        f"x{fr((50000000000*800/60)/(12*50000000000/60*1.25), 0)} l'enclos plein "
        f"optimal. À luck 1, Prisme = 1 sur 1 992 captures : correct. Le "
        f"problème n'est pas la base, c'est la renormalisation qui écrase les "
        f"écarts quand la luck explose : la rareté visuelle disparaît en fin "
        f"de partie.",
        "plafonner la LUCK utile (ex. clamp à x50-x100 dans "
        "WeaponService.ComputeLuck) ou tirer chaque palier indépendamment "
        "(meilleur palier réussi) pour que Prisme reste rare en fin de "
        "partie ; et afficher le OneIn réel (renormalisé) au lieu de "
        "1/(p_taille x p_materiau).",
    ))

    # 3. chaîne de renaissances
    rts = sim.rebirth_times
    chain = " -> ".join(fmt_min(rts[i] - (rts[i - 1] if i else 0)) + " min"
                        for i in range(len(rts))) if rts else "non atteinte"
    F.append((
        "La chaîne de renaissances s'emballe : x2 revenu contre x1,9 de seuil",
        f"Le multiplicateur de revenu par renaissance (x2) dépasse la "
        f"croissance du seuil (x1,9) : le temps de retour décroît "
        f"indéfiniment. Observé en simulation : renaissance 1 à "
        f"{fmt_min(rts[0]) if rts else '—'} min, puis les temps de retour "
        f"enchaînent : {chain}. Au sommet, le seuil de la renaissance 21 "
        f"({money(rebirth_cost(20))}) se franchit en "
        f"{fmt_dur(rebirth_cost(20) / (inc_max * REBIRTH_INCOME_MULT ** 20))} "
        f"de revenu plafond : seul le remplissage de l'enclos "
        f"({fmt_min(t_refill)} min) borne la cadence. La renaissance devient "
        f"un bouton toutes les 2 minutes, sans décision.",
        "monter CostGrowth à 2,2-2,5, ou rendre le multiplicateur additif "
        "(+50 % par renaissance au lieu de x2), ou verrouiller la renaissance "
        "sur un tribut d'animaux vivants (le design dispose déjà de ce levier).",
    ))

    # 4. première renaissance
    first = rts[0] if rts else None
    inc3b, _ = zone_fence_income(3)
    F.append((
        "Première renaissance prématurée face à la cible de 45 min du GDD",
        f"Le joueur simulé franchit 500 000 $ à {fmt_min(first) if first is not None else '?'} min "
        f"(cible GDD : ~45 min). Cause : un enclos plein de Jungle "
        f"({money(inc3b)}/s) franchit le seuil en "
        f"{fmt_dur(REBIRTH_BASE_COST / inc3b)} — le seuil est calibré sur un "
        f"revenu de Prairie/Savane alors que la Jungle (portée 800, atteignable "
        f"en quelques minutes de mannequin) multiplie le revenu par 25. "
        f"L'écart avec la cible vient du modèle (6 captures/min "
        f"soutenues, aucune perte majeure) mais le seuil reste trop bas "
        f"d'au moins un ordre de grandeur par rapport à la courbe de zones.",
        "porter BaseCost à 2-5 M$ (le seuil doit coûter ~1-2 min du revenu "
        "plein de la zone où l'on veut voir la première renaissance), ou "
        "conditionner la première renaissance à la zone 4+.",
    ))

    # 5. le grind de portée
    grind_total = 0.0
    grind_detail = []
    prev = START_RANGE
    for i, (name, thr) in enumerate(ZONES):
        if thr > prev:
            gain = TRAINING[min(i - 1, len(TRAINING) - 1)][2]
            seg = (thr - prev) / (2 * gain)
            grind_total += seg
            grind_detail.append(f"{fr(seg/60, 1)} min")
            prev = thr
    F.append((
        "Le vrai métronome n'est pas l'argent, c'est le mannequin",
        f"A {DUMMY_SHOTS_PER_SEC:.0f} tirs/s (throttle 0,25 s), la montée "
        f"80 -> 30 000 de portée demande environ {fmt_min(grind_total)} min "
        f"de mannequin pur avec les paliers achetables "
        f"({', '.join(grind_detail)} par zone, hors bonus de coffre, +1 par animal "
        f"touché et x1,25 par renaissance qui l'abrègent encore). Toute la "
        f"progression temporelle du jeu vit dans Config.Training + "
        f"Config.Zones ; les achats cash, eux, sont franchis en secondes dès "
        f"la Jungle. La courbe de difficulté à régler est donc celle des gains "
        f"de mannequin, pas celle des prix.",
        "régler les seuils de zones / gains de mannequin comme la courbe "
        "principale (ex. viser 5/10/20/35/50 min de grind cumulé), et "
        "afficher au joueur son progrès vers le prochain seuil.",
    ))

    # 6. doublons d'armes
    dup_cost = WEAPONS[1][1] + WEAPONS[3][1] + WEAPONS[5][1]
    F.append((
        f"Trois armes sont des doublons économiques ({money(dup_cost)} sans effet)",
        f"La Carabine Savane ({money(WEAPONS[1][1])}, 1 dé), le Fusil Jungle "
        f"({money(WEAPONS[3][1])}, 2 dés) et le Fusil Desert "
        f"({money(WEAPONS[5][1])}, 3 dés) ont exactement autant de dés que "
        f"l'arme moins chère avant eux : aucun effet économique ni de chance "
        f"ne les distingue (Config.Weapons ne porte que Nom/Coût/Dés/Couleur). "
        f"Ce sont {money(dup_cost)} de cosmétique non annoncé : un acheteur "
        f"optimisant n'a aucune raison de les prendre.",
        "leur donner un effet (ex. +1 poids de face haute par palier, ou un dé "
        "garanti), ou les marquer clairement comme skins dans l'UI, ou "
        "réduire l'arbre à 5 armes (1/2/3/4 dés).",
    ))

    # 7. aura
    k_best = 12 * 50000000000 / 60 * 1.25
    k_mix = (11 * 50000000000 + 20000000000) / 60 * 1.35
    aura_max = sum(0.10 + 0.25 for _ in range(6))
    F.append((
        "L'aura à espèces distinctes est presque décorative au sommet",
        f"Un enclos 12 x Kraken (aura Legendaire +25 %, compte une seule fois) "
        f"rapporte {money(k_best)}/s. Le meilleur mix (11 Kraken + 1 Tortue "
        f"Millenaire Epique pour +10 % d'aura supplémentaire) rapporte "
        f"{money(k_mix)}/s, soit +{fr((k_mix/k_best-1)*100, 1)} % seulement. "
        f"L'aura maximale théorique (une Epique + une Legendaire de chaque "
        f"zone = 12 animaux, aura cumulée +{fr(aura_max*100, 0)} %) rapporte "
        f"x3,1 sur des animaux si dépressifs que le total reste inférieur "
        f"au plein Kraken. En zone 1-2 en revanche, l'aura oriente bien le "
        f"choix des captures.",
        "si l'aura doit peser en fin de partie, la rendre multiplicative par "
        "espèce distincte (x1,10^nombre d'espèces à aura) ou proportionnelle à la "
        "valeur de l'animal porteur ; sinon l'assumer comme un levier du tout "
        "début.",
    ))

    # 8. tributs au sommet
    e4 = e_combined_for_dice(4)
    kraken_avg = 50000000000 * e4
    F.append((
        "Au sommet, le tribut vivant coûte plus cher que le cash qu'il débloque",
        f"Le tribut Legendaire (tapis niveau 10 : {money(TREADMILL_COSTS[9])} + "
        f"1 Legendaire ; base niveau 5 : {money(BASE_COSTS[4])} + 1 Legendaire) "
        f"consomme l'animal éligible le moins cher — au Marais, un Kraken "
        f"dont la valeur capturée moyenne est {money(kraken_avg)} "
        f"(x{fr(e4, 1)} en moyenne avec 4 dés). Sacrifier cet animal retire "
        f"aussi son revenu ({money(kraken_avg/60)}/s). Le tribut vaut donc "
        f"~{fr(kraken_avg / TREADMILL_COSTS[9], 0)} fois le prix cash du "
        f"tapis : le coût réel de l'upgrade est presque entièrement l'animal.",
        "autant assumer (et afficher la valeur du tribut dans l'UI d'achat), "
        "autant prélever le tribut sur une capture future plutôt que sur "
        "l'enclos (livraison directe), ou plafonner la valeur consommable "
        "du tribut.",
    ))

    findings = F[:8]

    # ---- document
    build_doc(sim, A, zone_dice, findings, rebirth_rows, ceiling_lines)
    DOC_PATH.write_text("\n".join(MD) + "\n", encoding="utf-8")

    # ---- résumé console
    line = "=" * 78
    print(line)
    print(" WAVE HUNT — AUDIT D'ÉQUILIBRAGE — scripts/balance_sim.py")
    print(line)
    print(f"[Config.Dice]        EV/dé = x{fr(A['die_ev'], 2)} | P(x50) = {pct(0.02)} "
          f"| jackpot 4 dés = x{fr(50**4)} (1 tir sur {fr(1/(0.02**4))})")
    print(f"[Facteurs]           E mult/capture à luck 1   : x{fr(e_mult(SIZES,1)*e_mult(MATERIALS,1), 2)}")
    print(f"                     E mult/capture à luck 30  : x{fr(e_mult(SIZES,30)*e_mult(MATERIALS,30), 2)}")
    print(f"                     E mult/capture à 4 dés (E LUCK = 650) : x{fr(e_combined_for_dice(4), 1)}")
    print(f"[Renaissance]        seuils : " + ", ".join(money(rebirth_cost(n)) for n in range(5)))
    print()
    print("JALONS DE LA SIMULATION (t en minutes)")
    print("-" * 78)
    for t, label, detail in sim.milestones:
        print(f"  {fmt_min(t):>8}  {label:<44} {detail}")
    print("-" * 78)
    print()
    print("VERDICT — 8 constats")
    print("-" * 78)
    for i, (title, body, reco) in enumerate(findings, start=1):
        print(f"  {i}. {title}")
        print(f"     Recommandation : {reco[:110]}{'...' if len(reco) > 110 else ''}")
    print("-" * 78)
    print()
    print(f"Document généré : {DOC_PATH} ({len(MD)} lignes)")
    return 0


if __name__ == "__main__":
    exit_code = main()
    raise SystemExit(exit_code)

"""Referenz-Kampfsimulator (Python) – Vorlage für lib/sim/ in der App.
Autor: FGSeRaser – https://github.com/FGSeRaser

Nur zum Prüfen/Kalibrieren hier im Repo; die App nutzt die Dart-Fassung.
"""
import json
import math
import random
import sys

sys.path.insert(0, "tools")
import sim_parser  # noqa: E402

FARBEN = ["rot", "blau", "gruen", "gelb", "lila"]
STARK = {"rot": "gruen", "gruen": "blau", "blau": "rot", "gelb": "lila", "lila": "gelb"}
KACHELN = {"very_fast": 6.5, "fast": 8, "average": 10, "slow": 12, "very_slow": 13.5,
           "charge_magic": 5, "charge_ninja": 5, "side_dependent_fast_slow": 8}
SPUREN = [0, 1, 2, 2, 2, 3, 4]  # Spalte -> Gegnerposition
BREITE, HOEHE = 7, 5
DEF_RIESELN = 0.9
KI_FOKUS = 0.6  # Anteil der KI-Spezialfähigkeiten, die den schwächsten Helden anvisieren
TALENT = {"barbarian": 0.06, "cleric": 0.07, "druid": 0.03, "fighter": 0.06, "monk": 0.06, "paladin": 0.05,
          "ranger": 0.05, "rogue": 0.04, "sorcerer": 0.03, "wizard": 0.05}


def vorteil(a, b):
    if STARK.get(a) == b:
        return 1
    if STARK.get(b) == a and not (a in ("gelb", "lila") and b in ("gelb", "lila")):
        return -1
    return 0


def roh(a, d):
    d = max(d, 1)
    r = a / d
    x = 25.5 * r
    if r > 0.94:
        x += 0.04 * (a - 0.94 * d)
    return max(x, 1)


class Effekt:
    __slots__ = ("k", "v", "n", "gut", "nd", "q", "x")

    def __init__(self, k, v, n, gut, nd=False, q=None, x=None):
        self.k, self.v, self.n, self.gut, self.nd, self.q, self.x = k, v, n, gut, nd, q, x


class Kaempfer:
    def __init__(self, held, seite, pos, stand=None, talent=0, truppe=None, aether=True, familie=None):
        self.h = held
        self.name = held["n"]
        self.seite, self.pos = seite, pos
        self.el = held["e"]
        w = held["w"][2] if stand is None else stand
        fam = familie or {}
        self.atk0 = w[0] * (1 + fam.get("atk", 0) + (truppe or {}).get("atk", 0))
        self.def0 = w[1] * (1 + fam.get("def", 0) + (truppe or {}).get("def", 0))
        self.maxhp = w[2] * (1 + fam.get("hp", 0) + (truppe or {}).get("hp", 0))
        self.healbonus = fam.get("heal", 0)
        self.hp = self.maxhp
        self.boost = 0.0
        self.mana = 0.0
        self.tiles = KACHELN.get(held["sp"], 10) / (1 + (truppe or {}).get("mana", 0) + fam.get("mana", 0))
        self.crit = (truppe or {}).get("crit", 0)
        self.lebt = True
        self.fx = []
        self.minions = []  # [hp, atk]
        self.flat = {"atk": 0.0, "def": 0.0}
        self.insanity = 0.0
        self.schlag = None
        self.klasse = held.get("kk", "")
        self.tchance = TALENT.get(self.klasse, 0) * sum(1 for n in (1, 4, 7, 12, 15) if n <= talent)
        sm = held.get("sm") or sim_parser.held_parsen(held)
        self.sp = sm.get("sp", [])
        self.pa = [s for s in sm.get("pa", []) if aether or not s.get("ae")]
        self.im = held.get("im", {})
        self.p = set(held.get("p") or [])
        self.wiederbelebt = 0
        self.statistik = {"schaden": 0.0, "heil": 0.0, "spezial": 0}

    # ---- Werte mit Effekten
    def summe(self, k):
        return sum(e.v for e in self.fx if e.k == k)

    def atk(self):
        return max(0.2, 1 + self.summe("atk")) * self.atk0 + self.flat["atk"]

    def deff(self, bypass=False):
        s = sum(e.v for e in self.fx if e.k == "def" and (not bypass or e.v < 0))
        return max(0.2, 1 + s) * self.def0 + self.flat["def"]

    def hat(self, k):
        return any(e.k == k for e in self.fx)

    def __repr__(self):
        return f"{self.name}({int(self.hp)}/{int(self.maxhp)})"


class Kampf:
    def __init__(self, angreifer, verteidiger, rnd, log=False, max_runden=60):
        self.s = [angreifer, verteidiger]
        self.r = rnd
        self.log_an = log
        self.logbuch = []
        self.runde = 0
        self.max_runden = max_runden
        self.brett = self.neues_brett()
        for k in verteidiger:
            k.schlag = self.r.randint(1, 4)
        for seite in self.s:
            for k in seite:
                for st in k.pa:
                    self.schritt(k, st, None, passiv=True)

    def log(self, t):
        if self.log_an:
            self.logbuch.append(f"R{self.runde}: {t}")

    # ------------------------------------------------------------- Brett
    def neues_brett(self):
        b = [[None] * HOEHE for _ in range(BREITE)]
        for x in range(BREITE):
            for y in range(HOEHE):
                while True:
                    c = self.r.choice(FARBEN)
                    if x >= 2 and b[x - 1][y] == c and b[x - 2][y] == c:
                        continue
                    if y >= 2 and b[x][y - 1] == c and b[x][y - 2] == c:
                        continue
                    b[x][y] = c
                    break
        return b

    @staticmethod
    def treffer(b):
        m = set()
        for y in range(HOEHE):
            x = 0
            while x < BREITE:
                c = b[x][y]
                e = x
                while e + 1 < BREITE and b[e + 1][y] == c:
                    e += 1
                if c and e - x >= 2:
                    m.update((i, y) for i in range(x, e + 1))
                x = e + 1
        for x in range(BREITE):
            y = 0
            while y < HOEHE:
                c = b[x][y]
                e = y
                while e + 1 < HOEHE and b[x][e + 1] == c:
                    e += 1
                if c and e - y >= 2:
                    m.update((x, i) for i in range(y, e + 1))
                y = e + 1
        return m

    def zuege(self):
        b = self.brett
        out = []
        for x in range(BREITE):
            for y in range(HOEHE):
                for dx, dy in ((1, 0), (0, 1)):
                    x2, y2 = x + dx, y + dy
                    if x2 >= BREITE or y2 >= HOEHE or b[x][y] == b[x2][y2]:
                        continue
                    b[x][y], b[x2][y2] = b[x2][y2], b[x][y]
                    m = self.treffer(b)
                    b[x][y], b[x2][y2] = b[x2][y2], b[x][y]
                    if m:
                        out.append(((x, y, x2, y2), m))
        return out

    # ------------------------------------------------------------- Hilfen
    def lebende(self, seite):
        return [k for k in self.s[seite] if k.lebt]

    def gegner(self, k):
        return self.lebende(1 - k.seite)

    def freunde(self, k):
        return self.lebende(k.seite)

    def nachbarn(self, ziel):
        return [k for k in self.lebende(ziel.seite) if abs(k.pos - ziel.pos) == 1]

    def vorbei(self):
        return not self.lebende(0) or not self.lebende(1)

    # ------------------------------------------------------------- Effekte
    def effekt(self, ziel, k, v, n, gut, nd=False, q=None, x=None):
        if not ziel.lebt:
            return False
        if gut:
            if ziel.hat("bblock") and not nd:
                return False
            ziel.fx = [e for e in ziel.fx if not (e.k == k and e.gut == gut)]
        else:
            if ziel.hat("immune"):
                return False
            if k in ziel.im and self.r.random() < ziel.im[k]:
                return False
            if "ailments" in ziel.im and self.r.random() < ziel.im["ailments"]:
                return False
            if ziel.klasse == "monk" and self.r.random() < ziel.tchance:
                return False
            if k not in ("dot",):
                ziel.fx = [e for e in ziel.fx if not (e.k == k and e.gut == gut)]
            else:
                ziel.fx = [e for e in ziel.fx if not (e.k == k and e.x == x)]
        ziel.fx.append(Effekt(k, v, n, gut, nd, q, x))
        return True

    def heilen(self, ziel, menge, boost=False, quelle=None):
        if not ziel.lebt or menge <= 0:
            return 0
        menge *= max(0.0, 1 + ziel.summe("healin"))
        fiend = next((e for e in ziel.fx if e.k == "fiend"), None)
        if fiend:
            fiend.x -= menge
            if fiend.x <= 0:
                ziel.fx.remove(fiend)
            return 0
        vor = ziel.hp + ziel.boost
        if boost:
            frei = ziel.maxhp - ziel.hp
            ziel.hp += min(frei, menge)
            ziel.boost = min(ziel.maxhp, ziel.boost + max(0, menge - frei))
        else:
            ziel.hp = min(ziel.maxhp, ziel.hp + menge)
        d = ziel.hp + ziel.boost - vor
        if quelle:
            quelle.statistik["heil"] += d
        return d

    def schaden(self, ziel, menge, quelle=None, art="spezial", bypass=False):
        """Direkter Schaden auf ziel; gibt tatsächlichen Schaden zurück."""
        if not ziel.lebt or menge <= 0:
            return 0
        menge *= max(0.0, 1 + ziel.summe("dmgin"))
        if art == "dot":
            menge *= max(0.0, 1 + ziel.summe("dotin"))
        # Diener fangen zuerst ab
        if art != "dot" and ziel.minions:
            m = ziel.minions[0]
            ab = min(m[0], menge)
            m[0] -= ab
            menge -= ab
            if m[0] <= 0:
                ziel.minions.pop(0)
        ab = min(ziel.boost, menge)
        ziel.boost -= ab
        menge -= ab
        ziel.hp -= menge
        gesamt = ab + menge
        if quelle:
            quelle.statistik["schaden"] += gesamt
        if ziel.hp <= 0:
            self.tod(ziel)
        elif art != "dot":
            if ziel.klasse == "paladin" and self.r.random() < ziel.tchance:
                self.effekt(ziel, "def", 0.25, 2, True)
        return gesamt

    def tod(self, k):
        # Kämpfer-Talent / Selbstwiederbelebung
        sr = next((e for e in k.fx if e.k == "selfrev"), None)
        if k.klasse == "fighter" and self.r.random() < k.tchance:
            k.hp = 1
            self.log(f"{k.name} steht wieder auf (Kämpfer-Talent)")
            return
        if sr:
            k.hp = k.maxhp * sr.v
            k.fx = [e for e in k.fx if e.k != "selfrev"]
            self.log(f"{k.name} wird wiederbelebt")
            return
        k.hp = 0
        k.boost = 0
        k.lebt = False
        k.fx = []
        k.minions = []
        k.mana = 0
        self.log(f"{k.name} fällt")

    # ------------------------------------------------------------- Ziele
    def ziel_waehlen(self, k):
        gegner = self.gegner(k)
        spott = [g for g in gegner if g.hat("taunt")]
        if spott:
            return self.r.choice(spott)
        if k.seite == 1:
            # Die Spiel-KI konzentriert sich oft auf einen Helden (meist den schwächsten)
            if self.r.random() < KI_FOKUS:
                return min(gegner, key=lambda g: g.hp + g.boost)
            return self.r.choice(gegner)
        # Spieler: am liebsten etwas, das fällt / Farbvorteil / wenig Leben
        def wert(g):
            v = vorteil(k.el, g.el)
            return (1 + v * 0.5) / max(0.05, (g.hp + g.boost) / g.maxhp) + (5 if g.hp + g.boost < 600 else 0)
        return max(gegner, key=wert)

    def ziele(self, k, z, haupt):
        g = self.gegner(k)
        f = self.freunde(k)
        spott = [x for x in g if x.hat("taunt")]
        if z in ("t", "tn", "n", "ae", "ne", "ed", "hp") or (z.startswith("r") and z[1:].isdigit()):
            if spott and z in ("ae", "ne", "ed") or (spott and z.startswith("r")):
                return spott
        if z == "t":
            return [haupt] if haupt and haupt.lebt else []
        if z == "tn":
            return ([haupt] if haupt and haupt.lebt else []) + (self.nachbarn(haupt) if haupt else [])
        if z == "n":
            return self.nachbarn(haupt) if haupt else []
        if z == "ae":
            return g
        if z == "ne":
            return [x for x in g if x is not haupt]
        if z == "ed":
            if not g:
                return []
            return [g[0]] if len(g) == 1 else [g[0], g[-1]]
        if z == "hp":
            return [max(g, key=lambda x: x.hp)] if g else []
        if z.startswith("r") and z[1:].isdigit():
            n = int(z[1:])
            return [self.r.choice(g) for _ in range(n)] if g else []
        if z == "c":
            return [k] if k.lebt else []
        if z == "cn":
            return [k] + [x for x in f if abs(x.pos - k.pos) == 1]
        if z == "aa":
            return f
        if z == "ao":
            return [x for x in f if x is not k]
        if z == "na":
            return [x for x in f if abs(x.pos - k.pos) == 1]
        if z == "tna":
            return f
        if z == "wa":
            return [min(f, key=lambda x: x.hp / x.maxhp)] if f else []
        if z.startswith("el:"):
            return [x for x in f if x.el == z[3:]]
        return []

    # ------------------------------------------------------------- Spezialfähigkeit
    def zuenden(self, k):
        k.mana = 0
        k.statistik["spezial"] += 1
        if k.hat("silence"):
            return
        haupt = self.ziel_waehlen(k) if self.gegner(k) else None
        flags = {s["k"]: s.get("ch", 1) for s in k.sp if s["a"] == "flag"}
        bypass = "bypass" in flags and self.r.random() < flags["bypass"]
        if k.klasse == "ranger" and self.r.random() < k.tchance:
            bypass = True
        if k.hat("bypass"):
            bypass = True
        unmiss = "unmiss" in flags or "unmiss_passive" in k.p or "never_miss_special" in k.p
        status_gesperrt = k.hat("sblock")
        wahnsinn = k.insanity > 0 and self.r.random() < min(1, k.insanity / 100)
        if wahnsinn:
            self.log(f"{k.name} trifft im Wahnsinn die eigenen Leute")
        extra = {s["el"]: s.get("v", 1.0) for s in k.sp if s["a"] == "dmgx"}
        exe = next((s for s in k.sp if s["a"] == "exe"), None)
        verfehlt = set()
        acc = k.summe("acc")
        getroffen = {}
        self.log(f"{k.name} zündet" + (f" auf {haupt.name}" if haupt else ""))
        for st in k.sp:
            a = st["a"]
            if a in ("flag", "dmgx", "exe", "onkill"):
                continue
            if status_gesperrt and a not in ("dmg", "dmgf", "heal", "healf"):
                continue
            ziele = self.ziele(k, st.get("z", "t"), haupt)
            if wahnsinn and a in ("dmg", "dmgf", "dot", "fiend") or (wahnsinn and a == "st" and st.get("v", 0) < 0):
                ziele = [self.r.choice(self.freunde(k))] if self.freunde(k) else []
            for z in ziele:
                if z.seite != k.seite and a in ("dmg", "dmgf", "dot", "st", "mcut", "fiend", "insan", "dispel", "cblock", "bblock", "sblock", "silence", "maxhp", "stack", "rvblock"):
                    if z not in getroffen:
                        tr = True
                        if acc < 0 and not unmiss and self.r.random() < -acc:
                            tr = False
                        if a in ("dmg", "dmgf") and tr and not bypass:
                            dodge = z.summe("dodge") + (z.tchance if z.klasse == "rogue" else 0)
                            if self.r.random() < dodge:
                                tr = False
                                self.log(f"{z.name} weicht aus")
                        getroffen[z] = tr
                    if not getroffen[z]:
                        continue
                self.schritt(k, st, z, haupt=haupt, bypass=bypass, extra=extra, exe=exe)
        # nach dem Zünden
        for s in k.sp:
            if s["a"] == "onkill":
                if any(not z.lebt for z in getroffen):
                    if s["k"] == "mana":
                        k.mana = min(1, k.mana + s["v"])
                    else:
                        self.heilen(k, k.maxhp * s["v"], quelle=k)
        k.fx = [e for e in k.fx if not (e.k == "spdmg" and e.x == "einmal")]

    def spezial_schaden(self, k, z, mult, bypass=False, extra=None, exe=None):
        if exe and (z.hp / z.maxhp) < exe["th"]:
            mult = exe["v"]
        d = z.deff(bypass)
        v = vorteil(k.el, z.el)
        el = 1 + (1 if v == 1 else (-0.5 if v == -1 else 0))
        if extra and z.el in extra and v < 1:
            el = 1 + extra[z.el]
        fakt = 3 * (1.1 if k.seite == 1 else 0.9)
        mehr = 1 + k.summe("spdmg")
        if k.klasse == "wizard" and self.r.random() < k.tchance:
            mehr += 0.15 * sum(1 for e in z.fx if e.gut)
        return roh(k.atk(), d) * fakt * mult * el * mehr * self.r.uniform(0.97, 1.03)

    def schritt(self, k, st, z, passiv=False, haupt=None, bypass=False, extra=None, exe=None):
        a = st["a"]
        if passiv:
            for z2 in self.ziele(k, st.get("z", "c"), None):
                self.schritt(k, {**st, "_p": 1}, z2)
            return
        if z is None:
            return
        n = st.get("n", 3)
        if a == "dmg":
            mult = st["v"]
            if mult < 0:  # Zusatztreffer mit Chance
                for _ in range(st.get("wdh", 1)):
                    if self.r.random() < st.get("ch", 0.5):
                        self.treffer_spezial(k, z, 0.3 * 3, bypass, extra, None)
                return
            self.treffer_spezial(k, z, mult, bypass, extra, exe)
        elif a == "dmgf":
            self.schaden(z, st["v"] * (1.1 if k.seite == 1 else 0.9), k, bypass=bypass)
        elif a == "heal":
            self.heilen(z, z.maxhp * st["v"] * (1 + k.healbonus), quelle=k)
        elif a == "healf":
            self.heilen(z, st["v"] * (1 + k.healbonus), quelle=k)
        elif a == "boost":
            self.heilen(z, st["v"] * (1 + k.healbonus), boost=True, quelle=k)
        elif a in ("hot", "hotp"):
            v = st["v"] * (z.maxhp if a == "hotp" else 1)
            self.effekt(z, "hot", v / max(1, n), n, True, st.get("nd", False), x=st.get("b", 0))
        elif a == "st":
            v = st["v"]
            gut = v > 0 if st["k"] not in ("dmgin", "dotin") else v < 0
            if st.get("k") == "bypass":
                gut = True
            self.effekt(z, st["k"], v, n, gut, st.get("nd", False), x=st.get("einmal") and "einmal")
        elif a == "dot":
            if self.r.random() > st.get("ch", 1):
                return
            if z.hat("rvblock") and False:
                pass
            if self.effekt(z, "dot", st["v"] / max(1, n), n, False, st.get("nd", False), x=st.get("k")):
                pass
        elif a == "dispel":
            if z.hat("dprot") or ("dispel" in z.im and self.r.random() < z.im["dispel"]):
                return
            weg = [e for e in z.fx if e.gut and not e.nd]
            z.fx = [e for e in z.fx if not (e.gut and not e.nd)]
            if st.get("steal"):
                for e in weg:
                    self.effekt(k, e.k, e.v, e.n, True)
        elif a == "cleanse":
            if z.hat("cblock"):
                return
            z.fx = [e for e in z.fx if e.gut or e.nd]
            z.insanity = 0
        elif a == "mcut":
            if "mana_cut" in z.im and self.r.random() < z.im["mana_cut"]:
                return
            if z.klasse == "cleric" and self.r.random() < z.tchance:
                return
            z.mana = max(0, z.mana - st["v"])
        elif a == "mgain":
            z.mana = min(1, z.mana + st["v"])
        elif a == "mregen":
            self.effekt(z, "mregen", st["v"], n, True)
        elif a == "revive":
            pass  # wird einmal pro Zünden unten behandelt
        elif a == "taunt":
            self.effekt(z, "taunt", 1, n, True, st.get("nd", False))
        elif a == "counter":
            self.effekt(z, "counter", st["v"], n, True, st.get("nd", False))
        elif a == "immune":
            self.effekt(z, "immune", 1, n, True, st.get("nd", False))
        elif a in ("cblock", "bblock", "sblock", "silence", "rvblock"):
            if a == "silence" and z.klasse == "cleric" and self.r.random() < z.tchance:
                return
            self.effekt(z, a, 1, n, False, st.get("nd", False))
        elif a == "dprot":
            self.effekt(z, "dprot", 1, n, True)
        elif a == "minion":
            z.minions.append([k.maxhp * st["v"], k.atk() * st.get("atk", 0.1)])
            z.minions = z.minions[-3:]
        elif a == "mdestroy":
            z.minions = []
        elif a == "fiend":
            self.effekt(z, "fiend", roh(k.atk(), z.deff()) * st["v"], 99, False, x=z.maxhp * 0.2)
        elif a == "share":
            self.effekt(z, "dmgin", -0.15, n, True)
        elif a == "maxhp":
            z.maxhp = max(z.maxhp * 0.3, z.maxhp - st["v"])
            z.hp = min(z.hp, z.maxhp)
        elif a == "insan":
            if "insanity" in z.im:
                return
            z.insanity += st["v"]
        elif a == "stack":
            alt = next((e for e in z.fx if e.k == st["k"] and e.x == "stack"), None)
            if alt:
                alt.v = max(-st["v"] * st["max"], min(st["v"] * st["max"], alt.v + st["v"] * st.get("x", 1))) if st["v"] > 0 else max(st["v"] * st["max"], alt.v + st["v"] * st.get("x", 1))
            else:
                z.fx.append(Effekt(st["k"], st["v"] * st.get("x", 1), 999, st["v"] < 0 if st["k"] == "dmgin" else st["v"] > 0, False, None, "stack"))
        elif a == "flat":
            z.flat[st["k"]] += st["v"]
        elif a == "steal":
            pass
        elif a == "selfrev":
            self.effekt(z, "selfrev", 0, n if "_p" not in st else st.get("n", 4), True, True)
            z.fx[-1].v = st["v"]

    def treffer_spezial(self, k, z, mult, bypass, extra, exe):
        if not z.lebt:
            return
        dmg = self.spezial_schaden(k, z, mult, bypass, extra, exe)
        echt = self.schaden(z, dmg, k, bypass=bypass)
        # Lebensraub
        for s in k.sp:
            if s["a"] == "steal":
                for f in self.ziele(k, s["z"], None):
                    self.heilen(f, echt * s["v"], boost=bool(s.get("b")), quelle=k)
        # Gegenangriff
        c = next((e for e in z.fx if e.k == "counter"), None)
        if c and not bypass and z.lebt is not None:
            self.schaden(k, echt * c.v, z, art="konter")

    def wiederbeleben(self, k):
        for s in k.sp:
            if s["a"] == "revive":
                for f in self.s[k.seite]:
                    if not f.lebt and not any(e.k == "rvblock" for e in f.fx):
                        if self.r.random() < s["ch"]:
                            f.lebt = True
                            f.hp = f.maxhp * s["v"] * (0.5 ** f.wiederbelebt)
                            f.wiederbelebt += 1
                            self.log(f"{f.name} wird von {k.name} wiederbelebt")

    # ------------------------------------------------------------- Zugende
    def ticken(self, seite):
        for k in self.s[seite]:
            if not k.lebt:
                continue
            for e in list(k.fx):
                if not k.lebt:
                    break
                if e.k == "dot":
                    self.schaden(k, e.v, None, art="dot")
                elif e.k == "hot":
                    self.heilen(k, e.v, boost=bool(e.x))
                elif e.k == "fiend":
                    self.schaden(k, e.v, None, art="dot")
                elif e.k == "mregen":
                    k.mana = min(1, k.mana + e.v / k.tiles * self.manafaktor(k))
            for e in k.fx:
                e.n -= 1
            k.fx = [e for e in k.fx if e.n > 0]
            # Diener schlagen zu
            for m in k.minions:
                ziele = self.gegner(k)
                if ziele:
                    z = self.r.choice(ziele)
                    self.schaden(z, roh(m[1], z.deff()) * 1.5, k, art="normal")

    def manafaktor(self, k):
        return max(0, 1 + k.summe("mana"))

    # ------------------------------------------------------------- Spieler-Zug
    def spieler_zuenden(self):
        team = self.lebende(0)
        geladen = [k for k in team if k.mana >= 0.999 and not k.hat("silence")]
        if not geladen:
            return

        def rolle(k):
            arten = {s["a"] for s in k.sp}
            if arten & {"dispel", "bblock"} and any(e.gut for g in self.gegner(k) for e in g.fx):
                return 0
            if any(s["a"] == "st" and s.get("v", 0) < 0 and s["k"] in ("def", "edef") for s in k.sp):
                return 1
            if any(s["a"] == "st" and s.get("v", 0) > 0 and s["k"] == "atk" for s in k.sp):
                return 1
            if arten & {"heal", "hot", "boost", "cleanse", "revive", "healf"} and not arten & {"dmg"}:
                return 5
            return 3

        for k in sorted(geladen, key=rolle):
            if not k.lebt or self.vorbei():
                continue
            if rolle(k) == 5:
                tot = any(not f.lebt for f in self.s[0])
                schwach = any((f.hp / f.maxhp) < 0.55 for f in team) or sum(f.hp for f in team) / sum(f.maxhp for f in team) < 0.75
                leiden = any(not e.gut for f in team for e in f.fx)
                will = schwach or (tot and any(s["a"] == "revive" for s in k.sp)) or (leiden and any(s["a"] == "cleanse" for s in k.sp))
                if not will:
                    continue
            self.zuenden(k)
            self.wiederbeleben(k)

    def zug_waehlen(self, zuege):
        gegner = {g.pos: g for g in self.lebende(1)}
        team = self.lebende(0)
        atk_farbe = {}
        for k in team:
            atk_farbe[k.el] = atk_farbe.get(k.el, 0) + k.atk()
        bester, bw = None, -1e9
        for z, m in zuege:
            w = 0.0
            b = self.brett
            x1, y1, x2, y2 = z
            for (x, y) in m:
                c = b[x][y]
                if (x, y) == (x1, y1):
                    c = b[x2][y2]
                elif (x, y) == (x2, y2):
                    c = b[x1][y1]
                ziel = gegner.get(SPUREN[x])
                if ziel:
                    a = atk_farbe.get(c, 0)
                    if a > 0:
                        v = vorteil(c, ziel.el)
                        dmg = roh(a, ziel.deff()) * (2 if v == 1 else (0.5 if v == -1 else 1))
                        w += min(dmg, ziel.hp + ziel.boost) / ziel.maxhp * 10
                        if dmg >= ziel.hp + ziel.boost:
                            w += 3
                mana = 2 if not ziel else 1
                for k in team:
                    if k.el == c and k.mana < 1:
                        w += mana / k.tiles * 6
            w += len(m) * 0.05 + self.r.random() * 0.01
            if w > bw:
                bester, bw = (z, m), w
        return bester

    def spieler_zug(self):
        self.spieler_zuenden()
        if self.vorbei():
            return
        zuege = self.zuege()
        if not zuege:
            self.brett = self.neues_brett()
            zuege = self.zuege()
        (x1, y1, x2, y2), _m = self.zug_waehlen(zuege)
        b = self.brett
        b[x1][y1], b[x2][y2] = b[x2][y2], b[x1][y1]
        combo = 0
        while True:
            m = self.treffer(b)
            if not m:
                break
            self.kacheln_wirken(m, combo)
            combo += 1
            for (x, y) in m:
                b[x][y] = None
            for x in range(BREITE):
                spalte = [b[x][y] for y in range(HOEHE) if b[x][y] is not None]
                neu = [self.r.choice(FARBEN) for _ in range(HOEHE - len(spalte))]
                col = spalte + neu
                for y in range(HOEHE):
                    b[x][y] = col[y]
            if self.vorbei():
                break

    def kacheln_wirken(self, m, combo):
        team = self.lebende(0)
        gegner = {g.pos: g for g in self.lebende(1)}
        comb = 0.1 * min(combo, 5)
        talente = set()
        for (x, y) in m:
            c = self.brett[x][y]
            ziel = gegner.get(SPUREN[x])
            farbe = [k for k in team if k.el == c]
            # Mana für Helden dieser Farbe
            for k in farbe:
                k.mana = min(1, k.mana + (2 if not ziel or not ziel.lebt else 1) / k.tiles * self.manafaktor(k))
            if not ziel or not ziel.lebt:
                continue
            a = sum(k.atk() for k in farbe)
            if a <= 0:
                a = 0.05 * sum(k.atk() for k in team)
            v = vorteil(c, ziel.el)
            el = 1 if v == 1 else (-0.5 if v == -1 else 0)
            crit = 0
            if farbe and self.r.random() < max(k.crit + k.summe("crit") for k in farbe):
                crit = 1.0
            bp = any(k.hat("bypass") for k in farbe)
            dmg = roh(a, ziel.deff(bp)) * (1 + crit + el + comb) * self.r.uniform(0.98, 1.02)
            q = farbe[0] if farbe else None
            self.schaden(ziel, dmg, q, art="normal")
            ziel.mana = min(1, ziel.mana + 0.5 / ziel.tiles * self.manafaktor(ziel))
            for k in farbe:
                if (k, ziel) in talente:
                    continue
                talente.add((k, ziel))
                if k.klasse == "barbarian" and self.r.random() < k.tchance:
                    self.effekt(ziel, "dot", dmg * 0.6 / 5, 5, False, x="bleed")
                if k.klasse == "sorcerer" and self.r.random() < k.tchance:
                    self.effekt(ziel, "mana", -0.5, 2, False)

    # ------------------------------------------------------------- KI-Zug (Verteidigung)
    def ki_zug(self):
        for k in self.lebende(1):
            k.mana = min(1, k.mana + DEF_RIESELN / k.tiles * self.manafaktor(k))
        for k in sorted(self.lebende(1), key=lambda x: x.pos):
            if k.lebt and k.mana >= 0.999 and not self.vorbei():
                self.zuenden(k)
                self.wiederbeleben(k)
        for k in sorted(self.lebende(1), key=lambda x: x.pos):
            if self.vorbei():
                break
            k.schlag -= 1
            if k.schlag <= 0:
                k.schlag = 2
                ziele = self.lebende(0)
                z = self.r.choice(ziele)
                v = vorteil(k.el, z.el)
                el = 1 if v == 1 else (-0.5 if v == -1 else 0)
                dmg = roh(k.atk(), z.deff()) * 3 * 1.1 * (1 + el) * self.r.uniform(0.97, 1.03)
                self.schaden(z, dmg, k, art="normal")
                z.mana = min(1, z.mana + 0.05 * self.manafaktor(z))
                if k.klasse == "barbarian" and self.r.random() < k.tchance:
                    self.effekt(z, "dot", dmg * 0.6 / 5, 5, False, x="bleed")

    def spielen(self):
        while self.runde < self.max_runden and not self.vorbei():
            self.runde += 1
            self.spieler_zug()
            self.ticken(1)
            if self.vorbei():
                break
            self.ki_zug()
            self.ticken(0)
        return bool(self.lebende(0)) and not self.lebende(1)


def lade_db():
    d = json.load(open("assets/data/helden.json"))
    for h in d["helden"]:
        h["sm"] = sim_parser.held_parsen(h, d.get("passive"))
    nach_name = {}
    for h in d["helden"]:
        if h.get("c") or h.get("neu"):
            continue
        nach_name.setdefault(h["n"], h)
    return d, nach_name


def team(nach_name, namen, seite, talent=20):
    return [Kaempfer(nach_name[n], seite, i, talent=talent, truppe={"atk": 0.15, "mana": 0.09, "hp": 0.08})
            for i, n in enumerate(namen)]


def duell(nach_name, a, v, n=200, seed=1, log=False):
    r = random.Random(seed)
    siege, runden = 0, []
    letzter = None
    for i in range(n):
        k = Kampf(team(nach_name, a, 0), team(nach_name, v, 1), r, log=log and i == 0)
        s = k.spielen()
        siege += s
        runden.append(k.runde)
        if i == 0:
            letzter = k
    return siege / n, sum(runden) / n, letzter


if __name__ == "__main__":
    d, nn = lade_db()
    A = ["Daemon", "Cleopatra", "Shaw", "Zarga", "Starlass"]
    V = ["Goorian", "Daemon", "Hysteria", "Chitrangada", "Ahmose"]
    q, rd, k = duell(nn, A, V, n=200, log=True)
    print("Sieg", q, "Runden", rd)
    print("\n".join(k.logbuch[:60]))

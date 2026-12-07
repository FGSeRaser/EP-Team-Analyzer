"""Übersetzt die englischen Fähigkeitstexte der Helden in Bausteine für den Kampfsimulator.

Autor: FGSeRaser – https://github.com/FGSeRaser

Ergebnis je Held (Feld "sm" in helden.json):
  {"sp": [Schritte der Spezialfähigkeit], "pa": [Schritte zu Kampfbeginn aus Passiven/Äther],
   "ok": Anteil verstandener Sätze (0..1), "x": [nicht verstandene Sätze, gekürzt]}

Ein Schritt ist ein kleines Objekt, z. B.
  {"a": "dmg", "z": "ae", "v": 4.0}                   Schaden 400 % an alle Gegner
  {"a": "st", "z": "aa", "k": "def", "v": 0.54, "n": 4} alle Verbündeten +54 % Verteidigung, 4 Züge
  {"a": "dot", "z": "t", "k": "burn", "v": 2990, "n": 5}

Ziele (z): t Ziel, tn Ziel+Nachbarn, n nur Nachbarn, ae alle Gegner, ed Ränder, r3 drei zufällige,
           c Zaubernder, cn Zaubernder+Nachbarn, aa alle Verbündeten, ao alle anderen Verbündeten,
           wa schwächster Verbündeter
"""
import re

ELEMENT = {"fire": "rot", "ice": "blau", "nature": "gruen", "holy": "gelb", "dark": "lila"}

ZIELE = [
    (r"the target and nearby enemies", "tn"),
    (r"the target and nearby allies", "tna"),
    (r"the enemies on the edges of the enemy formation", "ed"),
    (r"(?:the )?caster and nearby allies", "cn"),
    (r"all other allies", "ao"),
    (r"all allies", "aa"),
    (r"all enemies", "ae"),
    (r"nearby enemies", "n"),
    (r"nearby allies", "na"),
    (r"(?:the )?caster", "c"),
    (r"this (?:hero|character)", "c"),
    (r"the target", "t"),
    (r"the weakest ally|the ally with the lowest (?:hp|health)", "wa"),
    (r"(\d+) random enemies", "r"),
    (r"(?:all )?(fire|ice|nature|holy|dark) allies", "el"),
]
ZIEL_RX = "(" + "|".join(re.sub(r"\((?!\?)", "(?:", z) for z, _ in ZIELE) + ")"

STATS = [
    (r"defense against special skills", "spdef"),
    (r"defense against (fire|ice|nature|holy|dark)", "edef"),
    (r"attack against (fire|ice|nature|holy|dark)", "eatk"),
    (r"normal attack", "natk"),
    (r"mana generation", "mana"),
    (r"critical chance", "crit"),
    (r"dodge chance|chance to dodge(?: special skills)?", "dodge"),
    (r"accuracy", "acc"),
    (r"defense", "def"),
    (r"attack", "atk"),
    (r"healing received|decrease for any healing received|healing", "healin"),
]

DOT_ART = {"burn": "burn", "poison": "poison", "bleed": "bleed", "frost": "frost", "water": "water",
           "sand": "sand", "curse": "curse", "lightning": "other", "corrosive": "frost", "soul": "other", "earth": "other"}


def ziel(text):
    t = text.lower().strip()
    for rx, key in ZIELE:
        m = re.fullmatch(rx, t)
        if m:
            if key == "r":
                return "r" + m.group(1)
            if key == "el":
                return "el:" + ELEMENT[m.group(1)]
            return key
    return None


def stat(text):
    t = text.lower().strip()
    for rx, key in STATS:
        m = re.fullmatch(rx, t)
        if m:
            if key in ("edef", "eatk"):
                return key, ELEMENT[m.group(1)]
            return key, None
    return None, None


def zahl(s):
    return float(s.replace(",", ""))


def saeubern(line):
    t = line.replace("[#Dynamic]", "").replace("[#]", "")
    t = re.sub(r"^\s*\[\*+\]\s*", "", t)
    t = re.sub(r"receive(\d)", r"receive \1", t)
    t = re.sub(r"receives(\d)", r"receives \1", t)
    t = re.sub(r"get(\d)", r"get \1", t)
    t = re.sub(r"\s+", " ", t).strip()
    return t


def ohne_klammern(t):
    # Klammer-Erklärungen entfernen (können verschachtelt/abgeschnitten sein)
    alt = None
    while alt != t:
        alt = t
        t = re.sub(r"\([^()]*\)", "", t)
    t = re.sub(r"\(.*$", "", t)
    return re.sub(r"\s+", " ", t).strip()


def saetze(t):
    teile = re.split(r"(?<=[.!])\s+(?=[A-Z\[])", t)
    return [s.strip().rstrip(".").strip() for s in teile if s.strip().rstrip(".").strip()]


ABSCHNITT_KOPF = re.compile(
    r"(mana charge:|different effect when charged|needs consecutive uses|^\s*\[\*\]\s*\d+\s*(st|nd|rd|th):|"
    r"humility:$|^less than \d+ \w+:|^\d+ or more \w+:)", re.I)


def ersten_abschnitt(lines):
    """Bei Helden mit mehreren Ladestufen / Varianten nur die erste (x1) nehmen."""
    if not any(ABSCHNITT_KOPF.search(l) for l in lines):
        return lines
    raus, im_ersten, gesehen = [], False, 0
    for l in lines:
        roh = l.strip()
        if re.search(r"different effect when charged|needs consecutive uses", roh, re.I):
            continue
        if re.search(r"mana charge:|^\[\*\]\s*\d+\s*(st|nd|rd|th):|^(less than \d+|\d+ or more) \w+:", roh, re.I):
            gesehen += 1
            im_ersten = gesehen == 1
            continue
        if gesehen == 0:
            raus.append(l)
        elif im_ersten:
            raus.append(l)
    return raus


# ---------------------------------------------------------------------------
# Satzmuster
# ---------------------------------------------------------------------------
N = r"(-?\d[\d,]*(?:\.\d+)?)"


def muster_liste():
    Z = ZIEL_RX
    P = []

    def regel(rx):
        def deko(fn):
            P.append((re.compile(rx, re.I), fn))
            return fn
        return deko

    @regel(rf"^deals {N}% damage to the target and {N}% damage to nearby enemies")
    def _(m):
        return [{"a": "dmg", "z": "t", "v": zahl(m[1]) / 100}, {"a": "dmg", "z": "n", "v": zahl(m[2]) / 100}]

    @regel(rf"^deals {N}% damage to the target and (minor|moderate|major) damage to nearby enemies")
    def _(m):
        f = {"minor": 0.3, "moderate": 0.5, "major": 0.75}[m[2].lower()]
        return [{"a": "dmg", "z": "t", "v": zahl(m[1]) / 100}, {"a": "dmg", "z": "n", "v": zahl(m[1]) / 100 * f}]

    @regel(rf"^deals {N}% damage to {Z}(?:\. if there is only one enemy, the damage is doubled)?$")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "dmg", "z": z, "v": zahl(m[1]) / 100}]

    @regel(rf"^deals {N}% damage to {N} random enemies")
    def _(m):
        return [{"a": "dmg", "z": "r" + str(int(zahl(m[2]))), "v": zahl(m[1]) / 100}]

    @regel(r"^if there is only one enemy, the damage is doubled")
    def _(m):
        return []

    @regel(r"^deals extra damage against (fire|ice|nature|holy|dark)")
    def _(m):
        return [{"a": "dmgx", "el": ELEMENT[m[1].lower()]}]

    @regel(rf"^if (?:the target has|the enemies have|an enemy has) less than {N}% health remaining, deals {N}% damage instead")
    def _(m):
        return [{"a": "exe", "th": zahl(m[1]) / 100, "v": zahl(m[2]) / 100}]

    @regel(r"^(?:the attack|this special skill) bypasses defensive buffs|^the attack bypasses")
    def _(m):
        return [{"a": "flag", "k": "bypass"}]

    @regel(r"^this special skill never misses")
    def _(m):
        return [{"a": "flag", "k": "unmiss"}]

    @regel(r"^this special skill has a chance to deal critical hits")
    def _(m):
        return [{"a": "flag", "k": "crit"}]

    @regel(r"^the attack chains through all the enemies who are adjacent")
    def _(m):
        return [{"a": "flag", "k": "chain"}]

    @regel(rf"^recovers {N}% health (?:for|to) {Z}$")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "heal", "z": z, "v": zahl(m[1]) / 100}]

    @regel(rf"^recovers {N} health (?:for|to) {Z}$")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "healf", "z": z, "v": zahl(m[1])}]

    @regel(rf"^{Z} recovers? {N}% health")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "heal", "z": z, "v": zahl(m[2]) / 100}]

    @regel(rf"^heals {Z} for {N}% of (?:the )?damage dealt")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "steal", "z": z, "v": zahl(m[2]) / 100}]

    @regel(rf"^boosts health of {Z} by {N}")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "boost", "z": z, "v": zahl(m[2])}]

    @regel(r"^boosted health can exceed max hp")
    def _(m):
        return []

    @regel(rf"^{Z} regenerates? {N} (hp|health|boosted health) over {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "hot", "z": z, "v": zahl(m[2]), "n": int(zahl(m[4])), "b": 1 if "boosted" in m[3].lower() else 0}]

    @regel(rf"^{Z} regenerates? {N}% (?:of max )?(?:hp|health) over {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "hotp", "z": z, "v": zahl(m[2]) / 100, "n": int(zahl(m[3]))}]

    # Werte hoch/runter: "<Z> get(s) [-]X% <stat> for N turns"
    @regel(rf"^{Z} gets? {N}% ([a-z ]+?)(?:,? and a further .*?)? (?:for|during) (?:the next )?{N} turns(.*)$")
    def _(m):
        z = ziel(m[1])
        k, el = stat(m[3])
        if not z or not k:
            return None
        v = zahl(m[2]) / 100
        if k == "healin" and v > 0 and "decrease" in m[3].lower():
            v = -v
        s = {"a": "st", "z": z, "k": k, "v": v, "n": int(zahl(m[4]))}
        if el:
            s["el"] = el
        if re.search(r"can't be dispelled|cannot be dispelled", m[5] or "", re.I):
            s["nd"] = 1
        return [s]

    @regel(rf"^{Z} gets? {N}% decrease for any healing received for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "healin", "v": -abs(zahl(m[2])) / 100, "n": int(zahl(m[3]))}]

    @regel(rf"^(?:all )?damage (?:received by )?{Z}(?: receives?)? is (reduced|increased) by {N}% for {N} turns")
    def _(m):
        z = ziel(m[1])
        v = abs(zahl(m[3])) / 100
        return z and [{"a": "st", "z": z, "k": "dmgin", "v": -v if m[2].lower() == "reduced" else v, "n": int(zahl(m[4]))}]

    @regel(rf"^all damage received by {Z} is reduced by {N}% for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "dmgin", "v": -abs(zahl(m[2])) / 100, "n": int(zahl(m[3]))}]

    @regel(rf"^{Z}'s special skill deals an additional {N}% damage for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "spdmg", "v": zahl(m[2]) / 100, "n": int(zahl(m[3]))}]

    # Schaden über Zeit
    @regel(rf"^{Z} (?:has {N}% chance to )?(?:receives?|gets?) {N} ([a-z]+) damage over {N} turns")
    def _(m):
        z = ziel(m[1])
        art = DOT_ART.get(m[4].lower(), "other")
        if not z:
            return None
        s = {"a": "dot", "z": z, "k": art, "v": zahl(m[3]), "n": int(zahl(m[5]))}
        if m[2]:
            s["ch"] = zahl(m[2]) / 100
        return [s]

    @regel(rf"^{Z} has {N}% chance to get {N} ([a-z]+) damage over {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "dot", "z": z, "k": DOT_ART.get(m[4].lower(), "other"), "v": zahl(m[3]),
                       "n": int(zahl(m[5])), "ch": zahl(m[2]) / 100}]

    @regel(rf"^dispels? buffs from {Z}")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "dispel", "z": z}]

    @regel(rf"^(?:safely )?cleanses? status ailments from {Z}")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "cleanse", "z": z}]

    @regel(rf"^reduces the mana of {Z} by {N}%")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "mcut", "z": z, "v": zahl(m[2]) / 100}]

    @regel(rf"^{Z} (?:gains?|gets?|recovers?) {N}% mana$")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "mgain", "z": z, "v": zahl(m[2]) / 100}]

    @regel(rf"^{Z} gains? {N}% mana after {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "mgain", "z": z, "v": zahl(m[2]) / 100, "spaet": int(zahl(m[3]))}]

    @regel(rf"^each defeated ally has an? {N}% chance to (?:get )?revived? with {N}% (?:hp|health)")
    def _(m):
        return [{"a": "revive", "z": "aa", "ch": zahl(m[1]) / 100, "v": zahl(m[2]) / 100}]

    @regel(rf"^revives? (?:all )?defeated allies with {N}% (?:hp|health)")
    def _(m):
        return [{"a": "revive", "z": "aa", "ch": 1.0, "v": zahl(m[1]) / 100}]

    @regel(rf"^{Z} gets? taunt.*?for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "taunt", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^{Z} counterattacks? with {N}% of the damage received for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "counter", "z": z, "v": zahl(m[2]) / 100, "n": int(zahl(m[3]))}]

    @regel(rf"^{Z} (?:are|is|become|becomes) immune to new status ailments for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "immune", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^{Z} can't get their status ailments cleansed.*?for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "cblock", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^{Z} (?:can't|cannot) receive (?:any )?new buffs for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "bblock", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^{Z} (?:can't|cannot) cast any new status effects on enemies or allies for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "sblock", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^blocks talent skill activation for {Z} for {N} turns")
    def _(m):
        return []

    @regel(rf"^summons? (?:an? |\d+ )?([a-z' ]+?)(mega )?minions? (?:for {Z} )?with {N}% hp and {N}% attack inherited from the caster")
    def _(m):
        z = ziel(m[3]) if m[3] else "c"
        return z and [{"a": "minion", "z": z, "v": zahl(m[4]) / 100, "atk": zahl(m[5]) / 100, "mega": 1 if m[2] else 0}]

    @regel(rf"^summons? an? ([a-z' ]+?)(mega )?minion for each ally with {N}% hp and {N}% attack")
    def _(m):
        return [{"a": "minion", "z": "aa", "v": zahl(m[3]) / 100, "atk": zahl(m[4]) / 100, "mega": 1 if m[2] else 0}]

    @regel(rf"^destroys all (?:minions|fiends) from {Z}")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "mdestroy", "z": z}]

    @regel(rf"^{Z} becomes? soul connected for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "share", "z": z, "n": int(zahl(m[2]))}]

    @regel(r"^soul connected allies share received damage")
    def _(m):
        return []

    @regel(rf"^reduces max health of {Z} by {N}")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "maxhp", "z": z, "v": zahl(m[2])}]

    @regel(rf"^casting this special skill inflicts {N} insanity on the caster")
    def _(m):
        return [{"a": "insan", "z": "c", "v": zahl(m[1])}]

    @regel(rf"^{Z} (?:receives?|gets?) {N} insanity")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "insan", "z": z, "v": zahl(m[2])}]

    @regel(rf"^stack(?: \+(\d+))? \(?max: (\d+)\)?: all damage {Z} receives? is (increased|reduced) by {N}%")
    def _(m):
        z = ziel(m[3])
        v = abs(zahl(m[5])) / 100
        return z and [{"a": "stack", "z": z, "k": "dmgin", "v": v if m[4].lower() == "increased" else -v,
                       "max": int(m[2]), "x": int(m[1] or 1)}]

    @regel(rf"^element link gives {Z} {N}% ([a-z ]+?) for {N} turns")
    def _(m):
        z = ziel(m[1])
        k, el = stat(m[3])
        if not z or not k:
            return None
        return [{"a": "st", "z": z, "k": k, "v": zahl(m[2]) / 100, "n": int(zahl(m[4])), "nd": 1}]

    @regel(r"^this effect (?:can't|cannot) be (?:dispelled|cleansed)")
    def _(m):
        return [{"a": "nd"}]

    # Passive Wiederbelebung („If this Hero is defeated during the first 4 turns …“)
    @regel(rf"^if this (?:hero|character) is defeated during the first {N} turns of a battle, they are resurrected.*?with {N}% health")
    def _(m):
        return [{"a": "selfrev", "z": "c", "n": int(zahl(m[1])), "v": zahl(m[2]) / 100}]


    # ---- weitere häufige Sätze ----
    @regel(rf"^deals {N}% damage to the target and {N} random enemies")
    def _(m):
        return [{"a": "dmg", "z": "t", "v": zahl(m[1]) / 100}, {"a": "dmg", "z": "r" + str(int(zahl(m[2]))), "v": zahl(m[1]) / 100}]

    @regel(rf"^deals {N}% damage to (?:all other enemies|a random different enemy)")
    def _(m):
        z = "r1" if "random" in m[0].lower() else "ne"
        return [{"a": "dmg", "z": z, "v": zahl(m[1]) / 100}]

    @regel(rf"^deals {N}% damage to the target and minor damage to all other enemies")
    def _(m):
        return [{"a": "dmg", "z": "t", "v": zahl(m[1]) / 100}, {"a": "dmg", "z": "ne", "v": zahl(m[1]) / 100 * 0.3}]

    @regel(rf"^deals {N}% damage to the target and nearby enemies and inflicts {N} insanity on them")
    def _(m):
        return [{"a": "dmg", "z": "tn", "v": zahl(m[1]) / 100}, {"a": "insan", "z": "tn", "v": zahl(m[2])}]

    @regel(rf"^deals {N}% more damage if the target is of the (fire|ice|nature|holy|dark) element")
    def _(m):
        return [{"a": "dmgx", "el": ELEMENT[m[2].lower()], "v": zahl(m[1]) / 100}]

    @regel(rf"^if the (?:enemy|target) has less than {N}% health remaining, deals {N}% damage to the target and minor damage to nearby enemies")
    def _(m):
        return [{"a": "exe", "th": zahl(m[1]) / 100, "v": zahl(m[2]) / 100}]

    @regel(rf"^has a {N}% chance for additional hits on random enemies up to {N} times")
    def _(m):
        return [{"a": "dmg", "z": "r1", "v": -1, "ch": zahl(m[1]) / 100, "wdh": int(zahl(m[2]))}]

    @regel(rf"^the attack has a {N}% chance to bypass defensive buffs")
    def _(m):
        return [{"a": "flag", "k": "bypass", "ch": zahl(m[1]) / 100}]

    @regel(r"^damage bypasses target's minions")
    def _(m):
        return [{"a": "flag", "k": "minionbypass"}]

    @regel(r"^this effect spreads to nearby enemies")
    def _(m):
        return [{"a": "spread"}]

    @regel(rf"^if the target is defeated by the attack, the caster (?:recovers {N}% health and )?gains {N}% mana")
    def _(m):
        r = [{"a": "onkill", "k": "mana", "v": zahl(m[2]) / 100}]
        if m[1]:
            r.append({"a": "onkill", "k": "heal", "v": zahl(m[1]) / 100})
        return r

    @regel(rf"^for each enemy defeated by the attack, the caster recovers {N}% health and gains {N}% mana")
    def _(m):
        return [{"a": "onkill", "k": "mana", "v": zahl(m[2]) / 100}, {"a": "onkill", "k": "heal", "v": zahl(m[1]) / 100}]

    @regel(rf"^{Z} (?:are|is) immune to new status effect buffs for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "bblock", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^{Z} (?:are|is) immune to buff dispels(?: and reallocations)? for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "dprot", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^if the caster is defeated during the next {N} turns, they are resurrected.*?with {N}% health")
    def _(m):
        return [{"a": "selfrev", "z": "c", "n": int(zahl(m[1])), "v": zahl(m[2]) / 100}]

    @regel(rf"^recovers {N}% health for the ally with the lowest remaining hp")
    def _(m):
        return [{"a": "heal", "z": "wa", "v": zahl(m[1]) / 100}]

    @regel(rf"^{Z} gets? silenced for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "silence", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^{Z} reduces? all received damage by {N}% for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "dmgin", "v": -abs(zahl(m[2])) / 100, "n": int(zahl(m[3]))}]

    @regel(rf"^{Z} takes? {N}% increased damage from status ailments(?: and negative stacks)? for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "dotin", "v": zahl(m[2]) / 100, "n": int(zahl(m[3]))}]

    @regel(rf"^boosts all allies' health by {N}% of damage dealt")
    def _(m):
        return [{"a": "steal", "z": "aa", "v": zahl(m[1]) / 100, "b": 1}]

    @regel(rf"^stack(?: \+(\d+))?(?: \(?max: (\d+)\)?)? ?: {Z} gets? {N}% ([a-z ]+)$")
    def _(m):
        z = ziel(m[3])
        k, el = stat(m[5])
        if not z or not k:
            return None
        return [{"a": "stack", "z": z, "k": k, "v": zahl(m[4]) / 100, "max": int(m[2] or 10), "x": int(m[1] or 1)}]

    @regel(rf"^growth: {Z} gets? {N} attack(?: and {N} defense)?")
    def _(m):
        z = ziel(m[1])
        r = [{"a": "flat", "z": z, "k": "atk", "v": zahl(m[2])}]
        if m[3]:
            r.append({"a": "flat", "z": z, "k": "def", "v": zahl(m[3])})
        return z and r

    @regel(rf"^wither: {Z} gets? -?{N} (attack|defense)(?: and -?{N} (attack|defense))?")
    def _(m):
        z = ziel(m[1])
        r = [{"a": "flat", "z": z, "k": "atk" if m[3].lower() == "attack" else "def", "v": -zahl(m[2])}]
        if m[4]:
            r.append({"a": "flat", "z": z, "k": "atk" if m[5].lower() == "attack" else "def", "v": -zahl(m[4])})
        return z and r

    @regel(rf"^summons an? [a-z' ]*fiend for {Z}(?: and (fire|ice|nature|holy|dark) enemies)?")
    def _(m):
        z = ziel(m[1])
        if not z:
            return None
        CTX["fiend"] = {"a": "fiend", "z": z, "v": 2.0}
        return [CTX["fiend"]]

    @regel(rf"^the fiend damages (?:the enemy|its target) with {N}% attack every turn")
    def _(m):
        f = CTX.get("fiend")
        if f is None:
            return [{"a": "fiend", "z": "t", "v": zahl(m[1]) / 100}]
        f["v"] = zahl(m[1]) / 100
        return []

    @regel(rf"^{Z} receives? ([a-z]+ [a-z]+) for {N} turns$")
    def _(m):
        z = ziel(m[1])
        if not z:
            return None
        CTX["benannt"] = {"z": z, "n": int(zahl(m[3]))}
        return []

    @regel(rf"^the [a-z ]+ deals {N} ([a-z]+) damage(?: and lowers the target's ([a-z ]+?) by {N}%)? each turn")
    def _(m):
        b = CTX.get("benannt") or {"z": "t", "n": 3}
        r = [{"a": "dot", "z": b["z"], "k": DOT_ART.get(m[2].lower(), "other"), "v": zahl(m[1]) * b["n"], "n": b["n"]}]
        if m[3]:
            k, _el = stat(m[3])
            if k:
                r.append({"a": "st", "z": b["z"], "k": k, "v": -abs(zahl(m[4])) / 100 * min(b["n"], 3), "n": b["n"]})
        return r

    @regel(rf"^{Z} can't revive their allies or themselves for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "rvblock", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^steals all dispellable buffs from {Z}")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "dispel", "z": z, "steal": 1}]

    @regel(rf"^the caster steals {N}% of any healing applied to {Z} for {N} turns")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "st", "z": z, "k": "healin", "v": -zahl(m[1]) / 100, "n": int(zahl(m[3]))}]

    @regel(rf"^{Z} reflects? status ailments to a random character on the opposing team for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "immune", "z": z, "n": int(zahl(m[2])), "reflect": 1}]

    @regel(r"^the duration of status ailments is reset for all enemies")
    def _(m):
        return []

    @regel(r"^rearranges the enemy positions randomly")
    def _(m):
        return []

    @regel(rf"^element link gives (?:all )?(fire|ice|nature|holy|dark) allies {N}% attack and {N}% defense for {N} turns")
    def _(m):
        z = "el:" + ELEMENT[m[1].lower()]
        n = int(zahl(m[4]))
        return [{"a": "st", "z": z, "k": "atk", "v": zahl(m[2]) / 100, "n": n, "nd": 1},
                {"a": "st", "z": z, "k": "def", "v": zahl(m[3]) / 100, "n": n, "nd": 1}]

    @regel(rf"^element link gives {N}% ([a-z ]+?) for all (fire|ice|nature|holy|dark) allies for {N} turns")
    def _(m):
        k, _el = stat(m[2])
        return k and [{"a": "st", "z": "el:" + ELEMENT[m[3].lower()], "k": k, "v": zahl(m[1]) / 100, "n": int(zahl(m[4])), "nd": 1}]

    @regel(rf"^attacks {Z} with [a-z ]+ strike, dealing up to {N} damage")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "dmgf", "z": z, "v": zahl(m[2]) * 0.75}]

    @regel(rf"^deals {N}% damage to the enemy with the highest remaining hp")
    def _(m):
        return [{"a": "dmg", "z": "hp", "v": zahl(m[1]) / 100}]

    @regel(rf"^stack(?: \+\d+)?(?: \(?max: \d+\)?)? ?: {Z} recovers? {N} hp each turn")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "hot", "z": z, "v": zahl(m[2]) * 6, "n": 6, "b": 0}]

    @regel(rf"^all hit targets get {N}% ([a-z ]+?) for {N} turns")
    def _(m):
        k, _el = stat(m[2])
        return k and [{"a": "st", "z": CTX.get("letztesZiel", "t"), "k": k, "v": zahl(m[1]) / 100, "n": int(zahl(m[3]))}]

    @regel(rf"^each stack increases all damage the target receives by {N}%")
    def _(m):
        return [{"a": "st", "z": "t", "k": "dmgin", "v": zahl(m[1]) / 100 * 3, "n": 6}]

    @regel(rf"^{Z} gets? {N}% chance to dodge special skills(?: that deal damage)? for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "dodge", "v": zahl(m[2]) / 100, "n": int(zahl(m[3]))}]

    @regel(rf"^{Z} gets? {N}% attack with {N}% accuracy for {N} turns")
    def _(m):
        z = ziel(m[1])
        n = int(zahl(m[4]))
        return z and [{"a": "st", "z": z, "k": "atk", "v": zahl(m[2]) / 100, "n": n},
                      {"a": "st", "z": z, "k": "acc", "v": -abs(zahl(m[3])) / 100, "n": n}]

    @regel(rf"^{Z} bypass defensive buffs with their attacks for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "bypass", "v": 1, "n": int(zahl(m[2]))}]

    @regel(rf"^boosts the caster's health by {N}% of damage dealt")
    def _(m):
        return [{"a": "steal", "z": "c", "v": zahl(m[1]) / 100, "b": 1}]

    @regel(rf"^the caster shifts into ghost form for {N} turns")
    def _(m):
        return [{"a": "st", "z": "c", "k": "dodge", "v": 0.75, "n": int(zahl(m[1])), "nd": 1}]

    @regel(rf"^steals {N}% mana from the target and distributes it to allies")
    def _(m):
        return [{"a": "mcut", "z": "t", "v": zahl(m[1]) / 100}, {"a": "mgain", "z": "aa", "v": zahl(m[1]) / 100 / 4}]

    @regel(rf"^the caster gets an additional {N}% attack power for the next special skill they cast")
    def _(m):
        return [{"a": "st", "z": "c", "k": "spdmg", "v": zahl(m[1]) / 100, "n": 20, "einmal": 1}]

    @regel(rf"^{Z} receives? a (small|moderate|large) amount of mana over {N} turns")
    def _(m):
        z = ziel(m[1])
        v = {"small": 0.5, "moderate": 0.8, "large": 1.2}[m[2].lower()]
        return z and [{"a": "mregen", "z": z, "v": v, "n": int(zahl(m[3]))}]

    @regel(rf"^{Z} (?:receives?|gets?) {N} ?- ?{N} increasing ([a-z]+) damage each turn for {N} turns")
    def _(m):
        z = ziel(m[1])
        n = int(zahl(m[5]))
        return z and [{"a": "dot", "z": z, "k": DOT_ART.get(m[4].lower(), "other"), "v": (zahl(m[2]) + zahl(m[3])) / 2 * n, "n": n}]

    @regel(rf"^{Z} (?:receives?|gets?) {N} [a-z]+ ([a-z]+) damage over {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "dot", "z": z, "k": DOT_ART.get(m[3].lower(), "other"), "v": zahl(m[2]), "n": int(zahl(m[4]))}]

    return P


MUSTER = muster_liste()
CTX = {}


def satz_parsen(s):
    t = s.strip()
    vorsatz = re.match(r"^at the start of (?:each|every) battle,\s*", t, re.I)
    if vorsatz:
        t = t[vorsatz.end():]
    t = re.sub(r"^(?:then|also|additionally),?\s*", "", t, flags=re.I)
    for rx, fn in MUSTER:
        m = rx.search(t)
        if m:
            r = fn(m)
            if r is not None:
                return r
    return None


UNWICHTIG = re.compile(
    r"^(stack$|titans and mythic titans|the mimic chest|status effects affecting|up to maximum|"
    r"this effect also prevents|external effects|the effect is triggered|shields and normal attacks|"
    r"after a character has been revived|each character can trigger|this includes|this effect is stubborn|"
    r"the effect is stronger against|the damage is reduced on each consecutive|the effect gets diminished|"
    r"each enemy can only be hit once|additional hits deal minor damage|when an? (attacking|defending) hero casts|"
    r"all status effects and stacks are removed when|attack team:|defense team:|otherwise:|against titans|"
    r"against (fire|ice|nature|holy|dark) characters, this status effect|this status effect is undispellable and lasts|"
    r"the effect duration resets|it disappears after absorbing|the [a-z ]+ absorbs healing|when the [a-z ]+ disappears|"
    r"growth boon|deals extra damage against heroes with minions|this effect damages mega minions|"
    r"the additional attack power increases|the damage (is increased|increases) by|cleansing reduces|dispelling reduces|"
    r"soul connected enemies share|the caster absorbs \\d+% of dealt|this effect cannot be dispelled$|$)", re.I)


def klammern_ueber_zeilen(lines):
    """Klammern, die über mehrere Zeilen gehen (Erklärungen mit [***]), komplett entfernen."""
    raus, tiefe = [], 0
    for roh in lines:
        t = saeubern(roh)
        sauber = ""
        for ch in t:
            if ch == "(":
                tiefe += 1
            elif ch == ")":
                tiefe = max(0, tiefe - 1)
            elif tiefe == 0:
                sauber += ch
        if sauber.strip():
            raus.append(re.sub(r"\s+", " ", sauber).strip())
    return raus


def texte_parsen(lines, passiv=False):
    schritte, offen, gesamt, verstanden = [], [], 0, 0
    CTX.clear()
    for t in klammern_ueber_zeilen(lines):
        for s in saetze(t):
            if UNWICHTIG.search(s) or len(s) < 8:
                continue
            gesamt += 1
            r = satz_parsen(s)
            if r is None:
                offen.append(s[:140])
                continue
            verstanden += 1
            for x in r:
                if x.get("a") == "dmg":
                    CTX["letztesZiel"] = x["z"]
                if x.get("a") == "spread":
                    for y in reversed(schritte):
                        if y.get("a") in ("dot", "st") and y.get("z") == "t":
                            y["z"] = "tn"
                            break
                    continue
                if x.get("a") == "nd":
                    if schritte:
                        schritte[-1]["nd"] = 1
                    continue
                schritte.append(x)
    return schritte, offen, gesamt, verstanden


def held_parsen(h, passiv_tab=None):
    """h: Held-Eintrag mit 'ske' (Spezial englisch), 'aee' (Äther englisch), 'p' (Passiv-IDs)."""
    sp, offen, g1, v1 = texte_parsen(ersten_abschnitt(h.get("ske") or []))
    pa, offen2, g2, v2 = [], [], 0, 0
    texte = []
    aee = h.get("aee")
    if isinstance(aee, dict) and aee.get("description"):
        texte.append(aee["description"])
    pa_ae, off_ae, g2, v2 = texte_parsen(texte, passiv=True)
    for x in pa_ae:
        x["ae"] = 1  # gilt nur mit Äther (Limit Break)
    pa += pa_ae
    if passiv_tab:
        for pid in h.get("p") or []:
            info = passiv_tab.get(pid) or {}
            if info.get("xe"):
                s, o, g, v = texte_parsen([info["xe"]], passiv=True)
                pa += [x for x in s if x.get("a") in ("st", "hot", "boost", "selfrev", "counter", "immune", "minion", "taunt")]
    ok = round(v1 / g1, 2) if g1 else 0.0
    erg = {"sp": sp, "ok": ok}
    if pa:
        erg["pa"] = pa
    if offen:
        erg["x"] = offen[:6]
    return erg


def runden(x):
    """Zahlen kürzen, damit helden.json klein bleibt."""
    if isinstance(x, float):
        r = round(x, 3)
        return int(r) if r == int(r) and abs(r) >= 1 else r
    if isinstance(x, list):
        return [runden(v) for v in x]
    if isinstance(x, dict):
        return {k: runden(v) for k, v in x.items()}
    return x


if __name__ == "__main__":
    import json
    import sys
    import collections
    pfad = sys.argv[1] if len(sys.argv) > 1 else "assets/data/helden.json"
    d = json.load(open(pfad))
    oks, fehl = [], collections.Counter()
    voll = 0
    for h in d["helden"]:
        r = held_parsen(h, d.get("passive"))
        oks.append(r["ok"])
        if r["ok"] >= 0.999 and r["sp"]:
            voll += 1
        for s in r.get("x", []):
            fehl[re.sub(r"\d[\d,.]*", "N", s)[:110]] += 1
    print("Helden:", len(oks), "voll verstanden:", voll, f"({voll / len(oks):.0%})",
          "Durchschnitt:", f"{sum(oks) / len(oks):.0%}")
    for k, v in fehl.most_common(int(sys.argv[2]) if len(sys.argv) > 2 else 40):
        print(v, k)

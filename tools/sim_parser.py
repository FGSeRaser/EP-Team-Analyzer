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
    (r"the target and all (fire|ice|nature|holy|dark) enemies", "tel"),
    (r"all (fire|ice|nature|holy|dark) enemies", "eel"),
    (r"all enemies who own a minion or a fiend", "aem"),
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
    (r"special skill damage", "spdmg"),
    (r"for all healing received|for any healing received|healing received", "healin"),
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
            if key in ("tel", "eel"):
                return key + ":" + ELEMENT[m.group(1)]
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
    t = re.sub(r"\s*\[\*+\]\s*", ". ", t).strip(". ")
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
        CTX["fiend"] = {"a": "fiend", "z": z, "v": 0.6}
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

    # ================= Erweiterung 2 (häufige Sätze neuer Helden) =================
    @regel(rf"^deals {N}% damage to the target and (?:one|1) random enemy")
    def _(m):
        return [{"a": "dmg", "z": "t", "v": zahl(m[1]) / 100}, {"a": "dmg", "z": "r1", "v": zahl(m[1]) / 100}]

    @regel(rf"^deals {N}% damage to a random enemy")
    def _(m):
        return [{"a": "dmg", "z": "r1", "v": zahl(m[1]) / 100}]

    @regel(rf"^deals {N}% damage to the enemy with the lowest remaining (?:hp|health)")
    def _(m):
        return [{"a": "dmg", "z": "lo", "v": zahl(m[1]) / 100}]

    @regel(rf"^deals {N}% damage to {Z} and inflicts {N} insanity on them")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "dmg", "z": z, "v": zahl(m[1]) / 100}, {"a": "insan", "z": z, "v": zahl(m[3])}]

    @regel(rf"^deals {N}% damage against enemies with any defensive buffs, minions or mega minions")
    def _(m):
        return [{"a": "dmgbed", "k": "schutz", "v": zahl(m[1]) / 100}]

    @regel(rf"^enemies with any defensive buffs, minions or mega minions receive -?{N}% defense for {N} turns")
    def _(m):
        return [{"a": "st", "z": "ae", "k": "def", "v": -zahl(m[1]) / 100, "n": int(zahl(m[2])), "bed": "schutz"}]

    @regel(rf"^if the target has more than {N}% health remaining, deals {N}% damage instead")
    def _(m):
        return [{"a": "exe", "th": -zahl(m[1]) / 100, "v": zahl(m[2]) / 100}]

    @regel(rf"^deals extra damage if the target is (fire|ice|nature|holy|dark)")
    def _(m):
        return [{"a": "dmgx", "el": ELEMENT[m[1].lower()], "v": 1.0}]

    @regel(rf"^all hit targets (?:receive|get) {N} ([a-z]+) damage over {N} turns")
    def _(m):
        return [{"a": "dot", "z": CTX.get("letztesZiel", "t"), "k": DOT_ART.get(m[2].lower(), "other"), "v": zahl(m[1]), "n": int(zahl(m[3]))}]

    @regel(rf"^all hit targets get {N} insanity")
    def _(m):
        return [{"a": "insan", "z": CTX.get("letztesZiel", "t"), "v": zahl(m[1])}]

    @regel(rf"^(?:increases the mana of {Z} by|{Z} gains?) {N}%(?: mana)?$")
    def _(m):
        z = ziel(m[1] or m[2])
        return z and [{"a": "mgain", "z": z, "v": zahl(m[3]) / 100}]

    @regel(rf"^after the special skill has been cast, increases the mana of the caster by {N}%")
    def _(m):
        return [{"a": "mgain", "z": "c", "v": zahl(m[1]) / 100}]

    @regel(rf"^reduces the mana of the enemy with the most mana by {N}%")
    def _(m):
        return [{"a": "mcut", "z": "mm", "v": zahl(m[1]) / 100}]

    @regel(rf"^reduces the mana of all other enemies by {N}%")
    def _(m):
        return [{"a": "mcut", "z": "ne", "v": zahl(m[1]) / 100}]

    @regel(rf"^(?:safely )?cleanses? status ailments from {Z} at the end of each turn for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "cleanseot", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^(?:safely )?cleanses? (?:the latest|the newest|{N}) (?:cleansable )?status ailments? from {Z}")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "cleanse", "z": z, "anz": int(zahl(m[1])) if m[1] else 1}]

    @regel(rf"^lifts the latest cleansable status ailment from {Z}")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "cleanse", "z": z, "anz": 1}]

    @regel(rf"^(?:safely )?dispels? (?:{N}|the latest|the newest) (?:dispellable )?(?:status effect )?buffs? from {Z}")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "dispel", "z": z, "anz": int(zahl(m[1])) if m[1] else 1}]

    @regel(rf"^(?:safely )?dispels? (?:status effect |all dispellable )?buffs from {Z}")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "dispel", "z": z}]

    @regel(rf"^{Z} recovers? {N} (?:health|hp) after {N} turns?")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "healspaet", "z": z, "v": zahl(m[2]), "n": int(zahl(m[3]))}]

    @regel(rf"^wild: for {N} turns, {Z} either regenerate {N} hp or receive {N} boosted health each turn")
    def _(m):
        z = ziel(m[2])
        n = int(zahl(m[1]))
        return z and [{"a": "hot", "z": z, "v": (zahl(m[3]) + zahl(m[4])) / 2 * n, "n": n, "b": 1}]

    @regel(rf"^at the end of each turn, {Z} shoots? an? [a-z' ]+ at a random enemy for {N} turns")
    def _(m):
        CTX["periodisch"] = {"a": "pdmg", "z": "r1", "v": 1.0, "n": int(zahl(m[2])),
                             "anz": 3 if ziel(m[1]) in ("cn", "aa") else 1}
        return [CTX["periodisch"]]

    @regel(rf"^each [a-z' ]+ deals {N}% damage$")
    def _(m):
        p = CTX.get("periodisch")
        if p is None:
            return None
        p["v"] = zahl(m[1]) / 100
        return []

    @regel(rf"^each [a-z' ]+ reduces the max health of the hit enemy by {N}")
    def _(m):
        p = CTX.get("periodisch")
        if p is None:
            return None
        p["maxhp"] = zahl(m[1])
        return []

    @regel(rf"^the caster shifts into [a-z ]*ghost form for {N} turns")
    def _(m):
        CTX["geist"] = int(zahl(m[1]))
        return [{"a": "st", "z": "c", "k": "dodge", "v": 0.9, "n": int(zahl(m[1])), "nd": 1}]

    @regel(rf"^at the end of each turn, [a-z ]+ deals {N}% damage to a random enemy( and dispels buffs from them)?")
    def _(m):
        r = [{"a": "pdmg", "z": "r1", "v": zahl(m[1]) / 100, "n": CTX.get("geist", 2), "anz": 1}]
        if m[2]:
            r[0]["dispel"] = 1
        return r

    @regel(rf"^each turn, [a-z ]+ deals {N} damage to the afflicted enem(?:y|ies) and {N} damage to nearby enemies")
    def _(m):
        return [{"a": "dot", "z": "t", "k": "other", "v": zahl(m[1]) * 3, "n": 3},
                {"a": "dot", "z": "n", "k": "other", "v": zahl(m[2]) * 3, "n": 3}]

    @regel(rf"^{Z} automatically casts (?:shifting )?mindless attack on a random ally when mana is full at the start of a turn during {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "mindless", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^{Z} (?:resists?|are immune to) new (?:minions|fiends)(?: and mega (?:minions|fiends))? for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "mblock", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^{Z} (?:are|is) immune to new negative mana effects for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "mimmun", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^{Z} (?:are|is) immune to new effects that prevent the use of special skills for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "simmun", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^{Z} (?:have|has) a {N}% chance to drop any received damage to {N} for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "dmgin", "v": -zahl(m[2]) / 100 * 0.95, "n": int(zahl(m[4]))}]

    @regel(rf"^for {N} turns, the target receives {N}% of all damage dealt to their allies")
    def _(m):
        return [{"a": "magnet", "z": "t", "v": zahl(m[2]) / 100, "n": int(zahl(m[1]))}]

    @regel(rf"^the caster counterattacks a random enemy with {N}% of the damage received for {N} turns")
    def _(m):
        return [{"a": "counter", "z": "c", "v": zahl(m[1]) / 100, "n": int(zahl(m[2]))}]

    @regel(rf"^ransacks the target, stealing {N} health and a buff")
    def _(m):
        return [{"a": "dmgf", "z": "t", "v": zahl(m[1])}, {"a": "healf", "z": "c", "v": zahl(m[1])},
                {"a": "dispel", "z": "t", "anz": 1, "steal": 1}]

    @regel(rf"^after {N} turns?,? the target gets paralyzed for {N} turns")
    def _(m):
        return [{"a": "silence", "z": "t", "n": int(zahl(m[1])) + int(zahl(m[2])), "spaet": int(zahl(m[1]))}]

    @regel(rf"^{Z} gets? (?:stunned|paralyzed|frozen|petrified) for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "silence", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^the target falls into deep sleep and receives {N}% increased damage while in deep sleep")
    def _(m):
        return [{"a": "silence", "z": "t", "n": 2}, {"a": "st", "z": "t", "k": "dmgin", "v": zahl(m[1]) / 100, "n": 2}]

    @regel(rf"^all allies get a [a-z ]+ward for {N} turns, that reduces incoming special skill damage by up to -?{N}")
    def _(m):
        return [{"a": "st", "z": "aa", "k": "dmgin", "v": -0.25, "n": int(zahl(m[1]))}]

    @regel(rf"^reduces damage by additional {N}% when the attacker is of the (fire|ice|nature|holy|dark) element")
    def _(m):
        return []

    @regel(rf"^steals all minions or a mega minion from the target")
    def _(m):
        return [{"a": "mdestroy", "z": "t", "steal": 1}]

    @regel(rf"^deals {N} extra damage if the target has boosted health")
    def _(m):
        return []

    @regel(rf"^damage is increased against targets with boosted health, minions or a mega minion")
    def _(m):
        return [{"a": "dmgbed", "k": "schutz", "v": 0.3, "rel": 1}]

    @regel(rf"^(?:the )?(?:attack|counterattack damage) increases by {N}% each turn, up to {N}%")
    def _(m):
        return []

    @regel(rf"^stack ?: each hit increases all damage the target receives by {N}%")
    def _(m):
        return [{"a": "stack", "z": "t", "k": "dmgin", "v": zahl(m[1]) / 100, "max": 10, "x": 1}]

    @regel(rf"^stack ?: the caster gets {N}% attack against the weaker element")
    def _(m):
        return [{"a": "stack", "z": "c", "k": "atk", "v": zahl(m[1]) / 100 * 0.5, "max": 10, "x": 1}]

    @regel(rf"^element link summons an? [a-z' ]*(mega )?minion for all (fire|ice|nature|holy|dark) allies with {N}% hp and {N}% attack")
    def _(m):
        return [{"a": "minion", "z": "el:" + ELEMENT[m[2].lower()], "v": zahl(m[3]) / 100, "atk": zahl(m[4]) / 100, "mega": 1 if m[1] else 0}]

    @regel(rf"^deals additional {N}% damage (?:per|for each) [a-z ]+, up to {N}% damage in total")
    def _(m):
        return [{"a": "dmgbed", "k": "zusatz", "v": zahl(m[2]) / 100 * 0.4}]

    @regel(rf"^the (?:more|less) mana the enemies have, the more damage they will receive, up to {N}%")
    def _(m):
        return [{"a": "dmgbed", "k": "zusatz", "v": 0.0, "f": zahl(m[1]) / 100 * 0.5}]

    @regel(rf"^casts full removal on the caster")
    def _(m):
        return [{"a": "cleanse", "z": "c"}]

    @regel(rf"^{Z} gets? {N}% (defense|attack) against special skills for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "spdef", "v": zahl(m[2]) / 100, "n": int(zahl(m[4]))}]

    @regel(rf"^{Z} gets? -?{N}% defense against special skills(?: for {N} turns)?")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "spdef", "v": -abs(zahl(m[2])) / 100, "n": int(zahl(m[3])) if m[3] else 3}]

    @regel(rf"^the caster receives {N}% boosted health for each effect removed")
    def _(m):
        return [{"a": "boostp", "z": "c", "v": zahl(m[1]) / 100 * 2}]

    @regel(rf"^(?:all )?{Z} reflects? status effect buffs to a random character on the opposing team for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "bblock", "z": z, "n": int(zahl(m[2]))}]

    @regel(rf"^reduces the duration of all enemies' active buffs by {N} turns?")
    def _(m):
        return [{"a": "bkurz", "z": "ae", "v": int(zahl(m[1]))}]

    @regel(rf"^the duration of buffs is reset for all allies")
    def _(m):
        return []

    @regel(rf"^(?:all allies get|the caster gets) sticky surface for {N} turns")
    def _(m):
        return [{"a": "st", "z": "aa", "k": "dmgin", "v": -0.1, "n": int(zahl(m[1]))}]

    @regel(rf"^summons an? [a-z' ]*fiend to each hit enemy")
    def _(m):
        return [{"a": "fiend", "z": CTX.get("letztesZiel", "t"), "v": 1.0}]

    @regel(rf"^the fiend damages the enem(?:y|ies) with {N}% attack every turn")
    def _(m):
        f = CTX.get("fiend")
        if f is not None:
            f["v"] = zahl(m[1]) / 100
            return []
        return [{"a": "fiend", "z": "t", "v": zahl(m[1]) / 100}]

    @regel(rf"^hit enemies become afflicted with [a-z ]+")
    def _(m):
        return [{"a": "dot", "z": CTX.get("letztesZiel", "t"), "k": "other", "v": 600, "n": 3}]

    @regel(rf"^(?:slime revive|if defeated while [a-z ]+ is active)")
    def _(m):
        return [{"a": "selfrev", "z": "c", "n": 4, "v": 0.3}]

    @regel(rf"^the caster absorbs {N}% of dealt [a-z]+ damage as health")
    def _(m):
        return []

    @regel(rf"^the target hit by the [a-z ]+ receives {N} ([a-z]+) damage over {N} turns")
    def _(m):
        return [{"a": "dot", "z": "r1", "k": DOT_ART.get(m[2].lower(), "other"), "v": zahl(m[1]), "n": int(zahl(m[3]))}]

    @regel(rf"^each hit has {N}% accuracy")
    def _(m):
        return [{"a": "st", "z": "c", "k": "acc", "v": -(1 - zahl(m[1]) / 100), "n": 1}]

    @regel(rf"^the caster steals generated mana of all enemies over {N} turns")
    def _(m):
        return [{"a": "st", "z": "ae", "k": "mana", "v": -0.5, "n": int(zahl(m[1]))}]

    @regel(rf"^deals {N} ?- ?{N} damage to all enemies after {N} turns")
    def _(m):
        return [{"a": "pdmgf", "z": "ae", "v": (zahl(m[1]) + zahl(m[2])) / 2, "spaet": int(zahl(m[3]))}]

    @regel(rf"^{Z} becomes? soul bound for {N} turns")
    def _(m):
        return []

    # ================= Erweiterung 3 =================
    @regel(rf"^{Z} gets? {N}% chance to dodge special skills(?: that deal damage)?(?: for {N} turns)?$")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "dodge", "v": zahl(m[2]) / 100, "n": int(zahl(m[3])) if m[3] else 3}]

    @regel(rf"^all allies except the caster get {N}% chance to dodge special skills for {N} turns")
    def _(m):
        return [{"a": "st", "z": "ao", "k": "dodge", "v": zahl(m[1]) / 100, "n": int(zahl(m[2]))}]

    @regel(rf"^deals {N}% [a-z]+ damage to {Z}$")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "dmg", "z": z, "v": zahl(m[1]) / 100}]

    @regel(rf"^all hit targets receive {N} [a-z]+ ([a-z]+) damage over {N} turns")
    def _(m):
        return [{"a": "dot", "z": CTX.get("letztesZiel", "t"), "k": DOT_ART.get(m[2].lower(), "other"), "v": zahl(m[1]), "n": int(zahl(m[3]))}]

    @regel(rf"^stores all damage dealt to the caster for {N} turns")
    def _(m):
        return [{"a": "st", "z": "c", "k": "dmgin", "v": -0.1, "n": int(zahl(m[1]))}]

    @regel(rf"^when the effect ends, stored damage is dealt to all enemies, up to a maximum of {N} damage")
    def _(m):
        return [{"a": "pdmgf", "z": "ae", "v": zahl(m[1]) * 0.5, "spaet": 3}]

    @regel(rf"^the [a-z ]+mega minion safely cleanses the latest cleansable status ailment from all allies each turn")
    def _(m):
        return [{"a": "cleanseot", "z": "aa", "n": 4}]

    @regel(rf"^{Z} (?:have|has) a {N}% chance to reflect any status ailments to a random character on the opposing team for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "resist", "v": zahl(m[2]) / 100, "n": int(zahl(m[3]))}]

    @regel(rf"^each dodge damages the attacker for {N} damage")
    def _(m):
        return []

    @regel(rf"^[a-z ]+ safely removes buffs before dealing damage")
    def _(m):
        return [{"a": "dispel", "z": CTX.get("letztesZiel", "t")}]

    @regel(rf"^damage is reduced by -?{N}% for each removed buff")
    def _(m):
        return []

    @regel(rf"^{Z} gets? soul bound for {N} turns")
    def _(m):
        return []

    @regel(rf"^lifts all cleansable status ailments from {Z} and randomly distributes them on enemies")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "cleanse", "z": z}]

    @regel(rf"^while afflicted with the [a-z ]+, the owner can't gain new status effect buffs")
    def _(m):
        return [{"a": "bblock", "z": CTX.get("letztesZiel", "t"), "n": 3}]

    @regel(rf"^[a-z ]+ explode in {N} turns dealing {N} damage to their owner")
    def _(m):
        return [{"a": "pdmgf", "z": CTX.get("letztesZiel", "t"), "v": zahl(m[2]), "spaet": int(zahl(m[1]))}]

    @regel(rf"^stack ?: all damage {Z} receives? is increased by {N}%")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "stack", "z": z, "k": "dmgin", "v": zahl(m[2]) / 100, "max": 10, "x": 1}]

    @regel(rf"^{Z} gets? lasting {N} health regeneration per turn")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "hot", "z": z, "v": zahl(m[2]) * 6, "n": 6, "b": 0}]

    @regel(rf"^the target receives lasting {N} ([a-z]+) damage per turn")
    def _(m):
        return [{"a": "dot", "z": "t", "k": DOT_ART.get(m[2].lower(), "other"), "v": zahl(m[1]) * 6, "n": 6}]

    @regel(rf"^harvests buffs from {Z}")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "dispel", "z": z}]

    @regel(rf"^all enemies fall into deep sleep and receive {N}% increased damage while in deep sleep")
    def _(m):
        return [{"a": "silence", "z": "ae", "n": 2}, {"a": "st", "z": "ae", "k": "dmgin", "v": zahl(m[1]) / 100, "n": 2}]

    @regel(rf"^steals a random dispellable buff from the target to the caster")
    def _(m):
        return [{"a": "dispel", "z": "t", "anz": 1, "steal": 1}]

    @regel(rf"^the enemies on the edges of the enemy formation resist healing")
    def _(m):
        return [{"a": "st", "z": "ed", "k": "healin", "v": -1.0, "n": 3}]

    @regel(rf"^the caster activates stoneskin")
    def _(m):
        return [{"a": "st", "z": "c", "k": "dmgin", "v": -0.6, "n": 2}]

    @regel(rf"^hit enemies receive resonance for {N} turns")
    def _(m):
        return [{"a": "dot", "z": CTX.get("letztesZiel", "t"), "k": "other", "v": 500, "n": int(zahl(m[1]))}]

    @regel(rf"^{Z} succumbs? to fear for {N} turns")
    def _(m):
        z = ziel(m[1])
        n = int(zahl(m[2]))
        return z and [{"a": "dispel", "z": z}, {"a": "st", "z": z, "k": "def", "v": -0.4, "n": n}, {"a": "bblock", "z": z, "n": n}]

    @regel(rf"^uproots debuffs from {Z}")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "cleanse", "z": z}]

    @regel(rf"^{Z} receives? [a-z ]+ status ailment for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "dot", "z": z, "k": "other", "v": 400, "n": int(zahl(m[2]))}]

    @regel(rf"^minion wound")
    def _(m):
        return []

    @regel(rf"^recovers {N}% health for the character on the opposing side with the lowest remaining hp")
    def _(m):
        return []

    # ================= Erweiterung 4: Tänze/Listen, Mana je Zug … =================
    @regel(rf"^{Z} dances? (?:the |to )?[a-z' ]+ for {N} turns")
    def _(m):
        z = ziel(m[1])
        if not z:
            return None
        CTX["liste"] = {"z": z, "n": int(zahl(m[2]))}
        return []

    def _liste():
        return CTX.get("liste") or {"z": CTX.get("listeZiel", "c"), "n": 3}

    @regel(rf"^(-?{N})% ([a-z ]+?)(?: for {N} turns)?$")
    def _(m):
        k, el = stat(m[3])
        if not k:
            return None
        l = _liste()
        v = zahl(m[1]) / 100
        if k == "healin" and "decrease" in m[3].lower():
            v = -abs(v)
        return [{"a": "st", "z": l["z"], "k": k, "v": v, "n": int(zahl(m[4])) if m[4] else l["n"], "nd": 1}]

    @regel(rf"^dealt damage is increased by \+?{N}%")
    def _(m):
        l = _liste()
        return [{"a": "st", "z": l["z"], "k": "atk", "v": zahl(m[1]) / 100, "n": l["n"], "nd": 1}]

    @regel(rf"^received damage is reduced by -?{N}%")
    def _(m):
        l = _liste()
        return [{"a": "st", "z": l["z"], "k": "dmgin", "v": -zahl(m[1]) / 100, "n": l["n"], "nd": 1}]

    @regel(rf"^when the dance ends, the dancer suffers {N} damage")
    def _(m):
        l = _liste()
        return [{"a": "pdmgf", "z": l["z"], "v": zahl(m[1]), "spaet": l["n"], "eigen": 1}]

    @regel(rf"^boosts (?:the )?{Z}'? health by {N}")
    def _(m):
        z = ziel(re.sub(r"'s$", "", m[1]))
        return z and [{"a": "boost", "z": z, "v": zahl(m[2])}]

    @regel(rf"^{Z} gets? {N}% increase for (?:any|all) healing received for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "healin", "v": zahl(m[2]) / 100, "n": int(zahl(m[3]))}]

    @regel(rf"^{N}% increase for all healing received for {N} turns")
    def _(m):
        l = _liste()
        return [{"a": "st", "z": l["z"], "k": "healin", "v": zahl(m[1]) / 100, "n": int(zahl(m[2]))}]

    @regel(rf"^damage dealt by the caster is increased by \+?{N}% ?, and damage received by them is decreased by -?{N}%")
    def _(m):
        return [{"a": "st", "z": "c", "k": "atk", "v": zahl(m[1]) / 100, "n": 3},
                {"a": "st", "z": "c", "k": "dmgin", "v": -zahl(m[2]) / 100, "n": 3}]

    @regel(rf"^for the next {N} turns, {Z} receives? {N}% mana at the end of the turn")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "mtick", "z": z, "v": zahl(m[3]) / 100, "n": int(zahl(m[1]))}]

    @regel(rf"^deals {N} hits of {N}% damage randomly among the target and nearby enemies")
    def _(m):
        return [{"a": "dmg", "z": "tn", "v": zahl(m[1]) * zahl(m[2]) / 100 / 3}]

    @regel(rf"^deals additional {N}% damage to {N} random enemies")
    def _(m):
        return [{"a": "dmg", "z": "r" + str(int(zahl(m[2]))), "v": zahl(m[1]) / 100}]

    @regel(rf"^stack \+(\d+) ?: all damage {Z} receives? is increased by {N}%")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "stack", "z": z, "k": "dmgin", "v": zahl(m[3]) / 100, "max": 10, "x": int(m[1])}]

    @regel(rf"^the damage bypasses defensive buffs")
    def _(m):
        return [{"a": "flag", "k": "bypass"}]

    @regel(rf"^summons an? [a-z' ]*(mega )?minion for {Z}$")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "minion", "z": z, "v": 0.15, "atk": 0.15, "mega": 1 if m[1] else 0}]

    @regel(rf"^after {N} turns? the target and nearby enemies get paralyzed for {N} turns")
    def _(m):
        return [{"a": "silence", "z": "tn", "n": int(zahl(m[1])) + int(zahl(m[2]))}]

    @regel(rf"^reduces the duration of all allies' active status ailments by {N} turns?")
    def _(m):
        return [{"a": "lkurz", "z": "aa", "v": int(zahl(m[1]))}]

    @regel(rf"^casts full removal on the target")
    def _(m):
        return [{"a": "dispel", "z": "t"}]

    @regel(rf"^all enemies become provoked for {N} turns")
    def _(m):
        return [{"a": "st", "z": "ae", "k": "atk", "v": -0.1, "n": int(zahl(m[1]))}]

    @regel(rf"^deals strong damage against (fire|ice|nature|holy|dark) characters")
    def _(m):
        return [{"a": "dmgx", "el": ELEMENT[m[1].lower()], "v": 1.0}]

    @regel(rf"^the healing chains through all the allies")
    def _(m):
        return []

    @regel(rf"^recovers additional {N}% health for each status ailment [a-z ]+, up to {N}% health in total")
    def _(m):
        return [{"a": "heal", "z": CTX.get("heilZiel", "aa"), "v": zahl(m[2]) / 100 * 0.3}]

    @regel(rf"^the target shifts into [a-z ]*ghost form for {N} turns")
    def _(m):
        return [{"a": "silence", "z": "t", "n": int(zahl(m[1]))}, {"a": "st", "z": "t", "k": "dodge", "v": 0.9, "n": int(zahl(m[1]))}]

    @regel(rf"^while in [a-z ]+ form the target receives {N} damage each turn")
    def _(m):
        return [{"a": "dot", "z": "t", "k": "other", "v": zahl(m[1]) * 2, "n": 2}]

    @regel(rf"^if there is only one enemy, the mana reduction is doubled")
    def _(m):
        return []

    @regel(rf"^the caster goes into ambush")
    def _(m):
        return [{"a": "st", "z": "c", "k": "dodge", "v": 0.5, "n": 2}]

    # ================= Erweiterung 5 =================
    @regel(rf"^inflicts {N} insanity on {Z}")
    def _(m):
        z = ziel(m[2])
        return z and [{"a": "insan", "z": z, "v": zahl(m[1])}]

    @regel(rf"^{Z} gets? {N}% chance to dodge attacks and special skills for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "dodge", "v": zahl(m[2]) / 100, "n": int(zahl(m[3]))}]

    @regel(rf"^{Z} (?:are|is) immune to damage from status ailments(?: and negative stacks)? for {N} turns")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "st", "z": z, "k": "dotin", "v": -1.0, "n": int(zahl(m[2]))}]

    @regel(rf"^safely cleanses all status ailments from {Z}, and increases all allies' mana by {N}% for each cleansed ailment")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "cleanse", "z": z}, {"a": "mgain", "z": z, "v": zahl(m[2]) / 100}]

    @regel(rf"^if the target has fiends or mega fiends, deals {N}% damage to {N} random different enemies")
    def _(m):
        return []

    @regel(rf"^steals minions from the target")
    def _(m):
        return [{"a": "mdestroy", "z": "t", "steal": 1}]

    @regel(rf"^summons {N} [a-z' ]*minions? for each ally with {N}% hp and {N}% attack")
    def _(m):
        return [{"a": "minion", "z": "aa", "v": zahl(m[2]) / 100, "atk": zahl(m[3]) / 100, "mega": 0}]

    @regel(rf"^casts full removal on {Z}")
    def _(m):
        z = ziel(m[1])
        return z and [{"a": "dispel", "z": z}]

    @regel(rf"^gives cover to a random ally for {N} turns")
    def _(m):
        return []

    return P


MUSTER = muster_liste()
CTX = {}


def satz_parsen(s):
    t = s.strip()
    vorsatz = re.match(r"^at the start of (?:each|every) battle,\s*", t, re.I)
    if vorsatz:
        t = t[vorsatz.end():]
    t = re.sub(r"^(?:then|also|additionally),?\s*", "", t, flags=re.I)
    for versuch in (t, re.sub(r"^[A-Z][\w'’ -]{2,40}:\s*", "", t)):
        for rx, fn in MUSTER:
            m = rx.search(versuch)
            if m:
                r = fn(m)
                if r is not None:
                    return r
        if versuch == t and not re.match(r"^[A-Z][\w'’ -]{2,40}:\s*", t):
            break
    return None


UNWICHTIG = re.compile(
    r"^(the target gets -?\d+% [a-z ]+$|removes all dispellable buffs and growth effects when|the target cannot gain new buffs|"
    r"target with fear deals|if the target is defeated by the attack, then|the effect is -?\d+% against|(vibrant |icy |fiery )?fortune dance$|if any enemy has the|against [a-z]+ titans|"
    r"this effect can happen up to|if an [a-z ]+ is replaced|(fiery |icy |)fortune dances? stack|uproot safely removes|safe cleanse bypasses|when the ghost form expires|"
    r"this effect is undispellable|each hit from the [a-z ]+ dispels|friendly effects from ally|at the end of each turn, the slime fiend|"
    r"the provoked character deals|each time an afflicted enemy receives mana|all allies absorb \d+% of dealt|"
    r"\d+% (attack|defense|inherited health|health)$|special skill: |mindless heal$|fortune dance$|"
    r"source of (buffs|ailments): |whenever a marked target|nearby allies dance|deals \d+% damage to all enemies marked|"
    r"the target hit by the sanguine|if the astral orb is cleansed|safe removal bypasses|(growth|wither|other) effects?,? (are removed first|the latest is removed first)|"
    r"this can happen up to|this effect lasts until|the effect duration is reset|if a [a-z ]+ is replaced|"
    r"when this effect is triggered|if the effect is removed|growth boon|spike traps? explode|"
    r"the source of (buffs|ailments) will activate|all damage received by the caster is also dealt|"
    r"if the slime is not defeated|slime\b|special skill has a different effect|"
    r"the effect is (stronger|increased) (against|by)|any boosted health is reduced|dealt damage is increased by|"
    r"the [a-z ]+ fiend absorbs healing|harvest safely removes|devouring goo|sticky surface:|"
    r"stack$|titans and mythic titans|the mimic chest|status effects affecting|up to maximum|"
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
    teile = []
    for roh in lines:
        teile.extend(roh.split("\n"))
    for roh in teile:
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
                if x.get("a") in ("heal", "boost"):
                    CTX["heilZiel"] = x["z"]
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

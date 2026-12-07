"""Read Gold Forge's saved data (GoldForgeDB) from WoW's SavedVariables. Usage: readdb.py [log|skips]"""
import re, sys, collections
import glob
PATH = (glob.glob("C:/Program Files (x86)/World of Warcraft/_forever_/WTF/Account/*/SavedVariables/GoldForge.lua") or [""])[0]

class P:
    def __init__(s, t): s.s, s.i = t, 0
    def ws(s):
        while s.i < len(s.s):
            if s.s[s.i] in " \t\r\n,;": s.i += 1
            elif s.s.startswith("--", s.i):
                j = s.s.find("\n", s.i); s.i = len(s.s) if j < 0 else j
            else: break
    def val(s):
        s.ws(); c = s.s[s.i]
        if c == "{": return s.tab()
        if c == '"': return s.st()
        m = re.compile(r"-?\d+(\.\d+)?([eE][-+]?\d+)?").match(s.s, s.i)
        if m:
            s.i = m.end(); t = m.group(0)
            return float(t) if ("." in t or "e" in t.lower()) else int(t)
        for w, v in (("true", True), ("false", False), ("nil", None)):
            if s.s.startswith(w, s.i): s.i += len(w); return v
        raise ValueError(s.i)
    def st(s):
        s.i += 1; o = []
        while True:
            c = s.s[s.i]
            if c == chr(92): o.append(s.s[s.i + 1]); s.i += 2
            elif c == '"': s.i += 1; return "".join(o)
            else: o.append(c); s.i += 1
    def tab(s):
        s.i += 1; t, n = {}, 1
        while True:
            s.ws()
            if s.s[s.i] == "}": s.i += 1; return t
            if s.s[s.i] == "[":
                s.i += 1; k = s.val(); s.ws(); s.i += 1; s.ws(); s.i += 1; t[k] = s.val()
            else:
                t[n] = s.val(); n += 1

def load():
    t = open(PATH, encoding="utf-8").read()
    p = P(t); p.i = re.search(r"GoldForgeDB\s*=\s*", t).end()
    return p.val()

if __name__ == "__main__":
    db = load()
    log = [db["log"][k] for k in sorted(db["log"])]
    if sys.argv[1:] == ["skips"]:
        c = collections.Counter()
        for l in log:
            m = re.match(r"\S+ skip (.+?): (.+)$", l)
            if m:
                r = re.sub(r"\d+", "N", m.group(2)); c[r] += 1
        for r, n in c.most_common(): print(f"{n:4d}  {r}")
        print("deals logged:", sum(1 for l in log if " deal " in l))
        for l in log:
            if "sniper start" in l or "browse:" in l: print("  ", l)
    else:
        print("\n".join(log[-60:]))
    for k in ("sniper", "items", "vendor"):
        print(k, {kk: v for kk, v in db.get(k, {}).items() if not isinstance(v, dict)})

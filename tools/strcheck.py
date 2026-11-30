# Strict Lua string check for the Gold Forge addon. Catches what luaparser lets through:
#  - a raw line break inside a "..." or '...' string (WoW refuses to load the whole file)
#  - an unknown backslash escape like \I (WoW's Lua 5.1 silently drops the backslash, e.g. broken icon paths)
import glob, sys

BS = chr(92)
PATTERN = sys.argv[1] if len(sys.argv) > 1 else "D:/Programs and code/wow-flip-finder/addon/GoldForge/*.lua"
VALID = set("abfnrtv\"'0123456789\n") | {BS}
bad = 0
for p in sorted(glob.glob(PATTERN)):
    s = open(p, encoding="utf-8").read()
    name = p.replace(BS, "/").split("/")[-1]
    i, line, n = 0, 1, len(s)
    while i < n:
        c = s[i]
        if c == "\n":
            line += 1; i += 1; continue
        if s.startswith("--", i):
            if s.startswith("--[[", i) or s.startswith("--[==[", i):
                close = "]]" if s.startswith("--[[", i) else "]==]"
                j = s.find(close, i); line += s.count("\n", i, j); i = j + len(close); continue
            j = s.find("\n", i); i = n if j < 0 else j; continue
        if s.startswith("[[", i) or s.startswith("[=[", i):
            close = "]]" if s.startswith("[[", i) else "]=]"
            j = s.find(close, i); line += s.count("\n", i, j); i = j + len(close); continue
        if c in "\"'":
            q, start = c, line
            i += 1
            while i < n and s[i] != q:
                if s[i] == BS:
                    nxt = s[i + 1] if i + 1 < n else ""
                    if nxt not in VALID:
                        print("UNKNOWN ESCAPE \\%s in %s line %d" % (nxt, name, line)); bad += 1
                    if nxt == "\n": line += 1
                    i += 2; continue
                if s[i] == "\n":
                    print("RAW LINE BREAK IN STRING %s line %d" % (name, start)); bad += 1; line += 1
                    break
                i += 1
            i += 1; continue
        i += 1
print("string problems:", bad)

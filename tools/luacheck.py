import glob, re, sys
from luaparser import ast

base = "D:/Programs and code/wow-flip-finder/addon/GoldForge/"
bad = 0
for p in sorted(glob.glob(base + "*.lua")):
    src = open(p, encoding="utf-8").read()
    try:
        ast.parse(src)
    except Exception as e:
        bad += 1
        print("SYNTAX", p, str(e)[:300])
    # use-before-declare: a file-level `local function name` used on an earlier line
    lines = src.split("\n")
    for i, line in enumerate(lines):
        m = re.match(r"local function (\w+)", line)
        if not m:
            continue
        name = m.group(1)
        for j in range(i):
            l = re.sub(r"--.*", "", lines[j])
            if re.search(r"(?<![\w.:])" + name + r"\s*\(", l) and not re.match(r"\s*local function", l):
                bad += 1
                print("USE-BEFORE-DECLARE", p.split("/")[-1], name, "line", j + 1, "declared", i + 1)
                break
    # the same for file-level variables: `local name = ...` at the start of a line, used on an earlier line
    for i, line in enumerate(lines):
        m = re.match(r"local ([\w, ]+?)\s*=", line)
        if not m or line.startswith("local function"):
            continue
        for name in [n.strip() for n in m.group(1).split(",")]:
            for j in range(i):
                l = re.sub(r"--.*", "", lines[j])
                l = re.sub(r'"[^"]*"', '""', l)
                if re.search(r"(?<![\w.:])" + re.escape(name) + r"(?![\w])", l) and not re.match(r"\s*local\b", l) \
                        and not re.search(r"local[^=]*\b" + re.escape(name) + r"\b", l):
                    bad += 1
                    print("VAR-BEFORE-DECLARE", p.split("/")[-1], name, "line", j + 1, "declared", i + 1)
                    break
print("problems:", bad)

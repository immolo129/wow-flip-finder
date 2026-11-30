# Add drop chances (user's research: metabot.gg / Wowhead, Classic data reused by Forever sites) to farms.
# Each farm is found by its id and only its drops/mobs/notes are changed, using balanced-brace matching.
BASE = "D:/Programs and code/wow-flip-finder/addon/GoldForge/"


def entry_span(t, fid):
    key = 'id = "%s"' % fid
    i = t.index(key)
    start = t.rindex("{", 0, i)
    depth, j = 0, start
    while True:
        c = t[j]
        if c == "{": depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0: return start, j + 1
        elif c == '"':
            j = t.index('"', j + 1)
        j += 1


def field_span(e, name):
    k = e.find(name + " = ")
    if k < 0: return None
    p = k + len(name) + 3
    if e[p] == "{":
        depth, j = 0, p
        while True:
            if e[j] == "{": depth += 1
            elif e[j] == "}":
                depth -= 1
                if depth == 0: return k, j + 1
            elif e[j] == '"': j = e.index('"', j + 1)
            j += 1
    if e[p] == '"':
        return k, e.index('"', p + 1) + 1
    raise ValueError(name)


def set_field(t, fid, name, value):
    s, e = entry_span(t, fid)
    ent = t[s:e]
    sp = field_span(ent, name)
    if sp:
        ent = ent[:sp[0]] + name + " = " + value + ent[sp[1]:]
    else:
        c = ent.index("cat = ")
        ent = ent[:c] + name + " = " + value + ", " + ent[c:]
    return t[:s] + ent + t[e:]


def add_note(t, fid, extra):
    s, e = entry_span(t, fid)
    ent = t[s:e]
    sp = field_span(ent, "notes")
    if sp:
        old = ent[sp[0]:sp[1]]
        ent = ent[:sp[1] - 1] + " " + extra + '"' + ent[sp[1]:]
    else:
        ent = ent[:-1].rstrip() + ',\n    notes = "' + extra + '" }'
    return t[:s] + ent + t[e:]



"""Gold Forge's own data for the website's "My gold" page.

Reads the addon's SavedVariables file (WTF/Account/*/SavedVariables/GoldForge.lua, written by the game
at logout or /reload) and boils it down to what the page shows: gold over time, earnings, profit per
item, recent purchases and sales, bags and bank. Used by sync-addon.bat (encrypts it and uploads it for
the GitHub site), by app.py (serves it live on the local site) and by cloud.py (copies the uploaded file).
"""
import glob
import json
import os
import re
import time
from datetime import date, datetime, timedelta

WOW = r"C:/Program Files (x86)/World of Warcraft/_forever_"
PUBLISHED = os.path.join(os.path.dirname(os.path.abspath(__file__)), "published", "addon.json")
DAY = 86400


def saved_file():
    """The newest GoldForge.lua of any account on this PC, or None."""
    files = glob.glob(os.path.join(WOW, "WTF", "Account", "*", "SavedVariables", "GoldForge.lua"))
    return max(files, key=os.path.getmtime) if files else None


# ---------- reading the Lua file ----------
class _Lua:
    """A small reader for the tables WoW writes to SavedVariables: strings, numbers, booleans, nil and
    nested tables with ["key"] = value, [number] = value and plain list entries."""
    _num = re.compile(r"-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?|-?inf|nan")

    def __init__(self, text):
        self.s, self.i = text, 0

    def ws(self):
        s, i = self.s, self.i
        while i < len(s):
            if s[i] in " \t\r\n,;":
                i += 1
            elif s.startswith("--", i):
                j = s.find("\n", i)
                i = len(s) if j < 0 else j + 1
            else:
                break
        self.i = i

    def value(self):
        self.ws()
        s, i = self.s, self.i
        c = s[i]
        if c == "{":
            return self.table()
        if c == '"':
            return self.string()
        if s.startswith("true", i):
            self.i += 4
            return True
        if s.startswith("false", i):
            self.i += 5
            return False
        if s.startswith("nil", i):
            self.i += 3
            return None
        m = self._num.match(s, i)
        if not m:
            raise ValueError("can't read the saved data at character %d" % i)
        self.i = m.end()
        t = m.group(0)
        return float(t) if any(ch in t for ch in ".eEn") else int(t)

    def string(self):
        s, i, out = self.s, self.i + 1, []
        esc = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\", "'": "'", "\n": "\n"}
        while s[i] != '"':
            if s[i] == "\\":
                n = s[i + 1]
                if n.isdigit():
                    j = i + 1
                    while j < i + 4 and s[j].isdigit():
                        j += 1
                    out.append(chr(int(s[i + 1:j])))
                    i = j
                    continue
                out.append(esc.get(n, n))
                i += 2
            else:
                out.append(s[i])
                i += 1
        self.i = i + 1
        return "".join(out)

    def table(self):
        self.i += 1
        d, arr = {}, []
        while True:
            self.ws()
            if self.s[self.i] == "}":
                self.i += 1
                break
            if self.s[self.i] == "[":
                self.i += 1
                key = self.value()
                self.ws()
                self.i += 1          # ]
                self.ws()
                self.i += 1          # =
                d[key] = self.value()
            else:
                arr.append(self.value())
        if arr and not d:
            return arr
        for n, v in enumerate(arr, 1):
            d[n] = v
        return d


def read_saved(path):
    """-> the GoldForgeDB table as Python dicts and lists."""
    text = open(path, encoding="utf-8", errors="replace").read()
    m = re.search(r"GoldForgeDB\s*=", text)
    if not m:
        raise ValueError("no Gold Forge data in " + path)
    r = _Lua(text)
    r.i = m.end()
    return r.value()


# ---------- the summary ----------
def _list(v):
    """Lua arrays arrive as lists, or as dicts with number keys when they had holes."""
    if isinstance(v, list):
        return v
    if isinstance(v, dict):
        return [v[k] for k in sorted(k for k in v if isinstance(k, int))]
    return []


def _day(t):
    return datetime.fromtimestamp(t).strftime("%Y-%m-%d")


def summary(db, now=None):
    """What the My gold page shows, from the GoldForgeDB table."""
    now = now or int(time.time())
    dash = db.get("dash") or {}
    gold = dash.get("gold") or {}
    inv = dash.get("inv") or {}
    led = db.get("ledger") or {}
    buys, sales, expired = _list(led.get("buys")), _list(led.get("sales")), _list(led.get("expired"))

    # characters and gold over time (a character's last known amount carries over, like the addon's Dashboard)
    chars = []
    for name, c in gold.items():
        if isinstance(c, dict):
            i = inv.get(name) or {}
            chars.append({"name": name, "gold": int(c.get("now") or 0), "at": int(c.get("at") or 0),
                          "bags": int(i.get("bags") or 0), "bank": int(i.get("bank") or 0), "bankAt": int(i.get("bankAt") or 0)})
    chars.sort(key=lambda c: -c["gold"])
    today = date.fromtimestamp(now)
    days = []
    for back in range(89, -1, -1):
        d = (today - timedelta(days=back)).isoformat()
        total, any_ = 0, False
        for c in gold.values():
            known = [k for k in (c.get("days") or {}) if isinstance(k, str) and k <= d] if isinstance(c, dict) else []
            if known:
                total += int(c["days"][max(known)])
                any_ = True
        days.append([d, total if any_ else None])

    def change_since(d):
        ch, any_ = 0, False
        for c in gold.values():
            if not isinstance(c, dict):
                continue
            known = [k for k in (c.get("days") or {}) if isinstance(k, str) and k <= d]
            if known:
                ch += int(c.get("now") or 0) - int(c["days"][max(known)])
                any_ = True
        return ch if any_ else None
    week = change_since((today - timedelta(days=7)).isoformat())

    # earnings per day (last 90 days) and totals
    per = {d: [0, 0] for d, _ in days}
    for b in buys:
        k = _day(b.get("t") or 0)
        if k in per:
            per[k][1] += int(b.get("cost") or 0)
    for s in sales:
        k = _day(s.get("t") or 0)
        if k in per:
            per[k][0] += int(s.get("money") or 0)
    earn_days = [[d, per[d][0], per[d][1]] for d, _ in days]

    def totals(n):
        since = now - n * DAY
        e = sum(int(s.get("money") or 0) for s in sales if (s.get("t") or 0) >= since)
        sp = sum(int(b.get("cost") or 0) for b in buys if (b.get("t") or 0) >= since)
        return {"earned": e, "spent": sp, "profit": e - sp,
                "sales": sum(1 for s in sales if (s.get("t") or 0) >= since)}

    # profit per item, all time (sales are matched to purchases by name, as in the addon)
    by = {}
    for b in buys:
        e = by.setdefault(b.get("name") or "?", {"name": b.get("name") or "?", "id": b.get("itemID"), "bought": 0, "cost": 0,
                                                  "sold": 0, "earned": 0, "expired": 0})
        e["bought"] += int(b.get("qty") or 0)
        e["cost"] += int(b.get("cost") or 0)
    for s in sales:
        e = by.get(s.get("name"))
        if e:
            e["sold"] += int(s.get("qty") or 1)
            e["earned"] += int(s.get("money") or 0)
    for x in expired:
        e = by.get(x.get("name"))
        if e:
            e["expired"] += 1
    items = []
    for e in by.values():
        avg = e["cost"] / e["bought"] if e["bought"] else 0
        cos = avg * e["sold"]
        e["avg"] = round(avg)
        e["profit"] = round(e["earned"] - cos)
        e["roi"] = round((e["earned"] - cos) / cos, 3) if cos > 0 else None
        items.append(e)
    items.sort(key=lambda e: (e["sold"] == 0, -e["profit"]))

    # recent activity
    recent = [{"t": b.get("t"), "kind": "buy", "name": b.get("name"), "qty": b.get("qty"), "amount": -int(b.get("cost") or 0)} for b in buys]
    recent += [{"t": s.get("t"), "kind": "sale", "name": s.get("name"), "qty": s.get("qty"), "amount": int(s.get("money") or 0)} for s in sales]
    recent.sort(key=lambda r: -(r["t"] or 0))

    # your sell-through: auctions that sold against ones that expired, per item
    st = {}
    for s in sales:
        st.setdefault(s.get("name"), [0, 0])[0] += 1
    for x in expired:
        st.setdefault(x.get("name"), [0, 0])[1] += 1

    # the most valuable things in bags and bank, over all characters
    top = {}
    for i in inv.values():
        if isinstance(i, dict):
            for src in ("bagItems", "bankItems"):
                for iid, v in (i.get(src) or {}).items():
                    if isinstance(iid, int):
                        top[iid] = top.get(iid, 0) + int(v or 0)
    top = sorted(top.items(), key=lambda kv: -kv[1])[:15]

    # a sample of the prices your scans saw on each auction house (Gold Forge's Cross-faction data), so the
    # website can tell which of the region's server groups is yours
    seen = {}
    for fac, prices in (db.get("houses") or {}).items():
        if isinstance(prices, dict):
            rows = [[iid, int(e[1]), int(e[0])] for iid, e in prices.items()
                    if isinstance(iid, int) and isinstance(e, list) and len(e) >= 2 and e[1]]
            rows.sort(key=lambda r: -r[2])
            seen[fac] = rows[:3000]

    return {
        "generated": now, "version": 1,
        "house_prices": seen,
        "characters": chars,
        "gold": sum(c["gold"] for c in chars),
        "week_change": week,
        "gold_days": days,
        "earn_days": earn_days,
        "totals": {"7": totals(7), "30": totals(30), "all": totals(100000)},
        "items": items[:80],
        "recent": recent[:40],
        "sellthrough": {k: v for k, v in st.items() if k and sum(v) >= 3},
        "top": [[iid, v] for iid, v in top],
        "counts": {"buys": len(buys), "sales": len(sales), "expired": len(expired)},
    }


def build(path=None):
    """-> the summary of the newest saved file (path to override), or None when there's none."""
    path = path or saved_file()
    if not path:
        return None
    s = summary(read_saved(path))
    s["saved_at"] = int(os.path.getmtime(path))
    return s


if __name__ == "__main__":
    s = build()
    print(json.dumps({k: s[k] for k in ("gold", "week_change", "totals", "counts")} if s else None, indent=1))

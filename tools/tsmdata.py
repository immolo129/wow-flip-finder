"""Decode TSM AppHelper's AppData.lua (base-36 values) and rank items by demand. Read-only.
Usage: tsmdata.py [N]   -> top N items by gold traded per day in the region, with trend signals."""
import re, sys
PATH = "C:/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/TradeSkillMaster_AppHelper/AppData.lua"

def b36(s):
    return int(s, 36) if s and s != "0" else 0

def blocks():
    t = open(PATH, encoding="utf-8").read()
    out = {}
    for m in re.finditer(r'LoadData\("([A-Z_]+)","([^"]+)",\[\[return \{downloadTime=(\d+),fields=\{([^}]*)\},data=\{(.*?)\}\}\]\]', t, re.S):
        name, realm, ts, fields, data = m.groups()
        fields = [f.strip('"') for f in fields.split(",")]
        rows = {}
        for r in re.finditer(r"\{([^{}]*)\}", data):
            parts = r.group(1).split(",")
            key = parts[0]
            if not key.isdigit():   # item strings with bonus ids etc: skip variants
                continue
            rows[int(key)] = {f: b36(v) for f, v in zip(fields[1:], parts[1:])}
        out[name] = rows
    return out

def table(n=40):
    b = blocks()
    sale, rhist, rstat = b.get("AUCTIONDB_REGION_SALE", {}), b.get("AUCTIONDB_REGION_HISTORICAL", {}), b.get("AUCTIONDB_REGION_STAT", {})
    chist = b.get("AUCTIONDB_COMMODITY_HISTORICAL", {})
    realm = b.get("AUCTIONDB_NON_COMMODITY_DATA", {})
    items = []
    for iid, s in sale.items():
        price, spd, pct = s.get("regionSale", 0), s.get("regionSoldPerDay", 0) / 1000, s.get("regionSalePercent", 0) / 1000
        if price <= 0 or spd <= 0: continue
        hist = (rhist.get(iid) or {}).get("regionHistorical") or (chist.get(iid) or {}).get("historical")
        mkt = (rstat.get(iid) or {}).get("regionMarketValue")
        items.append(dict(id=iid, price=price, spd=spd, pct=pct, vol=price * spd, hist=hist, mkt=mkt,
                          trend=(mkt / hist - 1) if (mkt and hist) else None, realm=realm.get(iid)))
    items.sort(key=lambda x: -x["vol"])
    return items[:n], items

def g(c): return f"{c/10000:.2f}g"

if __name__ == "__main__":
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 40
    top, allitems = table(n)
    print(f"{len(allitems)} items with region sales. Top {n} by gold traded per day (region):")
    print("   id    sale price   sold/day  sell%   gold/day   market vs 60d")
    for x in top:
        tr = f"{x['trend']*100:+.0f}%" if x["trend"] is not None else "-"
        print(f"{x['id']:>6}  {g(x['price']):>10}  {x['spd']:>8.0f}  {x['pct']*100:4.0f}%  {x['vol']/10000:>8.0f}g   {tr}")

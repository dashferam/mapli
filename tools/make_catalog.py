#!/usr/bin/env python3
"""Add presets to the table, run `python3 tools/make_catalog.py`, then git push.
Params: fade, zoom (positive only, export ignores negative), x, y, rot, shake, flash, dur(ms)."""
import hashlib, json, pathlib

NEW = [  # id, name, category, type, params
 ("fade_out","Fade Out","Basic","out",{"fade":1}),
 ("slide_left","From Left","Basic","in",{"x":-1,"dur":400}),
 ("slide_right","From Right","Basic","in",{"x":1,"dur":400}),
 ("slide_up","Rise Up","Basic","in",{"y":1,"dur":400}),
 ("slide_down","Drop Down","Basic","in",{"y":-1,"dur":400}),
 ("exit_left","Exit Left","Basic","out",{"x":-1,"dur":400}),
 ("exit_right","Exit Right","Basic","out",{"x":1,"dur":400}),
 ("zoom_exit","Zoom Away","Basic","out",{"zoom":0.6,"fade":1,"dur":400}),
 ("spin_in","Spin In","Basic","in",{"rot":3.1,"zoom":0.3,"dur":600}),
 ("spin_out","Spin Out","Basic","out",{"rot":-3.1,"dur":600}),
 ("tilt_combo","Tilt","Basic","combo",{"rot":0.25,"zoom":0.2}),
 ("snap_zoom","Snap Zoom","Trading","in",{"zoom":1,"dur":200}),
 ("chart_rise","Chart Rise","Trading","in",{"y":0.5,"fade":1,"dur":450}),
 ("pump_combo","Pump","Trading","combo",{"zoom":0.35,"dur":250}),
 ("glitch_in","Glitch In","Glitch","in",{"shake":0.1,"flash":0.3,"dur":300}),
 ("glitch_out","Glitch Out","Glitch","out",{"shake":0.1,"flash":0.3,"dur":300}),
 ("glitch_jump","Glitch Jump","Glitch","combo",{"shake":0.08,"x":0.05,"zoom":0.15,"dur":200}),
 ("white_in","White In","Light","in",{"flash":0.8,"dur":400}),
 ("white_out","White Out","Light","out",{"flash":0.8,"dur":400}),
 ("dip_black","Dip Black","Light","in",{"flash":-0.8,"dur":500}),
 ("quake","Quake","Vibration","combo",{"shake":0.1,"zoom":0.1,"dur":600}),
 ("buzz_out","Buzz Out","Vibration","out",{"shake":0.05,"dur":500}),
]

root = pathlib.Path(__file__).resolve().parent.parent / "backend"
cat = json.loads((root / "catalog.json").read_text())
items = {e["id"]: e for e in cat["animations"]}
for id_, name, group, kind, params in NEW:
    data = json.dumps(params).encode()
    old = items.get(id_, {})
    sha = hashlib.sha256(data).hexdigest()
    ver = old.get("version", 1) + (1 if old and old["sha256"] != sha else 0)
    (root / "packages" / f"{id_}.json").write_bytes(data)
    items[id_] = dict(id=id_, name=name, category=group, type=kind, version=ver, engine=1,
                      url=f"packages/{id_}.json", size=len(data), sha256=sha)
for e in items.values():
    e.update(source="Mapli original preset", license="CC0-1.0")
    data = (root / e["url"]).read_bytes()
    assert len(data) == e["size"] and hashlib.sha256(data).hexdigest() == e["sha256"], e["id"]
(root / "catalog.json").write_text(json.dumps({"animations": list(items.values())}, indent=1))
print(len(items), "animations OK")

Static API: host this folder on any HTTPS host (e.g. GitHub Pages).
GitHub repo variable ANIM_API = full URL of catalog.json.
New animation: add packages/<id>.json and a catalog entry with size (bytes) and sha256sum; raise version on changes.
Params: fade, zoom, x, y, rot, shake, flash, dur (ms). Optional catalog field: thumb (image URL).

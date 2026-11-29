#!/bin/zsh
# Controlla che ogni testo localizzabile del codice abbia la traduzione inglese
# e che i segnaposto (%@, %lld) coincidano. Uso: ./scripts/check-localization.sh
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
touch Sources/MacSciriat/**/*.swift
swift build -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$OUT" >/dev/null

python3 -I - "$OUT" Resources/en.lproj/Localizable.strings <<'PY'
import glob, json, re, subprocess, sys
out, strings = sys.argv[1], sys.argv[2]
keys = set()
for f in glob.glob(out + "/*.stringsdata"):
    for entries in json.load(open(f)).get("tables", {}).values():
        keys.update(e["key"] for e in entries if e["key"])
en = json.loads(subprocess.run(["plutil", "-convert", "json", "-o", "-", strings],
                               capture_output=True, check=True).stdout)
spec = re.compile(r"%(?:lld|@)")
missing = sorted(keys - en.keys())
unused = sorted(en.keys() - keys)
mismatch = sorted(k for k in keys & en.keys() if spec.findall(k) != spec.findall(en[k]))
for title, items in [("Senza traduzione", missing), ("Segnaposto diversi", mismatch), ("Traduzioni non più usate", unused)]:
    if items:
        print(f"{title} ({len(items)}):")
        for k in items: print("  ", json.dumps(k, ensure_ascii=False))
print(f"{len(keys)} testi, {len(missing)} senza traduzione.")
sys.exit(1 if missing or mismatch else 0)
PY

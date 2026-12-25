"""Fails if the app uses an SF Symbol that is unknown or newer than iOS 17. A missing symbol
renders as blank space without any compile error. macOS only (reads the system's symbol table)."""
import pathlib, plistlib, re, sys

table = plistlib.loads(pathlib.Path(
    "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist").read_bytes())
text = "\n".join(p.read_text() for p in pathlib.Path("App/Sources").glob("*.swift"))
used = set(re.findall(r'(?:systemImage: |systemName: |symbol\(|symbol: |highlight\(|tile\(|page\(|point\(|asleep: [^\n"]*)"([a-z0-9.]+)"', text))
used |= set(re.findall(r'"([a-z0-9]+(?:\.[a-z0-9]+)+)"', text)) - {"places.recent", "places.favourite", "route.txt", "trips.record", "parking.save", "trips.json", "garage.json", "current.json", "legal.accepted", "look.appearance", "rides.period"}
bad = []
for name in sorted(used):
    year = table["symbols"].get(name)
    ios = table["year_to_release"].get(year, {}).get("iOS") if year else None
    if ios is None or float(ios) > 17.0:
        bad.append(f"{name}: {'unknown' if ios is None else 'needs iOS ' + ios}")
print(f"checked {len(used)} symbols:", ", ".join(sorted(used)))
sys.exit("\n".join(bad) if bad else 0)

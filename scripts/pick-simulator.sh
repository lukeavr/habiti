#!/bin/bash
# Prints the UDID of an available iPhone (or, with the argument iPad, iPad) simulator on the newest installed iOS runtime.
# Used by the Test workflow, because simulator names change with each Xcode release.
set -euo pipefail

xcrun simctl list devices available --json | python3 -c '
import json, re, sys
kind = sys.argv[1]
devices = json.load(sys.stdin)["devices"]
def version(runtime):
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    return tuple(int(part) for part in match.groups()) if match else None
candidates = []
for runtime, entries in devices.items():
    v = version(runtime)
    if v is None:
        continue
    for device in entries:
        if device.get("isAvailable") and device["name"].startswith(kind):
            # Prefer the newest runtime, then a standard model such as "iPhone 18" (not Pro, Plus,
            # Air, or a foldable, whose screen shape differs from most phones).
            # For iPad, the 11-inch size, which is the most common.
            plain = re.fullmatch(r"iPhone \d+|iPad Air 11-inch.*", device["name"]) is not None
            candidates.append((v, plain, device["name"], device["udid"]))
if not candidates:
    sys.exit(f"No {kind} simulator found")
candidates.sort(key=lambda c: (c[0], c[1]))
best = candidates[-1]
print(f"Using {best[2]} (iOS {best[0][0]}.{best[0][1]})", file=sys.stderr)
print(best[3])
' "${1:-iPhone}"

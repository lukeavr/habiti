#!/usr/bin/env python3
"""Prints the reason and the crashed thread of an Apple crash report (.ips), for the Test log."""
import json
import sys

with open(sys.argv[1], encoding="utf-8") as file:
    # The first line is a short header, and the rest is the report.
    file.readline()
    report = json.load(file)

print("Exception:", report.get("exception"), report.get("termination", {}).get("indicator"))
print("Message:", report.get("asi"))
images = report.get("usedImages", [])
for thread in report.get("threads", []):
    if not thread.get("triggered"):
        continue
    for frame in thread.get("frames", [])[:30]:
        image = images[frame["imageIndex"]].get("name", "?") if frame.get("imageIndex", -1) < len(images) else "?"
        place = f"{frame['sourceFile']}:{frame.get('sourceLine')}" if "sourceFile" in frame else ""
        print(f"  {image}  {frame.get('symbol', '?')}  {place}")

#!/usr/bin/env python3
"""Looks for white at the edges of the screen in a film of the simulator (BG-08, M4-41).

    find_white_edges.py FILM [FOLDER]

The sample wallpaper is never brighter than about 225 of 255 at the left and right edges. It prints each
stretch of the film where an edge is brighter than that, and saves one frame of it in FOLDER. Needs ffmpeg.

Film M4aPolishTests/testShortDate as well, which has a plain white background: a film in which nothing is
found shows nothing, because the script may not recognise white. The app's launch screen is white too.
"""
import subprocess
import sys

WIDTH, HEIGHT = 200, 432
RATE = 60
# This much of an edge has to be white, in one piece.
SHARE = 0.15
# A film's white can be a little under 255.
WHITE = 238


def frames(film):
    process = subprocess.Popen(
        ["ffmpeg", "-v", "error", "-i", film, "-vf", f"fps={RATE},scale={WIDTH}:{HEIGHT}:flags=neighbor",
         "-f", "rawvideo", "-pix_fmt", "gray", "-"], stdout=subprocess.PIPE)
    size = WIDTH * HEIGHT
    while len(frame := process.stdout.read(size)) == size:
        yield frame


def longest_white(frame, column):
    longest = run = 0
    for value in frame[column::WIDTH]:
        run = run + 1 if value >= WHITE else 0
        longest = max(longest, run)
    return longest


def main():
    film, folder = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "."
    stretches, count, brightest = [], 0, 0
    for index, frame in enumerate(frames(film)):
        count += 1
        brightest = max(brightest, max(frame[1::WIDTH]), max(frame[WIDTH - 2::WIDTH]))
        # The outermost pixels are left out: a film's edges can be blurred.
        if max(longest_white(frame, column) for column in (1, WIDTH - 2)) < HEIGHT * SHARE:
            continue
        if stretches and index - stretches[-1][1] <= 2:
            stretches[-1][1] = index
        else:
            stretches.append([index, index])
    print(f"WHITE-EDGES {len(stretches)} stretches in {count} frames ({count / RATE:.1f} s), brightest edge {brightest} of 255")
    if not stretches:
        print("WHITE-EDGES No white at all, so this film proves nothing: include testShortDate")
    for number, (first, last) in enumerate(stretches):
        print(f"WHITE-EDGES {first / RATE:.2f} s to {(last + 1) / RATE:.2f} s")
        middle = (first + last) / 2 / RATE
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", f"{middle:.3f}", "-i", film, "-frames:v", "1",
                        f"{folder}/white-edges-{number:02}.png"], check=False)


if __name__ == "__main__":
    main()

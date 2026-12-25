"""Checks that the App Store texts in listing.md fit Apple's limits."""
import pathlib, re, sys

text = (pathlib.Path(__file__).parent / "listing.md").read_text(encoding="utf-8")
bad = False
for name, body in re.findall(r"\*\*(\w[^*]*)\*\* \(до \d+\)\n\n((?:    .*\n|\n)+)", text):
    limit = int(re.search(rf"\*\*{name}\*\* \(до (\d+)\)", text)[1])
    value = "\n".join(line[4:] for line in body.rstrip().split("\n"))
    print(f"{name}: {len(value)} / {limit}")
    bad |= len(value) > limit
sys.exit(bad)

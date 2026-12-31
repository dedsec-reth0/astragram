#!/usr/bin/env python3
"""Writes ui/licenses.txt, the licenses of the libraries inside the program, from the crates cargo downloaded.
Run after a change of Cargo.lock: cargo fetch --locked && python3 licenses.py"""

import json
import pathlib
import subprocess

TARGETS = ["x86_64-pc-windows-msvc", "aarch64-apple-darwin", "x86_64-apple-darwin"]
HERE = pathlib.Path(__file__).parent


def cargo(*args):
    return subprocess.run(["cargo", *args, "--locked", "--offline"], cwd=HERE, check=True, capture_output=True, text=True).stdout


used = set()
for target in TARGETS:
    for line in cargo("tree", "--target", target, "-e", "normal", "--prefix", "none", "-f", "{p}").splitlines():
        name, version = line.split()[:2]
        used.add((name, version.removeprefix("v")))

crates, texts, bare = [], {}, []
for p in json.loads(cargo("metadata", "--format-version", "1"))["packages"]:
    if (p["name"], p["version"]) not in used or p["name"] == "astragram-installer":
        continue
    title = f"{p['name']} {p['version']}"
    crates.append((title, p["license"] or "see its text", p["repository"] or f"https://crates.io/crates/{p['name']}"))
    folder = pathlib.Path(p["manifest_path"]).parent
    files = sorted(f for f in folder.iterdir() if f.is_file() and f.name.upper().startswith(("LICEN", "COPYING", "NOTICE", "COPYRIGHT", "UNLICENSE")))
    if not files:
        bare.append(title)
    for f in files:
        text = "\n".join(l.rstrip() for l in f.read_text(errors="replace").strip().splitlines())
        texts.setdefault(" ".join(text.split()), (text, []))[1].append(title)

out = ["AstraGram Installer contains these libraries. Their source code is at the addresses given.", ""]
out += [f"{t}\n    {l}\n    {r}" for t, l, r in sorted(crates)]
out += ["", "isideload is changed: the changes are in installer/vendor/isideload of the AstraGram repository."]
for text, titles in sorted(texts.values(), key=lambda x: (-len(x[1]), x[1])):
    out += ["", "=" * 60, ", ".join(sorted(set(titles))), "=" * 60, "", text]
(HERE / "ui/licenses.txt").write_text("\n".join(out) + "\n")
print(len(crates), "libraries,", len(texts), "texts; no license file in:", ", ".join(bare))

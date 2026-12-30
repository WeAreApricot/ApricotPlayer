#!/usr/bin/env python3
"""Writes the licences of the Rust libraries that are part of the iPhone app.

Run after Cargo.lock changes:  python3 -I ios/VaultBridge/third-party-notices.py
"""
import glob
import os
import re
import sys

here = os.path.dirname(os.path.abspath(__file__))
target = os.path.join(here, "../ApricotPlayer/System/About/ThirdPartyNotices.txt")
registry = os.path.expanduser("~/.cargo/registry/src/*/")

# Libraries for other systems, and tools that only run while the app is built.
unused = re.compile(
    r"^(windows.*|wasm.*|wasi.*|wit-bindgen.*|js-sys|bumpalo|android.*|linux-raw-sys|r-efi|hermit-abi|iana-time-zone-haiku|"
    r"cc|shlex|find-msvc-tools|autocfg|version_check|rustversion|syn|quote|proc-macro2|unicode-ident|synstructure|displaydoc|"
    r"futures-.*|pin-project-lite|slab|.*[-_]derive|.*-impl|apricot-.*)$"
)
# Where a library offers a choice, the first one found is used.
names = ["LICENSE-MIT", "LICENSE-MIT.md", "LICENSE-MIT.txt", "license-mit", "LICENSE", "LICENSE.txt", "LICENSE.md", "COPYING", "LICENSE-APACHE"]

lock = open(os.path.join(here, "Cargo.lock"), encoding="utf-8").read()
groups, missing = {}, []
for name, version in re.findall(r'name = "([^"]+)"\nversion = "([^"]+)"', lock):
    if unused.match(name):
        continue
    folders = glob.glob(f"{registry}{name}-{version}")
    found = next((path for folder in folders for path in (os.path.join(folder, n) for n in names) if os.path.isfile(path)), None)
    if not found:
        missing.append(f"{name} {version}")
        continue
    text = open(found, encoding="utf-8", errors="replace").read().strip()
    groups.setdefault(re.sub(r"\s+", " ", text), (text, []))[1].append(f"{name} {version}")

if missing:
    sys.exit("No licence file for: " + ", ".join(missing))
parts = ["ApricotPlayer for iPhone includes these Rust libraries. Where a library offers a choice of licences, the licence below is used."]
for text, libraries in sorted(groups.values(), key=lambda group: group[1][0]):
    parts.append("Libraries: " + ", ".join(libraries) + ".")
    parts.append(text)
with open(target, "w", encoding="utf-8") as file:
    file.write("\n\n".join(parts) + "\n")
print(f"{sum(len(group[1]) for group in groups.values())} libraries, {len(groups)} licence texts")

#!/usr/bin/env python3
"""Pull the injected scripts out of InjectedScripts.swift into probe/js/<name>.js."""
import os, re, textwrap
src = open("Sources/Podbay/InjectedScripts.swift", encoding="utf-8").read()
os.makedirs("probe/js", exist_ok=True)
for name, body in re.findall(r'static let (\w+) = #"""\n(.*?)\n\s*"""#', src, re.S):
    open(f"probe/js/{name}.js", "w").write(textwrap.dedent(body))
    print("extracted", name)

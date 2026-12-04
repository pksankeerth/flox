import pathlib

p = pathlib.Path(r"D:\flox\lib\iptv_screen.dart")
txt = p.read_text(encoding="utf-8")

target = (
    "            _FloxPreviewPlayerBar(channel: channel, onSelectExo: onOpenFullscreen)\n"
    "              ),\n"
)
replacement = (
    "            _FloxPreviewPlayerBar(channel: channel, onSelectExo: onOpenFullscreen),\n"
)

if target in txt:
    txt = txt.replace(target, replacement, 1)
    p.write_text(txt, encoding="utf-8")
    print("[OK] Removed stray '), ' after _FloxPreviewPlayerBar")
else:
    lines = txt.splitlines(keepends=True)
    for i, line in enumerate(lines):
        if "_FloxPreviewPlayerBar(channel: channel, onSelectExo: onOpenFullscreen)" in line:
            if i + 1 < len(lines) and lines[i + 1].strip() == "),":
                lines[i] = line.rstrip("\r\n") + ",\n"
                del lines[i + 1]
                p.write_text("".join(lines), encoding="utf-8")
                print(f"[OK] Removed stray '), ' at line {i + 2}")
                break

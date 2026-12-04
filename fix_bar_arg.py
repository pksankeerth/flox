import pathlib, re

p = pathlib.Path(r"D:\flox\lib\iptv_screen.dart")
s = p.read_text(encoding="utf-8")

# Remove any extra positional argument before named args in _FloxPreviewPlayerBar(...)
s_new, n = re.subn(
    r"_FloxPreviewPlayerBar\(\s*[^,)\n]+,\s*(channel:)",
    r"_FloxPreviewPlayerBar(\n              \1",
    s,
)
if n == 0:
    # Fallback: clean around line 5950 if formatted across lines
    lines = s.splitlines(keepends=True)
    for idx in range(max(0, 5940), min(len(lines), 5960)):
        if "_FloxPreviewPlayerBar(" in lines[idx]:
            # Check next few lines for a non-named positional arg before 'channel:'
            chunk = "".join(lines[idx : idx + 6])
            fixed_chunk, n2 = re.subn(
                r"_FloxPreviewPlayerBar\(\s*(?!channel:|onSelectExo:)[A-Za-z0-9_$.]+,\s*",
                "_FloxPreviewPlayerBar(\n              ",
                chunk,
            )
            if n2 > 0:
                lines[idx : idx + 6] = [fixed_chunk]
                s_new = "".join(lines)
                n = n2
                break

p.write_text(s_new, encoding="utf-8")
print(f"[OK] Fixed _FloxPreviewPlayerBar call (replacements={n})")

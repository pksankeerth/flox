import pathlib, re

p = pathlib.Path(r"D:\flox\lib\iptv_screen.dart")
s = p.read_text(encoding="utf-8")

# 1. Ensure _FloxPreviewPlayerBar only has its named arguments and ends cleanly with a comma
s = re.sub(
    r"_FloxPreviewPlayerBar\([\s\S]*?\)\s*,?",
    "_FloxPreviewPlayerBar(channel: channel, onSelectExo: onOpenFullscreen),",
    s,
    count=1,
)

# 2. Clean up any stray standalone ')' or double commas near line 6133
lines = s.splitlines(keepends=True)
start = max(0, 6125)
end = min(len(lines), 6140)
for idx in range(start, end):
    stripped = lines[idx].strip()
    if stripped in ("),", ");", ")"):
        # Check if previous line already closed or is a widget comma
        prev_stripped = lines[idx - 1].strip() if idx > 0 else ""
        if prev_stripped.endswith(",") or prev_stripped.endswith(");"):
            lines[idx] = ""

p.write_text("".join(lines), encoding="utf-8")
print("[OK] Cleaned _FloxPreviewPlayerBar and around line 6133")

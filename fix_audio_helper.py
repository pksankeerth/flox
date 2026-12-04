import pathlib

p = pathlib.Path(r"D:\flox\lib\player_screen.dart")
lines = p.read_text(encoding="utf-8").splitlines(keepends=True)

# Remove any existing _isWebUnsupportedAudio function block
cleaned = []
skip = False
brace_depth = 0
for line in lines:
    if not skip and "bool _isWebUnsupportedAudio(" in line:
        skip = True
        brace_depth = line.count("{") - line.count("}")
        continue
    if skip:
        brace_depth += line.count("{") - line.count("}")
        if brace_depth <= 0:
            skip = False
        continue
    cleaned.append(line)

# Locate _openAudioSubsPicker and find its closing brace
start_idx = next(
    (i for i, l in enumerate(cleaned) if "Future<void> _openAudioSubsPicker(" in l or "_openAudioSubsPicker(" in l and "async" in l),
    None,
)

helper_lines = [
    "\n",
    "  bool _isWebUnsupportedAudio(String? label) {\n",
    "    if (label == null) return false;\n",
    "    final l = label.toLowerCase();\n",
    "    return l.contains('ac-3') ||\n",
    "        l.contains('ac3') ||\n",
    "        l.contains('e-ac-3') ||\n",
    "        l.contains('eac3') ||\n",
    "        l.contains('dts') ||\n",
    "        l.contains('truehd') ||\n",
    "        l.contains('mlp');\n",
    "  }\n",
]

if start_idx is not None:
    depth = 0
    seen_open = False
    end_idx = start_idx
    for j in range(start_idx, len(cleaned)):
        depth += cleaned[j].count("{") - cleaned[j].count("}")
        if "{" in cleaned[j]:
            seen_open = True
        if seen_open and depth <= 0:
            end_idx = j
            break
    cleaned = cleaned[: end_idx + 1] + helper_lines + cleaned[end_idx + 1 :]
    p.write_text("".join(cleaned), encoding="utf-8")
    print(f"[OK] Placed _isWebUnsupportedAudio cleanly after line {end_idx + 1}")
else:
    p.write_text("".join(cleaned), encoding="utf-8")
    print("[WARN] Removed stray _isWebUnsupportedAudio, but _openAudioSubsPicker header was not matched")

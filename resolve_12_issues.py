import pathlib, re

# 1. Fix launchExternalPlayerUrl(...) in lib/iptv_screen.dart
iptv_path = pathlib.Path(r"D:\flox\lib\iptv_screen.dart")
iptv_txt = iptv_path.read_text(encoding="utf-8")

# Replace any launchExternalPlayerUrl(...) call or block in _FloxPreviewPlayerBarState
iptv_txt_new, n_iptv = re.subn(
    r"await flox_io\.launchExternalPlayerUrl\([\s\S]*?\);\s*(?:if \(mounted\) \{[\s\S]*?\}\s*)?",
    "if (kIsWeb && (mode == 'VLC' || mode == 'MPV')) {\n"
    "      flox_io.downloadWebM3uPlaylist(title, url);\n"
    "    }\n"
    "    if (mounted) {\n"
    "      ScaffoldMessenger.of(context).showSnackBar(\n"
    "        SnackBar(content: Text(kIsWeb ? '$mode: URL copied & .m3u ready' : '$mode: stream URL copied')),\n"
    "      );\n"
    "    }\n",
    iptv_txt,
)
if n_iptv == 0 and "launchExternalPlayerUrl" in iptv_txt:
    lines = iptv_txt.splitlines(keepends=True)
    for idx, line in enumerate(lines):
        if "launchExternalPlayerUrl" in line:
            start = max(0, idx - 1)
            end = min(len(lines), idx + 6)
            replacement = (
                "    if (kIsWeb && (mode == 'VLC' || mode == 'MPV')) {\n"
                "      flox_io.downloadWebM3uPlaylist(title, url);\n"
                "    }\n"
                "    if (mounted) {\n"
                "      ScaffoldMessenger.of(context).showSnackBar(\n"
                "        SnackBar(content: Text(kIsWeb ? '$mode: URL copied & .m3u ready' : '$mode: stream URL copied')),\n"
                "      );\n"
                "    }\n"
            )
            lines[start:end] = [replacement]
            iptv_txt_new = "".join(lines)
            n_iptv = 1
            break

iptv_path.write_text(iptv_txt_new, encoding="utf-8")
print(f"[OK] iptv_screen.dart updated (replacements={n_iptv})")

# 2. Wire _isWebUnsupportedAudio in lib/player_screen.dart so it is actively used
player_path = pathlib.Path(r"D:\flox\lib\player_screen.dart")
player_txt = player_path.read_text(encoding="utf-8")

n_player = 0
if "_isWebUnsupportedAudio(" in player_txt:
    # Wire it right after _selectedAudioLabel is assigned inside _openAudioSubsPicker
    pattern = r"(_selectedAudioLabel\s*=\s*at\.language\s*\?\?\s*at\.title\s*\?\?\s*at\.id\s*;)"
    hook = (
        r"\1\n"
        r"                              if (kIsWeb && _isWebUnsupportedAudio(_selectedAudioLabel)) {\n"
        r"                                _showToast('Audio codec may be silent on Web — try VLC');\n"
        r"                              }"
    )
    if "_isWebUnsupportedAudio(_selectedAudioLabel)" not in player_txt:
        player_txt, n_player = re.subn(pattern, hook, player_txt, count=1)

player_path.write_text(player_txt, encoding="utf-8")
print(f"[OK] player_screen.dart updated (replacements={n_player})")

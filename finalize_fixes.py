import pathlib

# 1. Fix launchExternalPlayerUrl in iptv_screen.dart
iptv_path = pathlib.Path(r"D:\flox\lib\iptv_screen.dart")
iptv_txt = iptv_path.read_text(encoding="utf-8")
old_call = (
    "await flox_io.launchExternalPlayerUrl(url, packageName: mode == 'VLC' "
    "? 'org.videolan.vlc' : (mode == 'MPV' ? 'is.xyz.mpv' : 'com.deovr.player'));\n"
    "    if (mounted) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Launched $mode or copied stream URL'))); }"
)
new_call = (
    "if (kIsWeb && (mode == 'VLC' || mode == 'MPV')) {\n"
    "      flox_io.downloadWebM3uPlaylist(title, url);\n"
    "    }\n"
    "    if (mounted) {\n"
    "      ScaffoldMessenger.of(context).showSnackBar(\n"
    "        SnackBar(content: Text(kIsWeb ? '$mode: URL copied & .m3u ready' : '$mode: stream URL copied')),\n"
    "      );\n"
    "    }"
)
if old_call in iptv_txt:
    iptv_txt = iptv_txt.replace(old_call, new_call, 1)
    iptv_path.write_text(iptv_txt, encoding="utf-8")
    print("[OK] Fixed launchExternalPlayerUrl in iptv_screen.dart")

# 2. Use _isWebUnsupportedAudio on Web when audio track looks like AC-3/DTS/E-AC-3
player_path = pathlib.Path(r"D:\flox\lib\player_screen.dart")
player_txt = player_path.read_text(encoding="utf-8")
target = "_selectedAudioLabel = at.language ?? at.title ?? at.id;"
replacement = (
    "_selectedAudioLabel = at.language ?? at.title ?? at.id;\n"
    "                              if (kIsWeb && _isWebUnsupportedAudio(_selectedAudioLabel)) {\n"
    "                                _showToast('Audio codec may be silent on Web — try VLC');\n"
    "                              }"
)
if target in player_txt and "_isWebUnsupportedAudio(_selectedAudioLabel)" not in player_txt:
    player_txt = player_txt.replace(target, replacement, 1)
    player_path.write_text(player_txt, encoding="utf-8")
    print("[OK] Wired _isWebUnsupportedAudio warning in player_screen.dart")

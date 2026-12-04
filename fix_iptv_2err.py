import pathlib, re

p = pathlib.Path(r"D:\flox\lib\iptv_screen.dart")
s = p.read_text(encoding="utf-8")

s = re.sub(r"\),\s*,\s*_FloxPreviewPlayerBar", r"),\n            _FloxPreviewPlayerBar", s)

old_block = re.search(
r"final pkg = mode == 'VLC'[\s\S]*?catch \(_\) \{[\s\S]*?\}\s*\}",
s,
)
new_block = (
"await flox_io.launchExternalPlayerUrl(url, packageName: mode == 'VLC' "
"? 'org.videolan.vlc' : (mode == 'MPV' ? 'is.xyz.mpv' : 'com.deovr.player'));\n"
"    if (mounted) {\n"
"      ScaffoldMessenger.of(context).showSnackBar(\n"
"        SnackBar(content: Text('Launched $mode or copied stream URL')),\n"
"      );\n"
"    }"
)

if old_block:
s = s[:old_block.start()] + new_block + s[old_block.end():]

p.write_text(s, encoding="utf-8")
print("[OK] Fixed iptv_screen.dart errors")

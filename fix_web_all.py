import pathlib, re

root = pathlib.Path(r"D:\flox\lib")

# 1. Upgrade downloadWebM3uPlaylist in flox_platform_io_stub.dart to include VLC User-Agent
stub_path = root / "flox_platform_io_stub.dart"
stub = stub_path.read_text(encoding="utf-8")
new_fn = '''void downloadWebM3uPlaylist(String title, String url) {
  final safeTitle = title.trim().isEmpty ? 'FLOX Stream' : title.trim();
  final fileBase = safeTitle
      .replaceAll(RegExp(r'[^a-zA-Z0-9_\\- ]+'), '')
      .trim()
      .replaceAll(RegExp(r'\\s+'), '_');
  final fileName = '${fileBase.isEmpty ? 'flox_stream' : fileBase}.m3u';
  final m3u = '#EXTM3U\\n#EXTINF:-1,$safeTitle\\n#EXTVLCOPT:http-user-agent=Lavf/60.3.100\\n$url\\n';
  final uri = Uri.dataFromString(m3u, mimeType: 'audio/x-mpegurl');
  final anchor = html.AnchorElement(href: uri.toString())
    ..setAttribute('download', fileName)
    ..style.display = 'none';
  html.document.body?.children.add(anchor);
  anchor.click();
  anchor.remove();
}'''
if "void downloadWebM3uPlaylist" in stub:
    stub = re.sub(r"void downloadWebM3uPlaylist\([\s\S]*?\n\}", new_fn, stub, count=1)
else:
    if "dart:html" not in stub:
        stub = "// ignore: avoid_web_libraries_in_flutter\nimport 'dart:html' as html;\n" + stub
    stub += "\n\n" + new_fn + "\n"
stub_path.write_text(stub, encoding="utf-8")
print("[OK] flox_platform_io_stub.dart updated")

# 2. Patch _launchInExternalPlayer & wire _floxPrepareWebStreamUrl in player_screen.dart
player_path = root / "player_screen.dart"
player = player_path.read_text(encoding="utf-8")

if "flox_platform_io.dart" not in player:
    player = "import 'flox_platform_io.dart' as flox_io;\n" + player

pattern_ext = re.compile(
    r"if\s*\(\s*kIsWeb\s*\)\s*\{[\s\S]*?return;\s*\}",
    re.MULTILINE,
)
replacement_ext = """if (kIsWeb) {
      await Clipboard.setData(ClipboardData(text: rawUrl));
      flox_io.downloadWebM3uPlaylist(widget.title, rawUrl);
      if (!autoTriggered && mounted) {
        _showToast('Stream copied & .m3u downloaded — open with VLC');
      }
      return;
    }"""
if pattern_ext.search(player):
    player = pattern_ext.sub(replacement_ext, player, count=1)
    print("[OK] _launchInExternalPlayer kIsWeb branch patched")
else:
    print("[WARN] kIsWeb branch not found in _launchInExternalPlayer")

if "_floxPrepareWebStreamUrl" in player:
    player = re.sub(
        r"(_engine\.(?:open|play)\(\s*)([a-zA-Z0-9_\.]+)(\s*[,\)])",
        r"\1(kIsWeb ? _floxPrepareWebStreamUrl(\2) : \2)\3",
        player,
    )
    print("[OK] Wired _floxPrepareWebStreamUrl into _engine calls")

player_path.write_text(player, encoding="utf-8")

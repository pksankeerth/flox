import pathlib, re

root = pathlib.Path(r"D:\flox\lib")

# 1. Add downloadWebM3uPlaylist to flox_platform_io_stub.dart (Web) and flox_platform_io_native.dart (Android/TV)
stub_path = root / "flox_platform_io_stub.dart"
if stub_path.exists():
    stub = stub_path.read_text(encoding="utf-8")
    if "downloadWebM3uPlaylist" not in stub:
        if "import 'dart:html'" not in stub and "package:web/web.dart" not in stub:
            stub = "// ignore: avoid_web_libraries_in_flutter\nimport 'dart:html' as html;\n" + stub
        stub += '''

void downloadWebM3uPlaylist(String title, String url) {
  final safeTitle = title.trim().isEmpty ? 'FLOX Stream' : title.trim();
  final fileBase = safeTitle
      .replaceAll(RegExp(r'[^a-zA-Z0-9_\\- ]+'), '')
      .trim()
      .replaceAll(RegExp(r'\\s+'), '_');
  final fileName = '${fileBase.isEmpty ? 'flox_stream' : fileBase}.m3u';
  final m3u = '#EXTM3U\\n#EXTINF:-1,$safeTitle\\n$url\\n';
  final uri = Uri.dataFromString(m3u, mimeType: 'audio/x-mpegurl');
  final anchor = html.AnchorElement(href: uri.toString())
    ..setAttribute('download', fileName)
    ..style.display = 'none';
  html.document.body?.children.add(anchor);
  anchor.click();
  anchor.remove();
}
'''
        stub_path.write_text(stub, encoding="utf-8")
        print("[PATCHED] flox_platform_io_stub.dart")

native_path = root / "flox_platform_io_native.dart"
if native_path.exists():
    native = native_path.read_text(encoding="utf-8")
    if "downloadWebM3uPlaylist" not in native:
        native += "\nvoid downloadWebM3uPlaylist(String title, String url) {}\n"
        native_path.write_text(native, encoding="utf-8")
        print("[PATCHED] flox_platform_io_native.dart")

# 2. Update _launchInExternalPlayer in lib/player_screen.dart
player_path = root / "player_screen.dart"
player = player_path.read_text(encoding="utf-8")

if "flox_platform_io.dart" not in player:
    player = "import 'flox_platform_io.dart' as flox_io;\n" + player

old_web_block = '''    if (kIsWeb) {
      await Clipboard.setData(ClipboardData(text: rawUrl));
      if (!autoTriggered && mounted) {
        _showToast(
          'External app launch unavailable on Web — stream URL copied to clipboard',
        );
      }
      return;
    }'''

new_web_block = '''    if (kIsWeb) {
      await Clipboard.setData(ClipboardData(text: rawUrl));
      flox_io.downloadWebM3uPlaylist(widget.title, rawUrl);
      if (!autoTriggered && mounted) {
        _showToast(
          'Stream copied & .m3u downloaded — open with VLC',
        );
      }
      return;
    }'''

if old_web_block in player:
    player = player.replace(old_web_block, new_web_block, 1)
    player_path.write_text(player, encoding="utf-8")
    print("[PATCHED] player_screen.dart (_launchInExternalPlayer)")
else:
    print("[WARN] Exact block not matched in player_screen.dart")

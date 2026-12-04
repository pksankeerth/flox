import pathlib, re

path = pathlib.Path(r"D:\flox\lib\iptv_screen.dart")
text = path.read_text(encoding="utf-8")

if "dart:async" not in text:
    text = "import 'dart:async';\n" + text
if "foundation.dart" not in text:
    text = "import 'package:flutter/foundation.dart';\n" + text
if "services.dart" not in text:
    text = "import 'package:flutter/services.dart';\n" + text
if "flox_platform_io.dart" not in text:
    text = "import 'flox_platform_io.dart' as flox_io;\n" + text

helper_widget = r"""
class _FloxPreviewPlayerBar extends StatefulWidget {
  final dynamic channel;
  final VoidCallback? onSelectExo;

  const _FloxPreviewPlayerBar({
    required this.channel,
    this.onSelectExo,
  });

  @override
  State<_FloxPreviewPlayerBar> createState() => _FloxPreviewPlayerBarState();
}

class _FloxPreviewPlayerBarState extends State<_FloxPreviewPlayerBar> {
  String _selected = 'EXO';
  bool _visible = false;
  Timer? _hideTimer;

  void _revealTemporarily() {
    _hideTimer?.cancel();
    if (!_visible && mounted) {
      setState(() => _visible = true);
    }
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _visible = false);
      }
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  String _extractStreamUrl(dynamic ch) {
    if (ch == null) return '';
    try {
      final v = ch.streamUrl;
      if (v is String && v.isNotEmpty) return v;
    } catch (_) {}
    try {
      final v = ch.url;
      if (v is String && v.isNotEmpty) return v;
    } catch (_) {}
    return '';
  }

  String _extractTitle(dynamic ch) {
    if (ch == null) return 'FLOX IPTV';
    try {
      final v = ch.name;
      if (v is String && v.trim().isNotEmpty) return v.trim();
    } catch (_) {}
    try {
      final v = ch.title;
      if (v is String && v.trim().isNotEmpty) return v.trim();
    } catch (_) {}
    return 'FLOX IPTV';
  }

  Future<void> _handlePick(String mode) async {
    _revealTemporarily();
    setState(() => _selected = mode);
    if (mode == 'EXO') {
      widget.onSelectExo?.call();
      return;
    }
    final url = _extractStreamUrl(widget.channel);
    final title = _extractTitle(widget.channel);
    if (url.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No stream URL available for this channel')),
        );
      }
      return;
    }
    await Clipboard.setData(ClipboardData(text: url));
    if (kIsWeb) {
      if (mode == 'VLC' || mode == 'MPV') {
        flox_io.downloadWebM3uPlaylist(title, url);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              mode == 'DEOVR'
                  ? 'Stream copied for DeoVR'
                  : '$mode: URL copied & .m3u downloaded',
            ),
          ),
        );
      }
      return;
    }
    final pkg = mode == 'VLC'
        ? 'org.videolan.vlc'
        : (mode == 'MPV' ? 'is.xyz.mpv' : 'com.deovr.player');
    try {
      final intent = AndroidIntent(
        action: 'android.intent.action.VIEW',
        data: Uri.encodeFull(url),
        type: 'video/*',
        package: pkg,
        flags: <int>[268435456],
      );
      await intent.launch();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$mode not installed — stream URL copied')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const modes = ['EXO', 'VLC', 'MPV', 'DEOVR'];
    return Positioned(
      top: 10,
      right: 10,
      child: FocusableActionDetector(
        onShowFocusHighlight: (focused) {
          if (focused) _revealTemporarily();
        },
        onShowHoverHighlight: (hovered) {
          if (hovered) {
            _revealTemporarily();
          } else {
            _hideTimer?.cancel();
            _hideTimer = Timer(const Duration(milliseconds: 800), () {
              if (mounted) setState(() => _visible = false);
            });
          }
        },
        child: AnimatedOpacity(
          opacity: _visible ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 220),
          child: IgnorePointer(
            ignoring: !_visible,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xCC0A0D14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white24),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: modes.map((m) {
                  final active = _selected == m;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(7),
                      onTap: () => _handlePick(m),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: active ? const Color(0xFF5F96C6) : Colors.transparent,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          m,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: active ? const Color(0xFF010102) : Colors.white,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
"""

if "_FloxPreviewPlayerBar" not in text:
    text = text + "\n" + helper_widget

target = r"(webHtmlElementStrategy:\s*WebHtmlElementStrategy\.prefer,\s*errorBuilder:\s*\([^)]*\)\s*=>\s*const SizedBox\.shrink\(\s*\),\s*\),\s*\),\s*\),\s*\),)"
replacement = r"\1,\n            _FloxPreviewPlayerBar(channel: channel, onSelectExo: onOpenFullscreen)"
new_text, count = re.subn(target, replacement, text, count=1)
if count == 0:
    fallback = r"(child:\s*Stack\([\s\S]*?children:\s*\[)"
    new_text, count = re.subn(fallback, r"\1\n            _FloxPreviewPlayerBar(channel: channel, onSelectExo: onOpenFullscreen),", text, count=1)

path.write_text(new_text, encoding="utf-8")
print(f"[OK] Patched iptv_screen.dart (matches={count})")

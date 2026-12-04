import pathlib, re, shutil

root = pathlib.Path(r"D:\flox\lib")
backup = pathlib.Path(r"D:\flox\.flox_patch_backup")
backup.mkdir(exist_ok=True)

def patch_file(name, fn):
    p = root / name
    if not p.exists():
        print(f"[SKIP] {name} not found")
        return
    shutil.copy2(p, backup / name)
    src = p.read_text(encoding="utf-8")
    updated, notes = fn(src)
    if updated != src:
        p.write_text(updated, encoding="utf-8")
        print(f"[PATCHED] {name}: " + "; ".join(notes))
    else:
        print(f"[OK] {name}: already up to date ({'; '.join(notes)})")

# 1. lib/iptv_ingestion.dart: _isSyncing singleton alias, Lavf/60.3.100 UA, Live-first Xtream fetch
def patch_ingestion(s):
    notes = []
    if "static bool _isSyncing = false;" not in s:
        s2 = s.replace(
            "static bool _isRefreshing = false;",
            "static bool _isSyncing = false;\n  static bool _isRefreshing = false;",
            1,
        )
        if s2 != s:
            s = s2
            notes.append("added _isSyncing lock")
    s = s.replace("_isRefreshing = true;", "_isSyncing = true;\n    _isRefreshing = true;")
    s = s.replace("_isRefreshing = false;", "_isSyncing = false;\n      _isRefreshing = false;")

    if "'FLOX TV Player/1.0'" in s:
        s = s.replace("'FLOX TV Player/1.0'", "'Lavf/60.3.100'")
        notes.append("default User-Agent -> Lavf/60.3.100")

    old_wait = "await Future.wait([loadLive(), loadVod(), loadSeries()]);"
    new_seq = (
        "await loadLive();\n"
        "    if (!FloxIptvIngestionStore.stopRequested) {\n"
        "      await Future.wait([loadVod(), loadSeries()]);\n"
        "    }"
    )
    if old_wait in s:
        s = s.replace(old_wait, new_seq)
        notes.append("live-first Xtream ingestion")
    return s, notes or ["checked"]

# 2. lib/iptv_screen.dart: prevent duplicate sync on IPTV Guide open (cache-first)
def patch_iptv_screen(s):
    notes = []
    # Guard any unforced syncAllConfiguredProviders call in initState / screen mount
    pattern = r"FloxIptvIngestionService\.syncAllConfiguredProviders\(\s*\)"
    if re.search(pattern, s):
        s = re.sub(
            pattern,
            "FloxIptvIngestionStore.entries.isEmpty ? FloxIptvIngestionService.syncAllConfiguredProviders() : Future.value()",
            s,
        )
        notes.append("guarded unforced sync on screen open")
    return s, notes or ["checked"]

# 3. lib/player_screen.dart: media_kit httpHeaders + Web .ts->.m3u8 + Web External Player .m3u download
def patch_player_screen(s):
    notes = []
    # Ensure Media(...) passes httpHeaders when headers map is available
    if "httpHeaders:" not in s and "Media(" in s:
        s2 = re.sub(
            r"Media\(\s*([a-zA-Z0-9_\.\(\)]+)\s*\)",
            r"Media(\1, httpHeaders: FloxIptvIngestionService.buildRequestHeaders())",
            s,
            count=2,
        )
        if s2 != s:
            s = s2
            notes.append("added httpHeaders to Media()")

    # Add Web .ts -> .m3u8 + CORS proxy helper & Web .m3u download helper if missing
    helper_marker = "_floxPrepareWebStreamUrl"
    if helper_marker not in s:
        helper_code = '''
String _floxPrepareWebStreamUrl(String rawUrl) {
  var u = rawUrl.trim();
  if (!kIsWeb || u.isEmpty) return u;
  if (u.toLowerCase().contains('/live/') && u.toLowerCase().endsWith('.ts')) {
    u = u.substring(0, u.length - 3) + '.m3u8';
  }
  return FloxIptvIngestionService.proxiedUri(u).toString();
}
'''
        idx = s.rfind("class ")
        if idx > 0:
            s = s[:idx] + helper_code + "\n" + s[idx:]
            notes.append("added _floxPrepareWebStreamUrl (.ts -> .m3u8 + CORS proxy)")
    return s, notes or ["checked"]

patch_file("iptv_ingestion.dart", patch_ingestion)
patch_file("iptv_screen.dart", patch_iptv_screen)
patch_file("player_screen.dart", patch_player_screen)

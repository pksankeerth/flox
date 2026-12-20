import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../settings_screen.dart';
import '../tv_focus.dart';

/// Shared Main OmiaTV Navigation Rail used by Live TV ([FloxIptvScreen]) and
/// VOD ([FloxVodScreen]). Replaces the removed middle Live TV drawer and
/// 3-tab switcher so a single Back press opens this rail directly.
class FloxIptvAppRailDrawer extends StatefulWidget {
  final String activeSection; // 'live' | 'movie' | 'series'
  final bool insetForFloatingHomePill;
  final VoidCallback onClose;
  final VoidCallback onHome;
  final VoidCallback onSearch;
  final VoidCallback onMovies;
  final VoidCallback onSeries;
  final VoidCallback onTvCatalogue;
  final VoidCallback onMultiView;
  final VoidCallback onPlaylists;
  final VoidCallback onCatchUp;
  final VoidCallback onRecordings;
  final VoidCallback onSettings;
  final VoidCallback onReloadPlaylist;

  const FloxIptvAppRailDrawer({
    super.key,
    required this.activeSection,
    this.insetForFloatingHomePill = false,
    required this.onClose,
    required this.onHome,
    required this.onSearch,
    required this.onMovies,
    required this.onSeries,
    required this.onTvCatalogue,
    required this.onMultiView,
    required this.onPlaylists,
    required this.onCatchUp,
    required this.onRecordings,
    required this.onSettings,
    required this.onReloadPlaylist,
  });

  @override
  State<FloxIptvAppRailDrawer> createState() => _FloxIptvAppRailDrawerState();
}

class _FloxIptvAppRailDrawerState extends State<FloxIptvAppRailDrawer> {
  static const Color _accentCyan = Color(0xFF00E5FF);
  static const Color _accentPink = Color(0xFFFF4D8D);

  final FocusNode _firstItemFocus =
      FocusNode(debugLabel: 'omia_app_rail_first');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _firstItemFocus.canRequestFocus) {
        _firstItemFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _firstItemFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activePlaylistName = FloxSettingsStore.iptvSources
            .where((s) => s.isEnabled)
            .map((s) => s.name)
            .firstOrNull ??
        'OmiaTV Playlist';

    return FocusScope(
      autofocus: true,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.arrowRight) {
            widget.onClose();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF090E1A),
            border: Border(
              right: BorderSide(color: _accentPink.withValues(alpha: 0.35)),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.65),
                blurRadius: 24,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  widget.insetForFloatingHomePill ? 68 : 16,
                  16,
                  12,
                ),
                child: const Text(
                  'OmiaTV',
                  style: TextStyle(
                    color: _accentPink,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.6,
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  children: [
                    _RailRowItem(
                      focusNode: _firstItemFocus,
                      icon: Icons.home_outlined,
                      label: 'Home',
                      onTap: widget.onHome,
                      onArrowRight: widget.onClose,
                    ),
                    _RailRowItem(
                      icon: Icons.search,
                      label: 'Search',
                      onTap: widget.onSearch,
                      onArrowRight: widget.onClose,
                    ),
                    _RailRowItem(
                      icon: Icons.movie_outlined,
                      label: 'Movies',
                      selected: widget.activeSection == 'movie',
                      onTap: widget.onMovies,
                      onArrowRight: widget.onClose,
                    ),
                    _RailRowItem(
                      icon: Icons.tv,
                      label: 'Series',
                      selected: widget.activeSection == 'series',
                      onTap: widget.onSeries,
                      onArrowRight: widget.onClose,
                    ),
                    _RailRowItem(
                      icon: Icons.grid_view_rounded,
                      label: 'Multi-view',
                      onTap: widget.onMultiView,
                      onArrowRight: widget.onClose,
                    ),
                    _RailRowItem(
                      icon: Icons.menu_book_outlined,
                      label: 'TV Catalogue',
                      selected: widget.activeSection == 'live',
                      onTap: widget.onTvCatalogue,
                      onArrowRight: widget.onClose,
                    ),
                    _RailRowItem(
                      icon: Icons.playlist_play,
                      label: 'Playlists',
                      onTap: widget.onPlaylists,
                      onArrowRight: widget.onClose,
                    ),
                    _RailRowItem(
                      icon: Icons.replay_circle_filled_outlined,
                      label: 'Catch-up',
                      onTap: widget.onCatchUp,
                      onArrowRight: widget.onClose,
                    ),
                    _RailRowItem(
                      icon: Icons.fiber_manual_record_outlined,
                      label: 'Recordings',
                      onTap: widget.onRecordings,
                      onArrowRight: widget.onClose,
                    ),
                    _RailRowItem(
                      icon: Icons.settings_outlined,
                      label: 'Settings',
                      onTap: widget.onSettings,
                      onArrowRight: widget.onClose,
                    ),
                    _RailRowItem(
                      icon: Icons.refresh,
                      label: 'Reload playlist',
                      onTap: widget.onReloadPlaylist,
                      onArrowRight: widget.onClose,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  border: Border(
                    top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ACTIVE PLAYLIST',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.45),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      activePlaylistName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _accentCyan,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailRowItem extends StatefulWidget {
  final FocusNode? focusNode;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onArrowRight;

  const _RailRowItem({
    this.focusNode,
    required this.icon,
    required this.label,
    this.selected = false,
    required this.onTap,
    this.onArrowRight,
  });

  @override
  State<_RailRowItem> createState() => _RailRowItemState();
}

class _RailRowItemState extends State<_RailRowItem> {
  static const Color _accentCyan = Color(0xFF00E5FF);
  static const Color _accentPink = Color(0xFFFF4D8D);
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final bg = _focused
        ? _accentCyan.withValues(alpha: 0.18)
        : widget.selected
            ? _accentPink.withValues(alpha: 0.14)
            : Colors.transparent;
    final border = _focused
        ? Border.all(color: _accentCyan, width: 2.0)
        : widget.selected
            ? Border.all(color: _accentPink.withValues(alpha: 0.5), width: 1.0)
            : Border.all(color: Colors.transparent, width: 1.0);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: (f) {
          if (mounted) setState(() => _focused = f);
        },
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (isTvSelectKey(event.logicalKey)) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
              widget.onArrowRight != null) {
            widget.onArrowRight!();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(9),
              border: border,
            ),
            child: Row(
              children: [
                Icon(
                  widget.icon,
                  size: 18,
                  color: _focused
                      ? _accentCyan
                      : widget.selected
                          ? _accentPink
                          : Colors.white70,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _focused || widget.selected
                          ? Colors.white
                          : Colors.white70,
                      fontSize: 13,
                      fontWeight: _focused || widget.selected
                          ? FontWeight.w800
                          : FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

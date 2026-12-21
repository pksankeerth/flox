import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../flox_services_rail.dart';
import '../flox_typography.dart';
import '../profile_storage.dart';
import '../services/parental_control_service.dart';
import '../tv_focus.dart';
import 'flox_filter_box_dialog.dart';

/// Dedicated OTT Hub screen sitting directly below Home in the navigation rail.
/// Houses Indian OTT, Rest of the World OTT, Sports Streaming, and Genre browse
/// grids while enforcing compact 2-column filter pickers and active profile
/// PIN-based content/genre restrictions.
class FloxOttHubScreen extends StatefulWidget {
  final VoidCallback? onMoveUpToNav;
  final VoidCallback? onMoveLeftToMenu;
  final ValueChanged<String>? onOpenDiscoverGenre;

  const FloxOttHubScreen({
    super.key,
    this.onMoveUpToNav,
    this.onMoveLeftToMenu,
    this.onOpenDiscoverGenre,
  });

  @override
  State<FloxOttHubScreen> createState() => _FloxOttHubScreenState();
}

class _FloxOttHubScreenState extends State<FloxOttHubScreen> {
  static const Color _accent = Color(0xFF38BDF8);

  String _sectionFilter = 'all'; // 'all', 'sports', 'indian', 'world', 'genres'
  final FocusNode _firstFilterNode = FocusNode(debugLabel: 'ott_hub_first_tab');

  static const List<({String id, String label, IconData icon})> _sections = [
    (id: 'all', label: 'All', icon: Icons.apps_rounded),
    (id: 'sports', label: 'Sports', icon: Icons.sports_rounded),
    (id: 'indian', label: 'Indian OTT', icon: Icons.tv_rounded),
    (id: 'world', label: 'Global OTT', icon: Icons.public_rounded),
    (id: 'genres', label: 'Genres', icon: Icons.category_rounded),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(FloxWatchProviderCatalog.ensureProviderLogosLoaded());
    ParentalControlService.instance.isAdultUnlockedNotifier
        .addListener(_onParentalChanged);
    FloxProfileStorage.activeProfileNotifier.addListener(_onParentalChanged);
  }

  @override
  void dispose() {
    ParentalControlService.instance.isAdultUnlockedNotifier
        .removeListener(_onParentalChanged);
    FloxProfileStorage.activeProfileNotifier.removeListener(_onParentalChanged);
    _firstFilterNode.dispose();
    super.dispose();
  }

  void _onParentalChanged() {
    if (mounted) setState(() {});
  }

  List<FloxStreamingServiceSpec> get _sportsServices {
    const sportsIds = <String>[
      'fancode',
      'dazn',
      'espn_plus',
      'f1_tv',
      'nba_league_pass',
    ];
    final byId = <String, FloxStreamingServiceSpec>{
      for (final s in FloxWatchProviderCatalog.indianOttServices) s.id: s,
      for (final s in FloxWatchProviderCatalog.restOfWorldOttServices) s.id: s,
      for (final s in FloxWatchProviderCatalog.services) s.id: s,
    };
    return [
      for (final id in sportsIds)
        if (byId.containsKey(id)) byId[id]!,
    ];
  }

  List<FloxStreamingServiceSpec> get _indianServices =>
      FloxWatchProviderCatalog.indianOttServices;

  List<FloxStreamingServiceSpec> get _worldServices =>
      FloxWatchProviderCatalog.restOfWorldOttServices;

  List<FloxGenrePreset> get _visibleGenres => FloxWatchProviderCatalog.genres
      .where(
        (g) => !ParentalControlService.instance.isGenreBlocked(g.name),
      )
      .toList(growable: false);

  Future<void> _openSectionPicker() async {
    final picked = await showFloxFilterBoxDialog<String>(
      context: context,
      title: 'Filter OTT Section',
      currentValue: _sectionFilter,
      columns: 2,
      options: [
        for (final s in _sections)
          FloxFilterBoxOption<String>(value: s.id, label: s.label),
      ],
    );
    if (!mounted || picked == null || picked == _sectionFilter) return;
    setState(() => _sectionFilter = picked);
  }

  void _openService(FloxStreamingServiceSpec service) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxServiceCatalogScreen.forService(service),
      ),
    );
  }

  void _openGenre(FloxGenrePreset genre) {
    final cb = widget.onOpenDiscoverGenre;
    if (cb != null) {
      cb(genre.id);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxServiceCatalogScreen.forGenre(genre),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.viewPaddingOf(context).top + 64;
    final showSports = _sectionFilter == 'all' || _sectionFilter == 'sports';
    final showIndian = _sectionFilter == 'all' || _sectionFilter == 'indian';
    final showWorld = _sectionFilter == 'all' || _sectionFilter == 'world';
    final showGenres = _sectionFilter == 'all' || _sectionFilter == 'genres';
    final sportsList = _sportsServices;
    final indianList = _indianServices;
    final worldList = _worldServices;
    final genresList = _visibleGenres;
    final maxRating = ParentalControlService.instance.effectiveMaxRating;

    return Container(
      color: const Color(0xFF0A0D14),
      padding: EdgeInsets.only(top: topPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'OTT Hub',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.screenTitleSize,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Browse Indian, Global & Sports streaming platforms',
                        style: TextStyle(
                          color: Colors.white60,
                          fontSize: FloxTypography.subtitleSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (maxRating.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF162032),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _accent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      'Rated <= $maxRating',
                      style: const TextStyle(
                        color: _accent,
                        fontSize: FloxTypography.badge,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                FloxTvFocusable(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _openSectionPicker,
                  builder: (_, focused) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: focused
                          ? _accent.withValues(alpha: 0.22)
                          : const Color(0xFF141926),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: focused ? _accent : Colors.white24,
                        width: focused ? 2.0 : 1.0,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.filter_list_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Filter',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.badge,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(
                children: [
                  for (int i = 0; i < _sections.length; i++) ...[
                    _OttSectionChip(
                      focusNode: i == 0 ? _firstFilterNode : null,
                      autofocus: i == 0,
                      icon: _sections[i].icon,
                      label: _sections[i].label,
                      selected: _sectionFilter == _sections[i].id,
                      onTap: () =>
                          setState(() => _sectionFilter = _sections[i].id),
                      onMoveUp: widget.onMoveUpToNav,
                      onMoveLeft: i == 0 ? widget.onMoveLeftToMenu : null,
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 36),
              children: [
                if (showSports && sportsList.isNotEmpty) ...[
                  const _OttSectionHeader(
                    title: 'SPORTS STREAMING',
                    subtitle: 'Sports-only live matches, leagues & channels',
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final svc in sportsList)
                          _OttSportsBadgeCard(
                            service: svc,
                            onTap: () => _openService(svc),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                ],
                if (showIndian && indianList.isNotEmpty) ...[
                  FloxServicesRailSection(
                    title: 'Indian OTT',
                    customServices: indianList,
                    allOttService: FloxWatchProviderCatalog.allIndianOttSpec,
                    orderStorageKey: 'indian_ott',
                    headerPadding: const EdgeInsets.symmetric(horizontal: 32),
                    listPadding: const EdgeInsets.symmetric(
                      horizontal: 32,
                      vertical: 10,
                    ),
                    onMoveLeftFromFirst: widget.onMoveLeftToMenu,
                  ),
                  const SizedBox(height: 14),
                ],
                if (showWorld && worldList.isNotEmpty) ...[
                  FloxServicesRailSection(
                    title: 'Rest of the World OTT',
                    customServices: worldList,
                    allOttService: FloxWatchProviderCatalog.allWorldOttSpec,
                    orderStorageKey: 'world_ott',
                    headerPadding: const EdgeInsets.symmetric(horizontal: 32),
                    listPadding: const EdgeInsets.symmetric(
                      horizontal: 32,
                      vertical: 10,
                    ),
                    onMoveLeftFromFirst: widget.onMoveLeftToMenu,
                  ),
                  const SizedBox(height: 18),
                ],
                if (showGenres && genresList.isNotEmpty) ...[
                  const _OttSectionHeader(
                    title: 'BROWSE BY GENRE',
                    subtitle: 'Filtered by your active profile restrictions',
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final g in genresList)
                          _OttGenreCard(
                            genre: g,
                            onTap: () => _openGenre(g),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OttSectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;

  const _OttSectionHeader({
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 0, 32, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: FloxTypography.sectionHeaderSize,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.52),
                fontSize: FloxTypography.badge,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OttSectionChip extends StatelessWidget {
  final FocusNode? focusNode;
  final bool autofocus;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveLeft;

  const _OttSectionChip({
    this.focusNode,
    this.autofocus = false,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.onMoveUp,
    this.onMoveLeft,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
            onMoveUp != null) {
          onMoveUp!();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
            onMoveLeft != null) {
          onMoveLeft!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      builder: (_, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF38BDF8).withValues(alpha: focused ? 0.34 : 0.22)
              : (focused
                  ? const Color(0xFF1F2A3F)
                  : const Color(0xFF121723)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused
                ? const Color(0xFF38BDF8)
                : (selected
                    ? const Color(0xFF38BDF8).withValues(alpha: 0.7)
                    : Colors.white12),
            width: focused ? 2.2 : 1.1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected || focused
                  ? const Color(0xFF38BDF8)
                  : Colors.white70,
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                color: selected || focused ? Colors.white : Colors.white70,
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OttSportsBadgeCard extends StatelessWidget {
  final FloxStreamingServiceSpec service;
  final VoidCallback onTap;

  const _OttSportsBadgeCard({
    required this.service,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      builder: (_, focused) => Container(
        width: 196,
        height: 82,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: focused ? const Color(0xFF1B2436) : const Color(0xFF121723),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: focused
                ? const Color(0xFF38BDF8)
                : service.accentColor.withValues(alpha: 0.55),
            width: focused ? 2.4 : 1.4,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: service.accentColor.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: service.accentColor.withValues(alpha: 0.55),
                ),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.sports_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    service.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    service.languageTag.isNotEmpty
                        ? '${service.languageTag} • Sports'
                        : 'Live Sports',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: service.accentColor.withValues(alpha: 0.9),
                      fontSize: FloxTypography.badge,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OttGenreCard extends StatelessWidget {
  final FloxGenrePreset genre;
  final VoidCallback onTap;

  const _OttGenreCard({
    required this.genre,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      builder: (_, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: focused ? const Color(0xFF1B2436) : const Color(0xFF121723),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused
                ? const Color(0xFF38BDF8)
                : genre.accentColor.withValues(alpha: 0.45),
            width: focused ? 2.2 : 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(genre.icon, color: genre.accentColor, size: 18),
            const SizedBox(width: 8),
            Text(
              genre.name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.bodyTitleSize,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../iptv_ingestion.dart';
import '../iptv_service.dart';
import '../player_screen.dart';
import '../services/flox_nav_shell.dart';
import '../settings_theme_store.dart';
import '../tv_focus.dart';
import 'flox_search_bar.dart';

/// Dedicated Catch-up screen listing only `tv_archive`-enabled Live TV channels
/// from the local SQLite database, with Country pills and Sports Hub filter
/// chips that strictly honor the user's configured Sports visibility & order.
class FloxCatchUpScreen extends StatefulWidget {
  final String providerName;

  const FloxCatchUpScreen({
    super.key,
    this.providerName = 'All',
  });

  @override
  State<FloxCatchUpScreen> createState() => _FloxCatchUpScreenState();
}

class _FloxCatchUpScreenState extends State<FloxCatchUpScreen> {
  static const Color _bgDark = Color(0xFF090D16);
  static const Color _panelDark = Color(0xFF101622);
  static const Color _accentCyan = Color(0xFF00E5FF);
  static const Color _accentPink = Color(0xFFFF4D8D);

  static const List<String> _countries = [
    'All',
    'US',
    'UK',
    'IN',
    'CA',
    'AU',
    'Global',
  ];

  final FocusNode _backFocus = FocusNode(debugLabel: 'catchup_back_btn');
  final FocusNode _searchFocus = FocusNode(debugLabel: 'catchup_search');
  final FocusNode _reloadFocus = FocusNode(debugLabel: 'catchup_reload');
  final TextEditingController _searchCtrl = TextEditingController();

  bool _loading = true;
  int _total = 0;
  String _query = '';
  String _selectedCountry = 'All';
  String _selectedSport = 'All';
  List<({IptvChannelEntry channel, int archiveDays})> _items = const [];

  List<String> get _enabledSports {
    final disabled = FloxExtendedSettingsStore.iptvDisabledSports;
    final visible = FloxExtendedSettingsStore.iptvSportsOrder
        .where((s) => !disabled.contains(s))
        .toList();
    return ['All', ...visible];
  }

  @override
  void initState() {
    super.initState();
    FloxIptvDatabase.instance.revision.addListener(_onDbRevision);
    FloxExtendedSettingsStore.revision.addListener(_onSportsPrefsChanged);
    unawaited(_loadCatchup());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _backFocus.canRequestFocus) {
        _backFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    FloxIptvDatabase.instance.revision.removeListener(_onDbRevision);
    FloxExtendedSettingsStore.revision.removeListener(_onSportsPrefsChanged);
    _backFocus.dispose();
    _searchFocus.dispose();
    _reloadFocus.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onDbRevision() {
    if (mounted) unawaited(_loadCatchup());
  }

  void _onSportsPrefsChanged() {
    if (!mounted) return;
    if (_selectedSport != 'All' && !_enabledSports.contains(_selectedSport)) {
      _selectedSport = 'All';
      unawaited(_loadCatchup());
    } else {
      setState(() {});
    }
  }

  Future<void> _loadCatchup() async {
    if (mounted) setState(() => _loading = true);
    final res = await FloxIptvDatabase.instance.queryCatchupChannels(
      providerName: widget.providerName,
      country: _selectedCountry,
      sport: _selectedSport,
      search: _query,
    );
    if (!mounted) return;
    setState(() {
      _items = res.items;
      _total = res.total;
      _loading = false;
    });
  }

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _query = '';
      _selectedCountry = 'All';
      _selectedSport = 'All';
    });
    unawaited(_loadCatchup());
  }

  void _openChannel(IptvChannelEntry ch) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FloxPlayerScreen(
          title: ch.name,
          subtitle: '${ch.group} • Catch-up',
          streamUrl: ch.streamUrl,
          isLive: true,
          mediaType: 'iptv',
          iptvChannel: ch,
          customHeaders: ch.customHeader.isNotEmpty
              ? {'User-Agent': ch.customHeader}
              : const {},
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sportOptions = _enabledSports;
    final hasFilters = _query.isNotEmpty ||
        _selectedCountry != 'All' ||
        _selectedSport != 'All';

    return PopScope(
      canPop: true,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            if (FloxTvBackCoordinator.tryDismissActiveTextInput(context)) {
              return KeyEventResult.handled;
            }
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
          backgroundColor: _bgDark,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  decoration: BoxDecoration(
                    color: _panelDark,
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          FloxCompactBackButton(
                            focusNode: _backFocus,
                            autofocus: true,
                            tooltip: 'Back',
                            onPressed: () {
                              if (Navigator.of(context).canPop()) {
                                Navigator.of(context).pop();
                              }
                            },
                          ),
                          const SizedBox(width: 12),
                          const Icon(
                            Icons.replay_circle_filled_outlined,
                            color: _accentCyan,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _total > 0 ? 'Catch-up ($_total)' : 'Catch-up',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                          FloxSearchBar(
                            width: 220,
                            height: 36,
                            controller: _searchCtrl,
                            focusNode: _searchFocus,
                            hintText: 'Filter catch-up channels…',
                            accentColor: _accentCyan,
                            onChanged: (v) {
                              _query = v.trim();
                              unawaited(_loadCatchup());
                            },
                            onSubmitted: (v) {
                              _query = v.trim();
                              unawaited(_loadCatchup());
                            },
                            onClear: () {
                              _query = '';
                              unawaited(_loadCatchup());
                            },
                          ),
                          const SizedBox(width: 8),
                          FloxTvFocusable(
                            focusNode: _reloadFocus,
                            borderRadius: BorderRadius.circular(10),
                            idleFillColor: const Color(0xFF141B29),
                            focusFillColor: kFloxTvFocusFill,
                            idleBorderColor:
                                Colors.white.withValues(alpha: 0.16),
                            focusBorderColor: _accentCyan,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            onTap: () => unawaited(_loadCatchup()),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.refresh_rounded,
                                    color: Colors.white, size: 16),
                                SizedBox(width: 6),
                                Text(
                                  'Refresh',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      // Country filter pills
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final country in _countries) ...[
                              _CatchupFilterChip(
                                label: country,
                                selected: _selectedCountry == country,
                                accent: _accentCyan,
                                onTap: () {
                                  if (_selectedCountry == country) return;
                                  setState(() => _selectedCountry = country);
                                  unawaited(_loadCatchup());
                                },
                              ),
                              const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      // Sports Hub visibility/order-aware filter chips
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final sport in sportOptions) ...[
                              _CatchupFilterChip(
                                label: sport,
                                selected: _selectedSport == sport,
                                accent: _accentPink,
                                onTap: () {
                                  if (_selectedSport == sport) return;
                                  setState(() => _selectedSport = sport);
                                  unawaited(_loadCatchup());
                                },
                              ),
                              const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const Center(
                          child: CircularProgressIndicator(color: _accentCyan),
                        )
                      : _items.isEmpty
                          ? Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 460),
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.history_toggle_off_rounded,
                                        color: _accentCyan.withValues(
                                            alpha: 0.75),
                                        size: 52,
                                      ),
                                      const SizedBox(height: 14),
                                      const Text(
                                        'No catch-up channels available',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        hasFilters
                                            ? 'No catch-up channels match your active filters.'
                                            : 'Your active playlist does not expose any tv_archive-enabled channels. Run Reload Playlist after adding a provider that supports catch-up.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.65),
                                          fontSize: 13.5,
                                          height: 1.4,
                                        ),
                                      ),
                                      if (hasFilters) ...[
                                        const SizedBox(height: 16),
                                        FloxTvFocusable(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          idleFillColor:
                                              _accentCyan.withValues(alpha: 0.16),
                                          focusFillColor: _accentCyan,
                                          idleBorderColor: _accentCyan,
                                          focusBorderColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 9,
                                          ),
                                          onTap: _clearFilters,
                                          child: const Text(
                                            'Clear filters',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.all(16),
                              itemCount: _items.length,
                              itemBuilder: (context, index) {
                                final entry = _items[index];
                                final ch = entry.channel;
                                final days = entry.archiveDays;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: FloxTvFocusable(
                                    borderRadius: BorderRadius.circular(12),
                                    idleFillColor: _panelDark,
                                    focusFillColor: kFloxTvFocusFill,
                                    idleBorderColor:
                                        Colors.white.withValues(alpha: 0.08),
                                    focusBorderColor: _accentCyan,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 12,
                                    ),
                                    onTap: () => _openChannel(ch),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 44,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: Colors.black38,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: ch.backdropUrl.isNotEmpty
                                              ? Image.network(
                                                  ch.backdropUrl,
                                                  fit: BoxFit.contain,
                                                  errorBuilder: (_, _, _) =>
                                                      const Icon(
                                                    Icons.tv_rounded,
                                                    color: Colors.white38,
                                                    size: 18,
                                                  ),
                                                )
                                              : const Icon(
                                                  Icons.tv_rounded,
                                                  color: Colors.white38,
                                                  size: 18,
                                                ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                ch.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                ch.currentProgram.isNotEmpty &&
                                                        ch.currentProgram !=
                                                            'Live Broadcast'
                                                    ? '${ch.group} • ${ch.currentProgram}'
                                                    : ch.group,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.6),
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _accentCyan.withValues(
                                                alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: _accentCyan.withValues(
                                                  alpha: 0.45),
                                            ),
                                          ),
                                          child: Text(
                                            days > 0
                                                ? '${days}d catch-up'
                                                : 'Catch-up',
                                            style: const TextStyle(
                                              color: _accentCyan,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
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

class _CatchupFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _CatchupFilterChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(18),
      idleFillColor: selected
          ? accent.withValues(alpha: 0.2)
          : const Color(0xFF141B29),
      focusFillColor: accent.withValues(alpha: 0.3),
      idleBorderColor:
          selected ? accent : Colors.white.withValues(alpha: 0.14),
      focusBorderColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      onTap: onTap,
      child: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : Colors.white70,
          fontSize: 12,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
    );
  }
}

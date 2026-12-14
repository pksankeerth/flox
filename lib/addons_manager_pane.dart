import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'addons_screen.dart';
import 'flox_typography.dart';
import 'playback_provider_service.dart';
import 'profile_storage.dart';
import 'services/parental_control_service.dart';
import 'services/stremio_addons_catalog_service.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';

enum _AddonSourceTab {
  installed,
  communityAvailable,
}

enum _AddonTypeTab {
  all,
  streams,
  catalog,
  metadata,
}

class FloxAddonsManagerPane extends StatefulWidget {
  const FloxAddonsManagerPane({super.key});

  @override
  State<FloxAddonsManagerPane> createState() => _FloxAddonsManagerPaneState();
}

class _FloxAddonsManagerPaneState extends State<FloxAddonsManagerPane> {
  static const Color _cardSurface = Color(0xFF111520);
  static const Color _pillBg = Color(0xFF171E2E);
  static const Color _purple = Color(0xFF8B5CF6);
  static const Color _coral = Color(0xFFF43F5E);
  static const Color _mint = Color(0xFF34D399);

  FloxAddonManageCategory _manageCategory = FloxAddonManageCategory.stremioAddons;
  _AddonSourceTab _sourceTab = _AddonSourceTab.communityAvailable;
  _AddonTypeTab _typeTab = _AddonTypeTab.all;

  bool _showGuidanceBanner = true;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFieldFocus = FocusNode(debugLabel: 'addons_search_box');
  final TextEditingController _quickUrlController = TextEditingController();
  final FocusNode _quickUrlFocus = FocusNode(debugLabel: 'addons_quick_url_box');
  Timer? _searchDebounce;

  bool _isFetchingCommunity = false;
  bool _isLoadingMoreCommunity = false;
  bool _isBatchInstalling = false;
  int _batchCompleted = 0;
  int _batchTotal = 0;
  final Set<String> _installingIds = <String>{};
  final Set<FloxAddonManageCategory> _hydratedCategories =
      <FloxAddonManageCategory>{};

  // Live stremio-addons.net/api/v0/* state
  List<StremioCatalogCategory> _apiCategories =
      StremioAddonsCatalogService.defaultQuickCategories;
  String _selectedApiCategory = 'all';
  List<FloxExtensionItem> _liveStremioItems = <FloxExtensionItem>[];
  String? _nextCursor;
  bool _hasMoreCommunity = false;
  bool _usingFallbackCatalog = false;

  @override
  void initState() {
    super.initState();
    AddonsRegistry.revision.addListener(_onRegistryChanged);
    FloxExtendedSettingsStore.revision.addListener(_onRegistryChanged);
    ParentalControlService.instance.isAdultUnlockedNotifier
        .addListener(_onParentalChanged);
    unawaited(_loadApiCategories());
    unawaited(_ensureCommunityCatalogLoaded());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    AddonsRegistry.revision.removeListener(_onRegistryChanged);
    FloxExtendedSettingsStore.revision.removeListener(_onRegistryChanged);
    ParentalControlService.instance.isAdultUnlockedNotifier
        .removeListener(_onParentalChanged);
    _searchController.dispose();
    _searchFieldFocus.dispose();
    _quickUrlController.dispose();
    _quickUrlFocus.dispose();
    super.dispose();
  }

  void _onParentalChanged() {
    if (!mounted) return;
    _hydratedCategories.clear();
    unawaited(_loadApiCategories());
    unawaited(_ensureCommunityCatalogLoaded(forceRefresh: true));
  }

  void _onRegistryChanged() {
    if (mounted) setState(() {});
  }

  String _manageLabel(FloxAddonManageCategory cat) {
    return switch (cat) {
      FloxAddonManageCategory.stremioAddons => 'Stremio Addons',
      FloxAddonManageCategory.cloudStreamRepos => 'CloudStream Repos',
      FloxAddonManageCategory.torrent => 'Torrent',
      FloxAddonManageCategory.external => 'External',
    };
  }

  String _sourceLabel(_AddonSourceTab tab) {
    return switch (tab) {
      _AddonSourceTab.installed => 'Installed',
      _AddonSourceTab.communityAvailable => 'Community / Available',
    };
  }

  String _typeLabel(_AddonTypeTab tab) {
    return switch (tab) {
      _AddonTypeTab.all => 'All',
      _AddonTypeTab.streams => 'Streams',
      _AddonTypeTab.catalog => 'Catalog',
      _AddonTypeTab.metadata => 'Metadata',
    };
  }

  String get _metadataProviderDisplay {
    final cur = FloxExtendedSettingsStore.metaCoreProvider.trim().toLowerCase();
    if (cur == 'tmdb') return 'TMDB';
    if (cur == 'mdblist') return 'MDBList';
    return 'Cinemeta • Recommended';
  }

  List<FloxExtensionItem> _rawItemsForCategory(FloxAddonManageCategory cat) {
    final base = switch (cat) {
      FloxAddonManageCategory.stremioAddons => AddonsRegistry.sharedStremioAddons
          .where((e) => e.sourceType != AddonSourceFilter.external)
          .toList(),
      FloxAddonManageCategory.cloudStreamRepos =>
        List<FloxExtensionItem>.from(AddonsRegistry.sharedCloudStreamRepos),
      FloxAddonManageCategory.torrent =>
        List<FloxExtensionItem>.from(AddonsRegistry.sharedTorrentEngines),
      FloxAddonManageCategory.external => AddonsRegistry.sharedStremioAddons
          .where((e) => e.sourceType == AddonSourceFilter.external)
          .toList(),
    };
    return base.where(StremioAddonsCatalogService.isAddonAllowed).toList();
  }

  String _canonicalUrl(String raw) {
    final norm = FloxExtensionItem.normalizeAddonUrl(raw).toLowerCase();
    return norm.endsWith('/') ? norm.substring(0, norm.length - 1) : norm;
  }

  void _syncLiveItemsWithRegistry() {
    if (_liveStremioItems.isEmpty) return;
    final installedById = <String, FloxExtensionItem>{};
    final installedByUrl = <String, FloxExtensionItem>{};
    for (final reg in AddonsRegistry.sharedStremioAddons) {
      if (reg.isInstalled) {
        installedById[reg.id] = reg;
        installedByUrl[_canonicalUrl(reg.url)] = reg;
      }
    }
    for (final item in _liveStremioItems) {
      final match = installedById[item.id] ?? installedByUrl[_canonicalUrl(item.url)];
      if (match != null) {
        item.isInstalled = match.isInstalled;
        item.isEnabled = match.isEnabled;
      } else {
        item.isInstalled = false;
        item.isEnabled = false;
      }
    }
  }

  bool _matchesType(FloxExtensionItem item, _AddonTypeTab typeTab) {
    if (typeTab == _AddonTypeTab.all) return true;
    final upperBadges = item.badges.map((b) => b.toUpperCase()).toList();
    final res = item.resources.map((r) => r.toLowerCase()).toList();
    return switch (typeTab) {
      _AddonTypeTab.all => true,
      _AddonTypeTab.streams => item.providesStreams,
      _AddonTypeTab.catalog =>
        res.any((r) => r.contains('catalog')) ||
            upperBadges.any((b) => b.contains('CATALOG')),
      _AddonTypeTab.metadata =>
        res.any((r) => r.contains('meta')) ||
            upperBadges.any((b) => b.contains('META')),
    };
  }

  bool get _isLiveStremioCommunityMode =>
      _manageCategory == FloxAddonManageCategory.stremioAddons &&
      _sourceTab == _AddonSourceTab.communityAvailable;

  List<FloxExtensionItem> get _filteredItems {
    if (_isLiveStremioCommunityMode && _liveStremioItems.isNotEmpty) {
      _syncLiveItemsWithRegistry();
      return _liveStremioItems
          .where(StremioAddonsCatalogService.isAddonAllowed)
          .where((item) => _matchesType(item, _typeTab))
          .toList();
    }
    final base = _rawItemsForCategory(_manageCategory);
    final q = _searchQuery.trim().toLowerCase();
    return base.where((item) {
      final matchesSource = switch (_sourceTab) {
        _AddonSourceTab.installed => item.isInstalled,
        _AddonSourceTab.communityAvailable => true,
      };
      if (!matchesSource) return false;
      if (!_matchesType(item, _typeTab)) return false;
      if (q.isNotEmpty) {
        final hay =
            '${item.name} ${item.description} ${item.categoryLabel} ${item.badges.join(' ')} ${item.types.join(' ')}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  List<FloxExtensionItem> get _filteredUninstalledItems =>
      _filteredItems.where((e) => !e.isInstalled).toList();

  Future<void> _loadApiCategories() async {
    final cats = await StremioAddonsCatalogService.fetchCategories();
    if (!mounted) return;
    setState(() {
      _apiCategories = cats;
      if (!cats.any((c) => c.id == _selectedApiCategory)) {
        _selectedApiCategory = 'all';
      }
    });
  }

  Future<void> _ensureCommunityCatalogLoaded({bool forceRefresh = false}) async {
    if (_isFetchingCommunity) return;
    if (!forceRefresh &&
        _sourceTab != _AddonSourceTab.communityAvailable &&
        _manageCategory != FloxAddonManageCategory.external) {
      return;
    }

    if (_manageCategory == FloxAddonManageCategory.stremioAddons &&
        _sourceTab == _AddonSourceTab.communityAvailable) {
      setState(() => _isFetchingCommunity = true);
      try {
        final page = await StremioAddonsCatalogService.fetchAddonsPage(
          category: _selectedApiCategory,
          search: _searchQuery,
        );
        if (!mounted) return;
        setState(() {
          _liveStremioItems = page.items;
          _nextCursor = page.nextCursor;
          _hasMoreCommunity = page.hasMore;
          _usingFallbackCatalog = page.fromFallback;
          _syncLiveItemsWithRegistry();
          _hydratedCategories.add(_manageCategory);
        });
      } finally {
        if (mounted) {
          setState(() => _isFetchingCommunity = false);
        }
      }
      return;
    }

    if (!forceRefresh && _hydratedCategories.contains(_manageCategory)) {
      return;
    }
    setState(() => _isFetchingCommunity = true);
    try {
      await FloxPlaybackProviderService.fetchCommunityCatalogForCategory(
        _manageCategory,
        forceRefresh: forceRefresh,
      );
      _hydratedCategories.add(_manageCategory);
    } finally {
      if (mounted) {
        setState(() => _isFetchingCommunity = false);
      }
    }
  }

  Future<void> _loadMoreCommunityAddons() async {
    if (_isLoadingMoreCommunity || !_hasMoreCommunity || _nextCursor == null) {
      return;
    }
    setState(() => _isLoadingMoreCommunity = true);
    try {
      final page = await StremioAddonsCatalogService.fetchAddonsPage(
        cursor: _nextCursor,
        category: _selectedApiCategory,
        search: _searchQuery,
      );
      if (!mounted) return;
      final existingUrls =
          _liveStremioItems.map((e) => _canonicalUrl(e.url)).toSet();
      final additions = page.items
          .where((e) => existingUrls.add(_canonicalUrl(e.url)))
          .toList();
      setState(() {
        _liveStremioItems = [..._liveStremioItems, ...additions];
        _nextCursor = page.nextCursor;
        _hasMoreCommunity = page.hasMore;
        _syncLiveItemsWithRegistry();
      });
    } finally {
      if (mounted) {
        setState(() => _isLoadingMoreCommunity = false);
      }
    }
  }

  void _onSearchChanged(String value) {
    setState(() => _searchQuery = value);
    if (_isLiveStremioCommunityMode) {
      _searchDebounce?.cancel();
      _searchDebounce = Timer(const Duration(milliseconds: 350), () {
        if (mounted) {
          unawaited(_ensureCommunityCatalogLoaded(forceRefresh: true));
        }
      });
    }
  }

  void _showToast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? const Color(0xFF7F1D1D) : _pillBg,
        duration: const Duration(seconds: 4),
        content: Text(message),
      ),
    );
  }

  Future<void> _pickManageCategory() async {
    final picked = await _showPickerModal<FloxAddonManageCategory>(
      title: 'MANAGE ADDON SOURCE',
      options: [
        for (final cat in FloxAddonManageCategory.values)
          (value: cat, label: _manageLabel(cat)),
      ],
      selected: _manageCategory,
    );
    if (picked == null || !mounted) return;
    setState(() => _manageCategory = picked);
    if (_sourceTab == _AddonSourceTab.communityAvailable ||
        picked == FloxAddonManageCategory.external) {
      unawaited(_ensureCommunityCatalogLoaded());
    }
  }

  Future<void> _pickSourceTab() async {
    final picked = await _showPickerModal<_AddonSourceTab>(
      title: 'ADDON CATALOG SOURCE',
      options: [
        for (final src in _AddonSourceTab.values)
          (value: src, label: _sourceLabel(src)),
      ],
      selected: _sourceTab,
    );
    if (picked == null || !mounted) return;
    setState(() => _sourceTab = picked);
    if (picked == _AddonSourceTab.communityAvailable) {
      unawaited(_ensureCommunityCatalogLoaded());
    }
  }

  Future<void> _pickTypeTab() async {
    final picked = await _showPickerModal<_AddonTypeTab>(
      title: 'FILTER BY ADDON TYPE',
      options: [
        for (final t in _AddonTypeTab.values) (value: t, label: _typeLabel(t)),
      ],
      selected: _typeTab,
    );
    if (picked == null || !mounted) return;
    setState(() => _typeTab = picked);
  }

  Future<void> _pickMetadataProvider() async {
    const options = [
      (value: 'Cinemeta', label: 'Cinemeta • Recommended'),
      (value: 'TMDB', label: 'TMDB'),
      (value: 'MDBList', label: 'MDBList'),
    ];
    final current = FloxExtendedSettingsStore.metaCoreProvider.trim().toLowerCase() ==
            'tmdb'
        ? 'TMDB'
        : (FloxExtendedSettingsStore.metaCoreProvider.trim().toLowerCase() ==
                'mdblist'
            ? 'MDBList'
            : 'Cinemeta');
    final picked = await _showPickerModal<String>(
      title: 'METADATA PROVIDER',
      options: options,
      selected: current,
    );
    if (picked == null || !mounted) return;
    FloxExtendedSettingsStore.metaCoreProvider = picked;
    FloxExtendedSettingsStore.notifyChanged();
    await FloxProfileStorage.saveExtendedSettings();
    _showToast('Metadata provider set to $_metadataProviderDisplay.');
  }

  Future<T?> _showPickerModal<T>({
    required String title,
    required List<({T value, String label})> options,
    required T selected,
  }) {
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    return showFloxDialogWithFocusRestore<T>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Container(
                  width: 420,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF131824),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white12),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black87,
                        blurRadius: 24,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: accent,
                          fontSize: FloxTypography.badgeSize,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.4,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (int i = 0; i < options.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        FloxTvFocusable(
                          autofocus: options[i].value == selected || i == 0,
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => Navigator.pop(ctx, options[i].value),
                          builder: (_, focused) {
                            final isSelected = options[i].value == selected;
                            return Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: focused
                                    ? kFloxTvFocusFill
                                    : (isSelected
                                        ? accent.withValues(alpha: 0.14)
                                        : _cardSurface),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: focused
                                      ? accent
                                      : (isSelected
                                          ? accent.withValues(alpha: 0.55)
                                          : Colors.white12),
                                  width: focused ? 2.0 : 1.0,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isSelected
                                        ? Icons.radio_button_checked_rounded
                                        : Icons.radio_button_off_rounded,
                                    size: 18,
                                    color: isSelected ? accent : Colors.white38,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      options[i].label,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _installSingle(FloxExtensionItem item) async {
    if (_installingIds.contains(item.id)) return;
    setState(() => _installingIds.add(item.id));
    try {
      final installed =
          await FloxPlaybackProviderService.installAddonWithManifestFetch(
        item,
        category: _manageCategory,
      );
      if (!mounted) return;
      final debrid = FloxSettingsStore.activeDebrid;
      final debridSuffix = (installed.needsDebrid && debrid != null)
          ? ' (${debrid.name} linked)'
          : '';
      _showToast('Installed & enabled ${installed.name}$debridSuffix.');
    } catch (e) {
      _showToast('Failed to install ${item.name}: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _installingIds.remove(item.id));
      }
    }
  }

  Future<void> _installAllFiltered() async {
    if (_isBatchInstalling) return;
    final targets = _filteredUninstalledItems;
    if (targets.isEmpty) return;

    setState(() {
      _isBatchInstalling = true;
      _batchCompleted = 0;
      _batchTotal = targets.length;
    });
    try {
      final installedCount =
          await FloxPlaybackProviderService.batchInstallAddons(
        targets,
        category: _manageCategory,
        onProgress: (done, total) {
          if (mounted) {
            setState(() {
              _batchCompleted = done;
              _batchTotal = total;
            });
          }
        },
      );
      if (!mounted) return;
      _showToast('Installed & enabled $installedCount addons.');
    } catch (e) {
      _showToast('Batch install encountered an error: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isBatchInstalling = false;
          _batchCompleted = 0;
          _batchTotal = 0;
        });
      }
    }
  }

  Future<void> _removeInstalledAddon(FloxExtensionItem item) async {
    for (final list in [
      AddonsRegistry.sharedStremioAddons,
      AddonsRegistry.sharedTorrentEngines,
      AddonsRegistry.sharedCloudStreamRepos,
    ]) {
      for (final reg in list) {
        if (reg.id == item.id ||
            _canonicalUrl(reg.url) == _canonicalUrl(item.url)) {
          reg.isInstalled = false;
          reg.isEnabled = false;
        }
      }
    }
    setState(() {
      item.isInstalled = false;
      item.isEnabled = false;
    });
    AddonsRegistry.notifyChanged();
    await FloxProfileStorage.saveAddons();
    _showToast('Removed ${item.name}.');
  }

  Future<void> _toggleInstalledAddon(FloxExtensionItem item) async {
    setState(() {
      item.isEnabled = !item.isEnabled;
    });
    AddonsRegistry.notifyChanged();
    await FloxProfileStorage.saveAddons();
    _showToast(
      '${item.name} ${item.isEnabled ? 'enabled' : 'disabled'}.',
    );
  }

  Future<void> _showInstalledAddonActions(FloxExtensionItem item) async {
    final action = await _showPickerModal<String>(
      title: item.name.toUpperCase(),
      options: [
        (
          value: 'toggle',
          label: item.isEnabled ? 'Disable Addon (OFF)' : 'Enable Addon (ON)',
        ),
        const (value: 'refresh', label: 'Refresh Live Manifest / Plugins'),
        const (value: 'copy', label: 'Copy Addon URL to Clipboard'),
        const (value: 'uninstall', label: 'Uninstall Addon'),
      ],
      selected: 'toggle',
    );
    if (action == null || !mounted) return;

    if (action == 'toggle') {
      await _toggleInstalledAddon(item);
    } else if (action == 'refresh') {
      await _installSingle(item);
    } else if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: item.url));
      _showToast('Copied ${item.name} URL to clipboard.');
    } else if (action == 'uninstall') {
      setState(() {
        item.isInstalled = false;
        item.isEnabled = false;
      });
      AddonsRegistry.notifyChanged();
      await FloxProfileStorage.saveAddons();
      _showToast('Uninstalled ${item.name}.');
    }
  }

  Future<void> _openAddCustomAddonDialog() async {
    final urlCtrl = TextEditingController();
    await showFloxDialogWithFocusRestore<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: AlertDialog(
            backgroundColor: const Color(0xFF131824),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: _coral),
            ),
            title: const Text(
              'Add Custom Addon / Repo',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Paste any Stremio manifest.json (https:// or stremio://) or CloudStream repo.json / CS.json URL. Compatible Debrid addons auto-attach your connected RD/TorBox token.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: FloxTypography.subtitleSize,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: urlCtrl,
                    autofocus: true,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'https://.../manifest.json or .../repo.json',
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: _cardSurface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onSubmitted: (_) async {
                      final raw = urlCtrl.text.trim();
                      if (raw.isEmpty) return;
                      Navigator.pop(ctx);
                      await _installCustomUrl(raw);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Cancel',
                  style: TextStyle(color: Colors.white60),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _coral,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  final raw = urlCtrl.text.trim();
                  if (raw.isEmpty) return;
                  Navigator.pop(ctx);
                  await _installCustomUrl(raw);
                },
                child: const Text('Fetch & Install'),
              ),
            ],
          ),
        ),
      ),
    );
    urlCtrl.dispose();
  }

  Future<void> _installCustomUrl(String rawUrl) async {
    final normalized = FloxExtensionItem.normalizeAddonUrl(rawUrl);
    if (!normalized.startsWith('http')) {
      _showToast('Enter a valid https:// or stremio:// URL.', isError: true);
      return;
    }
    final lower = normalized.toLowerCase();
    final isRepo = lower.endsWith('repo.json') || lower.endsWith('cs.json');
    final targetCat = isRepo
        ? FloxAddonManageCategory.cloudStreamRepos
        : (_manageCategory == FloxAddonManageCategory.cloudStreamRepos
            ? FloxAddonManageCategory.stremioAddons
            : _manageCategory);

    final uri = Uri.tryParse(normalized);
    final seed = FloxExtensionItem(
      id: 'custom_${normalized.hashCode.abs()}',
      name: uri?.host.isNotEmpty == true ? uri!.host : 'Custom Addon',
      version: 'v1.0.0',
      categoryLabel: isRepo ? 'Custom CloudStream Repo' : 'Custom Addon',
      badges: isRepo ? const ['CATALOG', 'STREAMS'] : const ['STREAMS'],
      description: normalized,
      url: normalized,
      sourceType: targetCat == FloxAddonManageCategory.external
          ? AddonSourceFilter.external
          : AddonSourceFilter.community,
      needsDebrid: lower.contains('torrentio') ||
          lower.contains('comet') ||
          lower.contains('mediafusion') ||
          lower.contains('knightcrawler') ||
          lower.contains('aiostreams') ||
          lower.contains('debrid'),
      isInstalled: false,
      isEnabled: false,
    );

    setState(() {
      _manageCategory = targetCat;
      _sourceTab = _AddonSourceTab.installed;
      _installingIds.add(seed.id);
    });
    try {
      final installed =
          await FloxPlaybackProviderService.installAddonWithManifestFetch(
        seed,
        category: targetCat,
      );
      _showToast('Installed ${installed.name} (${installed.version}).');
    } catch (e) {
      _showToast('Failed to install custom URL: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _installingIds.remove(seed.id));
      }
    }
  }

  Future<void> _openOverflowMenu() async {
    final choice = await _showPickerModal<String>(
      title: 'ADDONS BACKUP & CATALOG TOOLS',
      options: const [
        (value: 'refresh', label: 'Refresh Live Community Catalog'),
        (value: 'export', label: 'Export Addons Backup (JSON)'),
        (value: 'import', label: 'Import Addons Backup (JSON)'),
      ],
      selected: 'refresh',
    );
    if (choice == null || !mounted) return;

    if (choice == 'refresh') {
      setState(() => _sourceTab = _AddonSourceTab.communityAvailable);
      await _ensureCommunityCatalogLoaded(forceRefresh: true);
      _showToast('Community catalog refreshed for ${_manageLabel(_manageCategory)}.');
    } else if (choice == 'export') {
      final jsonText = FloxPlaybackProviderService.exportAddonsBackupJson();
      await Clipboard.setData(ClipboardData(text: jsonText));
      if (!mounted) return;
      await showFloxDialogWithFocusRestore<void>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF131824),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: _purple.withValues(alpha: 0.7)),
          ),
          title: const Text(
            'Addons Backup Exported',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
          content: SizedBox(
            width: 520,
            height: 280,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Copied full JSON backup to clipboard:',
                  style: TextStyle(color: _mint, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: SingleChildScrollView(
                    child: SelectableText(
                      jsonText,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } else if (choice == 'import') {
      final ctrl = TextEditingController();
      try {
        final clip = await Clipboard.getData(Clipboard.kTextPlain);
        if (clip?.text != null &&
            (clip!.text!.trim().startsWith('{') ||
                clip.text!.trim().startsWith('['))) {
          ctrl.text = clip.text!;
        }
      } catch (_) {}
      if (!mounted) {
        ctrl.dispose();
        return;
      }
      await showFloxDialogWithFocusRestore<void>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF131824),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: kFloxTvAccent),
          ),
          title: const Text(
            'Import Addons Backup (JSON)',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
          content: SizedBox(
            width: 520,
            child: TextField(
              controller: ctrl,
              maxLines: 8,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontFamily: 'monospace',
              ),
              decoration: InputDecoration(
                hintText: 'Paste exported FLOX Addons JSON backup here...',
                hintStyle: const TextStyle(color: Colors.white38),
                filled: true,
                fillColor: _cardSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text(
                'Cancel',
                style: TextStyle(color: Colors.white60),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: kFloxTvAccent,
                foregroundColor: Colors.black,
              ),
              onPressed: () async {
                final text = ctrl.text.trim();
                if (text.isEmpty) return;
                try {
                  final count =
                      await FloxPlaybackProviderService.importAddonsBackupJson(
                    text,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  _showToast('Restored $count addons from JSON backup.');
                } catch (e) {
                  _showToast('Invalid JSON backup: $e', isError: true);
                }
              },
              child: const Text('Restore Backup'),
            ),
          ],
        ),
      );
      ctrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    final items = _filteredItems;
    final uninstalledCount = _filteredUninstalledItems.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Compact Top Header Row
        Row(
          children: [
            Text(
              'ADDONS',
              style: TextStyle(
                color: accent,
                fontSize: FloxTypography.badgeSize,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Browse community Stremio & Torrent/Debrid addons or paste any manifest.json URL.',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.68),
                  fontSize: FloxTypography.subtitleSize,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _pillBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white12),
              ),
              child: Text(
                _usingFallbackCatalog
                    ? 'Offline Catalog • stremio-addons.net'
                    : 'Community catalog powered by stremio-addons.net',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // User Guidance Banner (No External Addons Required)
        if (_showGuidanceBanner)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accent.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(Icons.info_outline_rounded, color: accent, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    "Don't have external addon URLs? You can browse and install community Stremio addons and Torrent / Debrid addons right below to discover catalogs and stream immediately—or paste any custom manifest.json URL anytime.",
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.88),
                      fontSize: FloxTypography.subtitleSize,
                      height: 1.3,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FloxTvFocusable(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _showGuidanceBanner = false),
                  builder: (_, focused) => Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: focused ? kFloxTvFocusFill : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      border: focused
                          ? Border.all(color: accent, width: 1.5)
                          : null,
                    ),
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: focused ? accent : Colors.white54,
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Horizontal D-pad Top Filter & Action Bar
        FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _TopDropdownPill(
                eyebrow: 'MANAGE',
                value: _manageLabel(_manageCategory),
                onTap: _pickManageCategory,
              ),
              _TopDropdownPill(
                eyebrow: 'SOURCE',
                value: _sourceLabel(_sourceTab),
                onTap: _pickSourceTab,
              ),
              _TopDropdownPill(
                eyebrow: 'TYPE',
                value: _typeLabel(_typeTab),
                onTap: _pickTypeTab,
              ),
              if (uninstalledCount > 0)
                _PrimaryPillButton(
                  label: _isBatchInstalling
                      ? 'Installing $_batchCompleted/$_batchTotal...'
                      : 'Install All ($uninstalledCount)',
                  icon: Icons.download_done_rounded,
                  fillColor: _purple,
                  foregroundColor: Colors.white,
                  onTap: _isBatchInstalling ? () {} : _installAllFiltered,
                ),
              _PrimaryPillButton(
                label: '+ Add addon',
                fillColor: _coral,
                foregroundColor: Colors.white,
                onTap: _openAddCustomAddonDialog,
              ),
              _BarIconButton(
                icon: Icons.more_horiz_rounded,
                tooltip: 'Export / Import backup',
                onTap: _openOverflowMenu,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Compact Quick-Install manifest.json URL + Live Search Row
        LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 680;
            final searchField = SizedBox(
              height: 38,
              child: TextField(
                controller: _searchController,
                focusNode: _searchFieldFocus,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: Colors.white54,
                    size: 17,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(
                            Icons.clear_rounded,
                            color: Colors.white54,
                            size: 16,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                        )
                      : null,
                  hintText: 'Search community addons (e.g. Torrentio, Subtitles, Anime)...',
                  hintStyle: const TextStyle(color: Colors.white38, fontSize: 12.5),
                  filled: true,
                  fillColor: _cardSurface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Colors.white12),
                  ),
                ),
              ),
            );

            final quickUrlRow = Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 38,
                    child: TextField(
                      controller: _quickUrlController,
                      focusNode: _quickUrlFocus,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      onSubmitted: (v) {
                        final raw = v.trim();
                        if (raw.isEmpty) return;
                        _quickUrlController.clear();
                        unawaited(_installCustomUrl(raw));
                      },
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(
                          Icons.link_rounded,
                          color: Colors.white54,
                          size: 17,
                        ),
                        hintText: 'Paste manifest.json URL to quick-install...',
                        hintStyle: const TextStyle(
                          color: Colors.white38,
                          fontSize: 12.5,
                        ),
                        filled: true,
                        fillColor: _cardSurface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: Colors.white12),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _PrimaryPillButton(
                  label: 'Install URL',
                  fillColor: accent,
                  foregroundColor: Colors.black,
                  onTap: () {
                    final raw = _quickUrlController.text.trim();
                    if (raw.isEmpty) {
                      _openAddCustomAddonDialog();
                      return;
                    }
                    _quickUrlController.clear();
                    unawaited(_installCustomUrl(raw));
                  },
                ),
              ],
            );

            if (isNarrow) {
              return Column(
                children: [
                  searchField,
                  const SizedBox(height: 6),
                  quickUrlRow,
                ],
              );
            }
            return Row(
              children: [
                Expanded(flex: 5, child: searchField),
                const SizedBox(width: 8),
                Expanded(flex: 5, child: quickUrlRow),
              ],
            );
          },
        ),

        // Category Chips Row (from stremio-addons.net/api/v0/categories + quick filters)
        if (_manageCategory == FloxAddonManageCategory.stremioAddons &&
            _sourceTab == _AddonSourceTab.communityAvailable) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _apiCategories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, idx) {
                final cat = _apiCategories[idx];
                final isSelected = _selectedApiCategory == cat.id;
                return FloxTvFocusable(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    if (_selectedApiCategory == cat.id) return;
                    setState(() => _selectedApiCategory = cat.id);
                    unawaited(_ensureCommunityCatalogLoaded(forceRefresh: true));
                  },
                  builder: (_, focused) => AnimatedContainer(
                    duration: const Duration(milliseconds: 110),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: focused
                          ? kFloxTvFocusFill
                          : (isSelected
                              ? accent.withValues(alpha: 0.20)
                              : _pillBg),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: focused
                            ? accent
                            : (isSelected ? accent : Colors.white12),
                        width: focused ? 1.8 : 1.0,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      cat.count != null ? '${cat.label} (${cat.count})' : cat.label,
                      style: TextStyle(
                        color: isSelected || focused ? accent : Colors.white70,
                        fontSize: 11.5,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],

        if (_isFetchingCommunity || _isBatchInstalling) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: _isBatchInstalling && _batchTotal > 0
                  ? (_batchCompleted / _batchTotal)
                  : null,
              minHeight: 4,
              backgroundColor: Colors.white12,
              color: _isBatchInstalling ? _purple : accent,
            ),
          ),
        ],

        const SizedBox(height: 10),

        // Scrollable body: Metadata Provider Card + Addons list
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(right: 6, bottom: 28),
            children: [
              _MetadataProviderCard(
                providerLabel: _metadataProviderDisplay,
                onTap: _pickMetadataProvider,
              ),
              const SizedBox(height: 14),
              if (items.isEmpty)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: _cardSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _sourceTab == _AddonSourceTab.installed
                            ? 'No installed addons match this filter'
                            : 'No community addons found for this filter',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _sourceTab == _AddonSourceTab.installed
                            ? 'Switch SOURCE to Community / Available to browse curated registries or tap + Add addon.'
                            : 'Tap Refresh from the overflow menu or clear your type/search filter.',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.65),
                          fontSize: FloxTypography.subtitleSize,
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (int i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _DebrifyAddonCard(
                    item: items[i],
                    isInstalling: _installingIds.contains(items[i].id),
                    onTapCard: () {
                      if (items[i].isInstalled) {
                        unawaited(_showInstalledAddonActions(items[i]));
                      } else {
                        unawaited(_installSingle(items[i]));
                      }
                    },
                    onActionTap: () {
                      if (items[i].isInstalled) {
                        unawaited(_toggleInstalledAddon(items[i]));
                      } else {
                        unawaited(_installSingle(items[i]));
                      }
                    },
                    onRemoveTap: items[i].isInstalled
                        ? () => unawaited(_removeInstalledAddon(items[i]))
                        : null,
                  ),
                ],
                if (_isLiveStremioCommunityMode && _hasMoreCommunity) ...[
                  const SizedBox(height: 14),
                  Center(
                    child: _PrimaryPillButton(
                      label: _isLoadingMoreCommunity
                          ? 'Loading more addons...'
                          : 'Load More Community Addons',
                      icon: Icons.expand_more_rounded,
                      fillColor: _pillBg,
                      foregroundColor: accent,
                      onTap: _isLoadingMoreCommunity
                          ? () {}
                          : () => unawaited(_loadMoreCommunityAddons()),
                    ),
                  ),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TopDropdownPill extends StatelessWidget {
  final String eyebrow;
  final String value;
  final VoidCallback onTap;

  const _TopDropdownPill({
    required this.eyebrow,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: focused ? kFloxTvFocusFill : const Color(0xFF171E2E),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused ? accent : Colors.white12,
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  eyebrow,
                  style: TextStyle(
                    color: focused ? accent : Colors.white54,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: focused ? accent : Colors.white70,
            ),
          ],
        ),
      ),
    );
  }
}

class _BarIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _BarIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    return Tooltip(
      message: tooltip,
      child: FloxTvFocusable(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        builder: (_, focused) => AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: focused ? kFloxTvFocusFill : const Color(0xFF171E2E),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: focused ? accent : Colors.white12,
              width: focused ? 2.0 : 1.0,
            ),
          ),
          child: Icon(
            icon,
            size: 19,
            color: focused ? accent : Colors.white70,
          ),
        ),
      ),
    );
  }
}

class _PrimaryPillButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color fillColor;
  final Color foregroundColor;
  final VoidCallback onTap;

  const _PrimaryPillButton({
    required this.label,
    this.icon,
    required this.fillColor,
    required this.foregroundColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: fillColor.withValues(alpha: focused ? 1.0 : 0.90),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused ? Colors.white : fillColor,
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: foregroundColor),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                color: foregroundColor,
                fontSize: FloxTypography.subtitleSize,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetadataProviderCard extends StatelessWidget {
  final String providerLabel;
  final VoidCallback onTap;

  const _MetadataProviderCard({
    required this.providerLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const coral = Color(0xFFF43F5E);
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: focused ? kFloxTvFocusFill : const Color(0xFF111520),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: focused ? coral : coral.withValues(alpha: 0.35),
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: coral.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: coral.withValues(alpha: 0.45)),
              ),
              child: const Icon(
                Icons.auto_awesome_rounded,
                size: 20,
                color: coral,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'Metadata provider',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: coral.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'META',
                          style: TextStyle(
                            color: coral,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Used to enrich details from Trakt, Simkl and MDBList.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.68),
                      fontSize: FloxTypography.subtitleSize,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF171E2E),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: focused ? coral : Colors.white12,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    providerLabel,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.subtitleSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: Colors.white70,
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

class _DebrifyAddonCard extends StatelessWidget {
  final FloxExtensionItem item;
  final bool isInstalling;
  final VoidCallback onTapCard;
  final VoidCallback onActionTap;
  final VoidCallback? onRemoveTap;

  const _DebrifyAddonCard({
    required this.item,
    required this.isInstalling,
    required this.onTapCard,
    required this.onActionTap,
    this.onRemoveTap,
  });

  @override
  Widget build(BuildContext context) {
    const purple = Color(0xFF8B5CF6);
    const mint = Color(0xFF34D399);
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    final mediaTypesText = item.types.isNotEmpty
        ? item.types.join(' • ')
        : item.categoryLabel;
    final badges = item.badges.isNotEmpty
        ? item.badges.take(3).toList()
        : const <String>['STREAMS'];

    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(16),
      onTap: onTapCard,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: focused ? kFloxTvFocusFill : const Color(0xFF111520),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: focused
                ? accent
                : (item.isInstalled && item.isEnabled
                    ? purple.withValues(alpha: 0.45)
                    : Colors.white12),
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: purple.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: purple.withValues(alpha: 0.35)),
              ),
              child: const Icon(
                Icons.extension_rounded,
                size: 21,
                color: purple,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.bodyTitleSize,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.version.startsWith('v')
                              ? item.version
                              : 'v${item.version}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (item.needsDebrid &&
                          FloxSettingsStore.activeDebrid != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: mint.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            FloxSettingsStore.activeDebrid!.badgeCode,
                            style: const TextStyle(
                              color: mint,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        mediaTypesText,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.56),
                          fontSize: FloxTypography.badgeSize,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      for (final badge in badges)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: purple.withValues(alpha: 0.20),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: purple.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            badge.toUpperCase(),
                            style: const TextStyle(
                              color: Color(0xFFC4B5FD),
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    item.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: FloxTypography.subtitleSize,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloxTvFocusable(
                  borderRadius: BorderRadius.circular(20),
                  onTap: onActionTap,
                  builder: (_, btnFocused) {
                    if (!item.isInstalled) {
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: btnFocused
                              ? mint
                              : mint.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: btnFocused ? Colors.white : mint,
                            width: btnFocused ? 2.0 : 1.0,
                          ),
                        ),
                        child: isInstalling
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                'Install',
                                style: TextStyle(
                                  color: btnFocused ? Colors.black : mint,
                                  fontSize: FloxTypography.subtitleSize,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                      );
                    }

                    final isOn = item.isEnabled;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: isOn
                            ? purple.withValues(alpha: btnFocused ? 1.0 : 0.88)
                            : Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: btnFocused
                              ? Colors.white
                              : (isOn ? purple : Colors.white24),
                          width: btnFocused ? 2.0 : 1.0,
                        ),
                      ),
                      child: Text(
                        isOn ? 'Installed • ON' : 'Installed • OFF',
                        style: TextStyle(
                          color: isOn ? Colors.white : Colors.white60,
                          fontSize: FloxTypography.subtitleSize,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    );
                  },
                ),
                if (item.isInstalled && onRemoveTap != null) ...[
                  const SizedBox(width: 8),
                  FloxTvFocusable(
                    borderRadius: BorderRadius.circular(18),
                    onTap: onRemoveTap!,
                    builder: (_, rmFocused) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: rmFocused
                            ? const Color(0xFFEF4444)
                            : const Color(0xFFEF4444).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: rmFocused
                              ? Colors.white
                              : const Color(0xFFEF4444).withValues(alpha: 0.65),
                          width: rmFocused ? 2.0 : 1.0,
                        ),
                      ),
                      child: Text(
                        'Remove',
                        style: TextStyle(
                          color: rmFocused
                              ? Colors.white
                              : const Color(0xFFFCA5A5),
                          fontSize: FloxTypography.subtitleSize,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'addons_screen.dart';
import 'changelog_data.dart';
import 'flox_logo.dart';
import 'flox_media_engine.dart';
import 'flox_platform_io.dart' as flox_io;
import 'flox_typography.dart';
import 'flox_version_service.dart';
import 'omia_guide_screen.dart';
import 'profile_storage.dart';
import 'services/update_service.dart';
import 'settings_screen.dart';
import 'settings_theme_store.dart';
import 'tv_focus.dart';

class _PaneSectionHeader extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String? subtitle;

  const _PaneSectionHeader({
    required this.eyebrow,
    required this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow,
          style: TextStyle(
            color: accent,
            fontSize: FloxTypography.badgeSize,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: FloxTypography.sectionHeaderSize,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            subtitle!,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.56),
              fontSize: FloxTypography.subtitleSize,
            ),
          ),
        ],
      ],
    );
  }
}

class _PaneActionRow extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? trailingValue;
  final Color? accentOverride;
  final FocusNode? focusNode;
  final VoidCallback onTap;

  const _PaneActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailingValue,
    this.accentOverride,
    this.focusNode,
    required this.onTap,
  });

  @override
  State<_PaneActionRow> createState() => _PaneActionRowState();
}

class _PaneActionRowState extends State<_PaneActionRow> {
  FocusNode? _internalFocusNode;
  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_internalFocusNode ??= FocusNode());

  @override
  void dispose() {
    _internalFocusNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent =
        widget.accentOverride ?? FloxExtendedSettingsStore.effectiveAccent;
    return FloxTvFocusable(
      focusNode: _effectiveFocusNode,
      onTap: widget.onTap,
      builder: (context, focused) => AnimatedScale(
        duration: const Duration(milliseconds: 120),
        scale: focused ? 1.02 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: focused
                ? const Color(0xFF1A2639)
                : const Color(0xEB141923),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: focused ? const Color(0xFF00E5FF) : Colors.white24,
              width: focused ? 2.5 : 1.5,
            ),
            boxShadow: focused
                ? [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: focused
                    ? accent.withValues(alpha: 0.2)
                    : Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                widget.icon,
                size: 16,
                color: focused ? accent : Colors.white70,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    widget.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.56),
                      fontSize: FloxTypography.subtitleSize,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.trailingValue != null &&
                widget.trailingValue!.isNotEmpty) ...[
              const SizedBox(width: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF090B10),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: focused ? accent.withValues(alpha: 0.6) : Colors.white12,
                  ),
                ),
                child: Text(
                  widget.trailingValue!,
                  style: TextStyle(
                    color: focused ? accent : Colors.white,
                    fontSize: FloxTypography.subtitleSize,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 17,
              color: focused ? accent : Colors.white38,
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _PaneToggleRow extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final bool autofocus;
  final ValueChanged<bool> onChanged;

  const _PaneToggleRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    this.autofocus = false,
    required this.onChanged,
  });

  @override
  State<_PaneToggleRow> createState() => _PaneToggleRowState();
}

class _PaneToggleRowState extends State<_PaneToggleRow> {
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    return FloxTvFocusable(
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      onTap: () => widget.onChanged(!widget.value),
      builder: (context, focused) => AnimatedScale(
        duration: const Duration(milliseconds: 120),
        scale: focused ? 1.02 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: focused
                ? const Color(0xFF1A2639)
                : const Color(0xEB141923),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: focused ? const Color(0xFF00E5FF) : Colors.white24,
              width: focused ? 2.5 : 1.5,
            ),
            boxShadow: focused
                ? [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
        child: Row(
          children: [
            Icon(
              widget.icon,
              size: 17,
              color: focused || widget.value ? accent : Colors.white54,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    widget.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.56),
                      fontSize: FloxTypography.subtitleSize,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: widget.value
                    ? accent.withValues(alpha: 0.18)
                    : Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: widget.value ? accent : Colors.white24,
                ),
              ),
              child: Text(
                widget.value ? 'ON' : 'OFF',
                style: TextStyle(
                  color: widget.value ? accent : Colors.white,
                  fontSize: FloxTypography.badgeSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _PanePickerRow<T> extends StatefulWidget {
  final FocusNode? focusNode;
  final IconData icon;
  final String title;
  final String subtitle;
  final T currentValue;
  final String displayValue;
  final List<FloxTvOption<T>> options;
  final ValueChanged<T> onSelected;

  const _PanePickerRow({
    this.focusNode,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.currentValue,
    required this.displayValue,
    required this.options,
    required this.onSelected,
  });

  @override
  State<_PanePickerRow<T>> createState() => _PanePickerRowState<T>();
}

class _PanePickerRowState<T> extends State<_PanePickerRow<T>> {
  FocusNode? _ownedFocusNode;
  FocusNode get _focusNode => widget.focusNode ?? (_ownedFocusNode ??= FocusNode());

  @override
  void dispose() {
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    return FloxTvFocusable(
      focusNode: _focusNode,
      onTap: () async {
        final chosen = await showFloxTvPickerModal<T>(
          context: context,
          title: widget.title,
          currentValue: widget.currentValue,
          returnFocusNode: _focusNode,
          options: widget.options,
        );
        if (chosen != null) {
          widget.onSelected(chosen);
        }
      },
      builder: (context, focused) => AnimatedScale(
        duration: const Duration(milliseconds: 120),
        scale: focused ? 1.02 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: focused
                ? const Color(0xFF1A2639)
                : const Color(0xEB141923),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: focused ? const Color(0xFF00E5FF) : Colors.white24,
              width: focused ? 2.5 : 1.5,
            ),
            boxShadow: focused
                ? [
                    BoxShadow(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
        child: Row(
          children: [
            Icon(
              widget.icon,
              size: 17,
              color: focused ? accent : Colors.white70,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    widget.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.56),
                      fontSize: FloxTypography.subtitleSize,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF090B10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: focused ? accent : Colors.white12,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.displayValue,
                    style: TextStyle(
                      color: focused ? accent : Colors.white,
                      fontSize: FloxTypography.subtitleSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 15,
                    color: focused ? accent : Colors.white,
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

void _saveExtended() {
  FloxExtendedSettingsStore.notifyChanged();
  FloxProfileStorage.saveExtendedSettings();
  FloxProfileStorage.saveConnections();
}

// =========================================================================
// SEC 8: METADATA PANE
// =========================================================================
class FloxMetadataPane extends StatefulWidget {
  final VoidCallback onEditTmdbKey;

  const FloxMetadataPane({
    super.key,
    required this.onEditTmdbKey,
  });

  @override
  State<FloxMetadataPane> createState() => _FloxMetadataPaneState();
}

class _FloxMetadataPaneState extends State<FloxMetadataPane> {
  static const List<String> _knownCatalogMetadataProviders = [
    'Cinemeta',
    'Fenix Plus',
    'Flix-Streams',
    'Flix-Streams Free',
    'FrostStream',
    'Iracemaflix',
    'M3U/EPG TV Addon',
    'More Like This',
    'PenguPlay',
    'Sports Streams',
    'Stremboxd',
    'Stremio IPTV by dexter21767',
    'StremVerse',
    'The Movie Database Addon',
    'ThePirateBay Catalog',
    'TorrentClaw',
    'Tvvio',
    'TvVoo | ElfHosted',
    'Watchio.live TV',
    'yastream',
    'YouTubio | ElfHosted',
  ];

  bool _inMetadataDetail = false;
  final FocusNode _entryMetaFocus = FocusNode(debugLabel: 'meta_entry_row');
  final FocusNode _detailBackFocus = FocusNode(debugLabel: 'meta_detail_back');

  @override
  void initState() {
    super.initState();
    FloxTvBackCoordinator.register(_handleMetadataBack);
  }

  @override
  void dispose() {
    FloxTvBackCoordinator.unregister(_handleMetadataBack);
    _entryMetaFocus.dispose();
    _detailBackFocus.dispose();
    super.dispose();
  }

  bool _handleMetadataBack() {
    if (!mounted || !_inMetadataDetail) return false;
    _exitMetadataDetail();
    return true;
  }

  List<String> _buildProviderList({
    bool includeImdb = false,
    bool includeTvMaze = false,
    bool recommendationsOnly = false,
  }) {
    if (recommendationsOnly) {
      return const ['Current behaviour', 'TMDB'];
    }
    final seen = <String>{};
    final out = <String>[];
    void addUnique(String name) {
      final clean = name.trim();
      if (clean.isEmpty) return;
      if (seen.add(clean.toLowerCase())) {
        out.add(clean);
      }
    }

    addUnique('Current behaviour');
    addUnique('TMDB');
    if (includeImdb) addUnique('IMDb');
    if (includeTvMaze) addUnique('TVMaze');

    for (final addon in AddonsRegistry.sharedStremioAddons) {
      if (addon.isInstalled || addon.isEnabled) {
        addUnique(addon.name);
      }
    }
    for (final builtIn in _knownCatalogMetadataProviders) {
      addUnique(builtIn);
    }
    return out;
  }

  Future<void> _showMetadataRadioModal({
    required String title,
    required String currentValue,
    required List<String> options,
    required ValueChanged<String> onSelected,
  }) async {
    final returnNode = FocusManager.instance.primaryFocus;
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    final picked = await showFloxDialogWithFocusRestore<String>(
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
                  width: 440,
                  constraints: const BoxConstraints(maxHeight: 540),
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
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.sectionHeaderSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white54,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: options.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (_, idx) {
                            final opt = options[idx];
                            final selected =
                                opt.toLowerCase() == currentValue.toLowerCase();
                            return FloxTvFocusable(
                              autofocus: selected ||
                                  (idx == 0 &&
                                      !options.any((e) =>
                                          e.toLowerCase() ==
                                          currentValue.toLowerCase())),
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => Navigator.pop(ctx, opt),
                              builder: (_, focused) => AnimatedContainer(
                                duration: const Duration(milliseconds: 110),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: focused
                                      ? FloxExtendedSettingsStore
                                          .effectiveFocusFill
                                      : (selected
                                          ? accent.withValues(alpha: 0.1)
                                          : const Color(0xFF0E131F)),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: focused
                                        ? accent
                                        : (selected
                                            ? accent.withValues(alpha: 0.45)
                                            : Colors.white12),
                                    width: focused ? 2.0 : 1.0,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      selected
                                          ? Icons.radio_button_checked_rounded
                                          : Icons
                                              .radio_button_unchecked_rounded,
                                      size: 18,
                                      color: selected
                                          ? accent
                                          : (focused ? accent : Colors.white38),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        opt,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize:
                                              FloxTypography.bodyTitleSize,
                                          fontWeight: selected
                                              ? FontWeight.w800
                                              : FontWeight.w600,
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
          ),
        ),
      ),
    );
    if (returnNode != null && returnNode.canRequestFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (returnNode.canRequestFocus) returnNode.requestFocus();
      });
    }
    if (picked != null && mounted) {
      onSelected(picked);
      _saveExtended();
    }
  }

  String _watchCodeForCountry(String country) {
    switch (country) {
      case 'India':
        return 'IN';
      case 'United Kingdom':
        return 'GB';
      case 'Canada':
        return 'CA';
      case 'Australia':
        return 'AU';
      case 'Germany':
        return 'DE';
      case 'Japan':
        return 'JP';
      default:
        return 'US';
    }
  }

  Widget _buildSectionSubheading(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8, left: 2),
      child: Text(
        text,
        style: TextStyle(
          color: FloxExtendedSettingsStore.effectiveAccent,
          fontSize: FloxTypography.subtitleSize,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildRadioSettingRow({
    required IconData icon,
    required String title,
    String? subtitle,
    required String value,
    required VoidCallback onTap,
    bool disabled = false,
  }) {
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    return FloxTvFocusable(
      onTap: disabled
          ? () {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(
                    backgroundColor: Color(0xFF162032),
                    content: Text('Select TMDB for trailers to change this.'),
                  ),
                );
            }
          : onTap,
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 115),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: focused
              ? FloxExtendedSettingsStore.effectiveFocusFill
              : FloxExtendedSettingsStore.effectiveSurface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: focused ? accent : Colors.white12,
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 17,
              color: disabled
                  ? Colors.white30
                  : (focused ? accent : Colors.white70),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: disabled ? Colors.white54 : Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.52),
                        fontSize: FloxTypography.subtitleSize,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF090B10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: focused ? accent.withValues(alpha: 0.65) : Colors.white12,
                ),
              ),
              child: Text(
                value,
                style: TextStyle(
                  color: disabled
                      ? Colors.white38
                      : (focused ? accent : Colors.white),
                  fontSize: FloxTypography.subtitleSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 17,
              color: focused ? accent : Colors.white38,
            ),
          ],
        ),
      ),
    );
  }

  void _exitMetadataDetail() {
    if (!_inMetadataDetail) return;
    setState(() => _inMetadataDetail = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_entryMetaFocus.canRequestFocus) {
        _entryMetaFocus.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasTmdbKey = FloxSettingsStore.tmdbApiKey.trim().isNotEmpty;
    final keyText = FloxSettingsStore.tmdbApiKey.trim();
    final keyPreview = hasTmdbKey
        ? (keyText.length > 8
            ? 'Active (${keyText.substring(0, 4)}...${keyText.substring(keyText.length - 4)})'
            : 'Active')
        : 'Missing';

    if (!_inMetadataDetail) {
      return FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: ListView(
          padding: const EdgeInsets.only(right: 6, bottom: 28),
          children: [
            const _PaneSectionHeader(
              eyebrow: 'METADATA',
              title: 'Choose your metadata.',
              subtitle:
                  'Choose providers for title information, artwork and trailers, and set your preferred languages.',
            ),
            const SizedBox(height: 16),
            FloxTvFocusable(
              focusNode: _entryMetaFocus,
              autofocus: true,
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                setState(() => _inMetadataDetail = true);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_detailBackFocus.canRequestFocus) {
                    _detailBackFocus.requestFocus();
                  }
                });
              },
              builder: (_, focused) {
                final accent = FloxExtendedSettingsStore.effectiveAccent;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: focused
                        ? FloxExtendedSettingsStore.effectiveFocusFill
                        : FloxExtendedSettingsStore.effectiveSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: focused ? accent : Colors.white12,
                      width: focused ? 2.0 : 1.0,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          Icons.tune_rounded,
                          size: 18,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Metadata',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.sectionHeaderSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Providers, artwork, languages & discovery',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.6),
                                fontSize: FloxTypography.bodyTitleSize,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: focused ? accent : Colors.white54,
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            _PaneActionRow(
              icon: Icons.key_rounded,
              title: 'TMDB API Key',
              subtitle: hasTmdbKey
                  ? 'Configured • Actor portraits, clearlogos, studios, creators & reviews active'
                  : 'Tap to enter your TMDB v3 API key or sync via OmiaTV Companion',
              trailingValue: keyPreview,
              onTap: widget.onEditTmdbKey,
            ),
          ],
        ),
      );
    }

    final trailersIsTmdb =
        FloxExtendedSettingsStore.metaTrailersProvider == 'TMDB';
    final langOptions = const [
      'English',
      'English (UK)',
      'Hindi',
      'Spanish',
      'French',
      'German',
      'Japanese',
      'Korean',
    ];
    final artworkLangOptions = const [
      'Same as metadata',
      'English',
      'Hindi',
      'Spanish',
      'French',
      'German',
      'Japanese',
      'Korean',
      'No language (textless)',
    ];
    final regionOptions = const [
      'United States',
      'India',
      'United Kingdom',
      'Canada',
      'Australia',
      'Germany',
      'Japan',
    ];

    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
          _exitMetadataDetail();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(right: 6, bottom: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  FloxTvFocusable(
                    focusNode: _detailBackFocus,
                    borderRadius: BorderRadius.circular(10),
                    onTap: _exitMetadataDetail,
                    builder: (_, focused) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: focused
                            ? FloxExtendedSettingsStore.effectiveFocusFill
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: focused
                              ? FloxExtendedSettingsStore.effectiveAccent
                              : Colors.white12,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.arrow_back_rounded,
                            size: 17,
                            color: focused
                                ? FloxExtendedSettingsStore.effectiveAccent
                                : Colors.white,
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'Metadata',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.sectionHeaderSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Choose who supplies each part of a title. Current behaviour keeps your existing setup. These choices do not change playback or watched progress.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: FloxTypography.subtitleSize,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              _buildRadioSettingRow(
                icon: Icons.title_rounded,
                title: 'Titles and descriptions',
                value: FloxExtendedSettingsStore.metaCoreProvider,
                onTap: () => _showMetadataRadioModal(
                  title: 'Titles and descriptions',
                  currentValue: FloxExtendedSettingsStore.metaCoreProvider,
                  options: _buildProviderList(),
                  onSelected: (v) => setState(
                    () => FloxExtendedSettingsStore.metaCoreProvider = v,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildRadioSettingRow(
                icon: Icons.portrait_rounded,
                title: 'Posters',
                value: FloxExtendedSettingsStore.metaPosterProvider,
                onTap: () => _showMetadataRadioModal(
                  title: 'Posters',
                  currentValue: FloxExtendedSettingsStore.metaPosterProvider,
                  options: _buildProviderList(),
                  onSelected: (v) => setState(
                    () => FloxExtendedSettingsStore.metaPosterProvider = v,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildRadioSettingRow(
                icon: Icons.wallpaper_rounded,
                title: 'Backdrops and logos',
                value: FloxExtendedSettingsStore.metaBackdropProvider,
                onTap: () => _showMetadataRadioModal(
                  title: 'Backdrops and logos',
                  currentValue: FloxExtendedSettingsStore.metaBackdropProvider,
                  options: _buildProviderList(),
                  onSelected: (v) => setState(() {
                    FloxExtendedSettingsStore.metaBackdropProvider = v;
                    FloxExtendedSettingsStore.metaLogoProvider = v;
                  }),
                ),
              ),
              const SizedBox(height: 8),
              _buildRadioSettingRow(
                icon: Icons.people_outline_rounded,
                title: 'Cast and crew',
                value: FloxExtendedSettingsStore.metaCastProvider,
                onTap: () => _showMetadataRadioModal(
                  title: 'Cast and crew',
                  currentValue: FloxExtendedSettingsStore.metaCastProvider,
                  options: _buildProviderList(includeImdb: true),
                  onSelected: (v) => setState(
                    () => FloxExtendedSettingsStore.metaCastProvider = v,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildRadioSettingRow(
                icon: Icons.view_list_rounded,
                title: 'Episode descriptions',
                value: FloxExtendedSettingsStore.metaEpisodesProvider,
                onTap: () => _showMetadataRadioModal(
                  title: 'Episode descriptions',
                  currentValue: FloxExtendedSettingsStore.metaEpisodesProvider,
                  options: _buildProviderList(),
                  onSelected: (v) => setState(
                    () => FloxExtendedSettingsStore.metaEpisodesProvider = v,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildRadioSettingRow(
                icon: Icons.photo_library_outlined,
                title: 'Episode artwork',
                value: FloxExtendedSettingsStore.metaEpisodeArtworkProvider,
                onTap: () => _showMetadataRadioModal(
                  title: 'Episode artwork',
                  currentValue:
                      FloxExtendedSettingsStore.metaEpisodeArtworkProvider,
                  options: _buildProviderList(includeTvMaze: true),
                  onSelected: (v) => setState(
                    () => FloxExtendedSettingsStore.metaEpisodeArtworkProvider = v,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildRadioSettingRow(
                icon: Icons.movie_creation_outlined,
                title: 'Trailers',
                value: FloxExtendedSettingsStore.metaTrailersProvider,
                onTap: () => _showMetadataRadioModal(
                  title: 'Trailers',
                  currentValue: FloxExtendedSettingsStore.metaTrailersProvider,
                  options: _buildProviderList(),
                  onSelected: (v) => setState(
                    () => FloxExtendedSettingsStore.metaTrailersProvider = v,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildRadioSettingRow(
                icon: Icons.recommend_outlined,
                title: 'Recommendations',
                value: FloxExtendedSettingsStore.metaRecommendationsProvider,
                onTap: () => _showMetadataRadioModal(
                  title: 'Recommendations',
                  currentValue:
                      FloxExtendedSettingsStore.metaRecommendationsProvider,
                  options: _buildProviderList(recommendationsOnly: true),
                  onSelected: (v) => setState(
                    () => FloxExtendedSettingsStore.metaRecommendationsProvider = v,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _PaneToggleRow(
                icon: Icons.swap_horiz_rounded,
                title: 'Use other sources when unavailable',
                subtitle:
                    'Allow fallback when your selected provider has no information.',
                value: FloxExtendedSettingsStore.metaUseOtherSourcesFallback,
                onChanged: (v) {
                  setState(
                    () => FloxExtendedSettingsStore.metaUseOtherSourcesFallback =
                        v,
                  );
                  _saveExtended();
                },
              ),
              _buildSectionSubheading('TMDB language and region'),
              _buildRadioSettingRow(
                icon: Icons.translate_rounded,
                title: 'Metadata language',
                value: FloxExtendedSettingsStore.metaLanguage,
                onTap: () => _showMetadataRadioModal(
                  title: 'Metadata language',
                  currentValue: FloxExtendedSettingsStore.metaLanguage,
                  options: langOptions,
                  onSelected: (v) => setState(
                    () => FloxExtendedSettingsStore.metaLanguage = v,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildRadioSettingRow(
                icon: Icons.image_outlined,
                title: 'Artwork language',
                value: FloxExtendedSettingsStore.metaArtworkLanguage,
                onTap: () => _showMetadataRadioModal(
                  title: 'Artwork language',
                  currentValue: FloxExtendedSettingsStore.metaArtworkLanguage,
                  options: artworkLangOptions,
                  onSelected: (v) => setState(
                    () => FloxExtendedSettingsStore.metaArtworkLanguage = v,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildRadioSettingRow(
                icon: Icons.subtitles_outlined,
                title: 'Trailer language',
                subtitle: trailersIsTmdb
                    ? 'Preferred audio & caption language for TMDB trailers.'
                    : 'Select TMDB for trailers to change this.',
                value: FloxExtendedSettingsStore.metaTrailerLanguage,
                disabled: !trailersIsTmdb,
                onTap: () => _showMetadataRadioModal(
                  title: 'Trailer language',
                  currentValue: FloxExtendedSettingsStore.metaTrailerLanguage,
                  options: artworkLangOptions,
                  onSelected: (v) => setState(
                    () => FloxExtendedSettingsStore.metaTrailerLanguage = v,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildRadioSettingRow(
                icon: Icons.public_rounded,
                title: 'Country / region',
                value: FloxExtendedSettingsStore.metaCountryRegion,
                onTap: () => _showMetadataRadioModal(
                  title: 'Country / region',
                  currentValue: FloxExtendedSettingsStore.metaCountryRegion,
                  options: regionOptions,
                  onSelected: (v) => setState(() {
                    FloxExtendedSettingsStore.metaCountryRegion = v;
                    FloxSettingsStore.watchRegion = _watchCodeForCountry(v);
                  }),
                ),
              ),
              _buildSectionSubheading('Optional features'),
              _PaneToggleRow(
                icon: Icons.collections_bookmark_outlined,
                title: 'Franchise collections',
                subtitle: 'Group sequels, prequels & universes cleanly',
                value: FloxExtendedSettingsStore.metaOptFranchiseCollections,
                onChanged: (v) {
                  setState(
                    () => FloxExtendedSettingsStore.metaOptFranchiseCollections = v,
                  );
                  _saveExtended();
                },
              ),
              const SizedBox(height: 8),
              _PaneToggleRow(
                icon: Icons.badge_outlined,
                title: 'Actor and director pages',
                subtitle: 'Interactive cast & filmmaker filmography sheets',
                value: FloxExtendedSettingsStore.metaOptActorDirectorPages,
                onChanged: (v) {
                  setState(
                    () => FloxExtendedSettingsStore.metaOptActorDirectorPages = v,
                  );
                  _saveExtended();
                },
              ),
              const SizedBox(height: 8),
              _PaneToggleRow(
                icon: Icons.business_rounded,
                title: 'Studio and network browsing',
                subtitle: 'Explore titles by network & production studio',
                value: FloxExtendedSettingsStore.metaOptStudioNetworkBrowsing,
                onChanged: (v) {
                  setState(
                    () => FloxExtendedSettingsStore.metaOptStudioNetworkBrowsing = v,
                  );
                  _saveExtended();
                },
              ),
              const SizedBox(height: 8),
              _PaneToggleRow(
                icon: Icons.live_tv_outlined,
                title: 'Where to watch',
                subtitle: 'Regional subscription, rent & buy availability',
                value: FloxExtendedSettingsStore.metaOptWhereToWatch,
                onChanged: (v) {
                  setState(
                    () => FloxExtendedSettingsStore.metaOptWhereToWatch = v,
                  );
                  _saveExtended();
                },
              ),
              const SizedBox(height: 8),
              _PaneToggleRow(
                icon: Icons.explore_outlined,
                title: 'TMDB discovery',
                subtitle: 'Include TMDB curated rails in Discover & Explore',
                value: FloxExtendedSettingsStore.metaOptTmdbDiscovery,
                onChanged: (v) {
                  setState(
                    () => FloxExtendedSettingsStore.metaOptTmdbDiscovery = v,
                  );
                  _saveExtended();
                },
              ),
              const SizedBox(height: 14),
              _PaneActionRow(
                icon: Icons.restart_alt_rounded,
                title: 'Restore defaults',
                subtitle: 'Reset all Metadata providers & options to OmiaTV defaults',
                accentOverride: const Color(0xFFF43F5E),
                onTap: () {
                  setState(() {
                    FloxExtendedSettingsStore.restoreMetadataDefaults();
                    FloxSettingsStore.watchRegion = 'US';
                    FloxSettingsStore.fetchClearLogos = true;
                    FloxSettingsStore.fetchCastPortraits = true;
                  });
                  _saveExtended();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      backgroundColor: Color(0xFF162032),
                      content: Text('Metadata settings restored to defaults'),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        ),
      );
  }
}

// =========================================================================
// SEC 9: APPEARANCE PANE (7 FLOX LOOKS + ADVANCED TOKEN EDITOR + LAYOUTS)
// =========================================================================
class FloxAppearancePane extends StatefulWidget {
  const FloxAppearancePane({super.key});

  @override
  State<FloxAppearancePane> createState() => _FloxAppearancePaneState();
}

class _FloxAppearancePaneState extends State<FloxAppearancePane> {
  String _view = 'hub'; // 'hub' | 'looks' | 'advanced'
  final FocusNode _activeLookFocus = FocusNode(debugLabel: 'app_active_look');
  final FocusNode _advancedRowFocus = FocusNode(debugLabel: 'app_advanced_row');
  String _lastOpenedSubView = 'looks';

  @override
  void initState() {
    super.initState();
    FloxTvBackCoordinator.register(_handleBack);
  }

  @override
  void dispose() {
    FloxTvBackCoordinator.unregister(_handleBack);
    _activeLookFocus.dispose();
    _advancedRowFocus.dispose();
    super.dispose();
  }

  bool _handleBack() {
    if (!mounted || _view == 'hub') return false;
    final from = _view;
    setState(() => _view = 'hub');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = from == 'advanced' ? _advancedRowFocus : _activeLookFocus;
      if (target.canRequestFocus) target.requestFocus();
    });
    return true;
  }

  Future<void> _pickTokenColor({
    required String label,
    required int? currentColorValue,
    required Color fallbackColor,
    required ValueChanged<int?> onPicked,
  }) async {
    final chosen = await showFloxTvPickerModal<int>(
      context: context,
      title: 'Token • $label',
      currentValue: currentColorValue ?? fallbackColor.toARGB32(),
      options: const [
        FloxTvOption(value: 0xFF090B10, label: 'Midnight Deep (#090B10)'),
        FloxTvOption(value: 0xFF000000, label: 'Pure OLED Black (#000000)'),
        FloxTvOption(value: 0xFF111520, label: 'Slate Surface (#111520)'),
        FloxTvOption(value: 0xFF162032, label: 'Deep Ocean Focus (#162032)'),
        FloxTvOption(value: 0xFF38BDF8, label: 'OmiaTV Cyan Accent (#38BDF8)'),
        FloxTvOption(value: 0xFFF43F5E, label: 'OmiaTV Crimson Accent (#F43F5E)'),
        FloxTvOption(value: 0xFF34D399, label: 'Emerald Accent (#34D399)'),
        FloxTvOption(value: 0xFFFBBF24, label: 'Amber Gold Accent (#FBBF24)'),
        FloxTvOption(value: 0xFFA78BFA, label: 'Ultraviolet Accent (#A78BFA)'),
        FloxTvOption(value: 0xFFF8FAFC, label: 'Crisp White (#F8FAFC)'),
      ],
    );
    if (chosen != null && mounted) {
      setState(() => onPicked(chosen));
      _saveExtended();
    }
  }

  Future<void> _pickStringChoice({
    required String title,
    required String current,
    required List<String> choices,
    required ValueChanged<String> onSelected,
  }) async {
    final chosen = await showFloxTvPickerModal<String>(
      context: context,
      title: title,
      currentValue: current,
      options: [
        for (final c in choices) FloxTvOption(value: c, label: c),
      ],
    );
    if (chosen != null && mounted) {
      setState(() => onSelected(chosen));
      _saveExtended();
    }
  }

  Widget _groupHeader(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 7, left: 2),
      child: Text(
        text,
        style: TextStyle(
          color: FloxExtendedSettingsStore.effectiveAccent,
          fontSize: FloxTypography.badgeSize,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _subHeader(String title, {bool autofocus = false}) {
    return Row(
      children: [
        FloxTvFocusable(
          autofocus: autofocus,
          borderRadius: BorderRadius.circular(10),
          onTap: _handleBack,
          builder: (_, focused) => AnimatedScale(
            duration: const Duration(milliseconds: 110),
            scale: focused ? 1.05 : 1.0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: focused
                    ? const Color(0xFF1A2639)
                    : const Color(0xEB141923),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: focused ? const Color(0xFF00E5FF) : Colors.white24,
                  width: focused ? 2.5 : 1.5,
                ),
                boxShadow: focused
                    ? [
                        BoxShadow(
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                          blurRadius: 12,
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.arrow_back_rounded,
                    size: 17,
                    color: focused ? const Color(0xFF00E5FF) : Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.sectionHeaderSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _lookSwatchBars(FloxLookPreset look) {
    final bars = [
      look.background,
      look.surface,
      look.accent,
      look.secondaryAccent,
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final c in bars)
          Container(
            width: 7,
            height: 28,
            margin: const EdgeInsets.only(left: 4),
            decoration: BoxDecoration(
              color: c,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: Colors.white24, width: 0.6),
            ),
          ),
      ],
    );
  }

  Widget _buildLooksScreen() {
    final current = FloxExtendedSettingsStore.currentPreset;
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    return ListView(
      padding: const EdgeInsets.only(right: 6, bottom: 28),
      children: [
        _subHeader('Looks'),
        const SizedBox(height: 12),
        for (final look in FloxExtendedSettingsStore.lookPresets) ...[
          FloxTvFocusable(
            autofocus: look.id == current.id,
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              setState(() => FloxExtendedSettingsStore.selectLook(look.id));
              _saveExtended();
            },
            builder: (_, focused) {
              final selected = look.id == current.id;
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: focused ? look.focusFill : look.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: focused
                        ? accent
                        : (selected
                            ? look.accent.withValues(alpha: 0.6)
                            : Colors.white12),
                    width: focused ? 2.0 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    _lookSwatchBars(look),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            look.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            look.tagline,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.58),
                              fontSize: FloxTypography.subtitleSize,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (selected)
                      Icon(Icons.check_circle_rounded, size: 18, color: look.accent),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.tune_rounded,
          title: 'Advanced',
          subtitle: 'Colour, shape, motion — one token at a time',
          onTap: () => setState(() => _view = 'advanced'),
        ),
      ],
    );
  }

  Widget _buildAdvancedTokensScreen() {
    final current = FloxExtendedSettingsStore.currentPreset;
    String hexOf(Color c) =>
        '#${c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase().substring(2)}';

    return SingleChildScrollView(
      padding: const EdgeInsets.only(right: 6, bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _subHeader('Advanced', autofocus: true),
        const SizedBox(height: 12),
        _PaneActionRow(
          icon: Icons.restart_alt_rounded,
          title: 'Reset everything',
          subtitle: 'Clear all custom token overrides and reset Appearance defaults',
          accentOverride: const Color(0xFFF43F5E),
          onTap: () {
            setState(() => FloxExtendedSettingsStore.resetAppearanceEverything());
            _saveExtended();
          },
        ),
        _groupHeader('COLOUR'),
        _PaneActionRow(
          icon: Icons.color_lens_outlined,
          title: 'Accent',
          subtitle: 'Primary brand highlights & badges',
          trailingValue: hexOf(FloxExtendedSettingsStore.effectiveAccent),
          onTap: () => _pickTokenColor(
            label: 'Accent',
            currentColorValue: FloxExtendedSettingsStore.tokenAccentOverride,
            fallbackColor: current.accent,
            onPicked: (v) => FloxExtendedSettingsStore.tokenAccentOverride = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.center_focus_strong_rounded,
          title: 'Focus',
          subtitle: 'Focused surface fill tint',
          trailingValue: hexOf(FloxExtendedSettingsStore.effectiveFocusFill),
          onTap: () => _pickTokenColor(
            label: 'Focus',
            currentColorValue: FloxExtendedSettingsStore.tokenFocusFillOverride,
            fallbackColor: current.focusFill,
            onPicked: (v) =>
                FloxExtendedSettingsStore.tokenFocusFillOverride = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.linear_scale_rounded,
          title: 'Progress',
          subtitle: 'Seekbar & completion indicator color',
          trailingValue: hexOf(
            FloxExtendedSettingsStore.tokenProgressOverride != null
                ? Color(FloxExtendedSettingsStore.tokenProgressOverride!)
                : current.secondaryAccent,
          ),
          onTap: () => _pickTokenColor(
            label: 'Progress',
            currentColorValue: FloxExtendedSettingsStore.tokenProgressOverride,
            fallbackColor: current.secondaryAccent,
            onPicked: (v) =>
                FloxExtendedSettingsStore.tokenProgressOverride = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.campaign_outlined,
          title: 'Callout',
          subtitle: 'Alerts & notification banner tone',
          trailingValue: hexOf(
            FloxExtendedSettingsStore.tokenCalloutOverride != null
                ? Color(FloxExtendedSettingsStore.tokenCalloutOverride!)
                : current.accent,
          ),
          onTap: () => _pickTokenColor(
            label: 'Callout',
            currentColorValue: FloxExtendedSettingsStore.tokenCalloutOverride,
            fallbackColor: current.accent,
            onPicked: (v) => FloxExtendedSettingsStore.tokenCalloutOverride = v,
          ),
        ),
        _groupHeader('GROUND'),
        _PaneActionRow(
          icon: Icons.format_color_fill_rounded,
          title: 'Background',
          subtitle: 'Root TV canvas background',
          trailingValue: hexOf(FloxExtendedSettingsStore.effectiveBackground),
          onTap: () => _pickTokenColor(
            label: 'Background',
            currentColorValue: FloxExtendedSettingsStore.tokenBgOverride,
            fallbackColor: current.background,
            onPicked: (v) => FloxExtendedSettingsStore.tokenBgOverride = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.text_fields_rounded,
          title: 'Text',
          subtitle: 'Primary foreground text tone',
          trailingValue: hexOf(FloxExtendedSettingsStore.effectiveTextPrimary),
          onTap: () => _pickTokenColor(
            label: 'Text',
            currentColorValue: FloxExtendedSettingsStore.tokenTextOverride,
            fallbackColor: current.textPrimary,
            onPicked: (v) => FloxExtendedSettingsStore.tokenTextOverride = v,
          ),
        ),
        _groupHeader('SHAPE'),
        _PaneActionRow(
          icon: Icons.rounded_corner_rounded,
          title: 'Corners',
          subtitle: 'Card and modal corner radius',
          trailingValue: FloxExtendedSettingsStore.tokenShapeCorners,
          onTap: () => _pickStringChoice(
            title: 'Corners',
            current: FloxExtendedSettingsStore.tokenShapeCorners,
            choices: const ['Sharp', 'Rounded', 'Soft', 'Pill'],
            onSelected: (v) => FloxExtendedSettingsStore.tokenShapeCorners = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.smart_button_rounded,
          title: 'Buttons',
          subtitle: 'Primary & secondary button geometry',
          trailingValue: FloxExtendedSettingsStore.tokenShapeButtons,
          onTap: () => _pickStringChoice(
            title: 'Buttons',
            current: FloxExtendedSettingsStore.tokenShapeButtons,
            choices: const ['Pill', 'Rounded', 'Square'],
            onSelected: (v) => FloxExtendedSettingsStore.tokenShapeButtons = v,
          ),
        ),
        _groupHeader('TYPE'),
        _PaneActionRow(
          icon: Icons.title_rounded,
          title: 'Titles',
          subtitle: 'Hero & section heading weight',
          trailingValue: FloxExtendedSettingsStore.tokenTypeTitles,
          onTap: () => _pickStringChoice(
            title: 'Titles',
            current: FloxExtendedSettingsStore.tokenTypeTitles,
            choices: const ['Bold Display', 'Cinema Editorial', 'Compact TV'],
            onSelected: (v) => FloxExtendedSettingsStore.tokenTypeTitles = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.notes_rounded,
          title: 'Body',
          subtitle: 'Metadata & description readability',
          trailingValue: FloxExtendedSettingsStore.tokenTypeBody,
          onTap: () => _pickStringChoice(
            title: 'Body',
            current: FloxExtendedSettingsStore.tokenTypeBody,
            choices: const ['Clean Sans', 'Large TV', 'High Contrast'],
            onSelected: (v) => FloxExtendedSettingsStore.tokenTypeBody = v,
          ),
        ),
        _groupHeader('FOCUS'),
        _PaneActionRow(
          icon: Icons.highlight_alt_rounded,
          title: 'Cursor',
          subtitle: 'D-pad focus frame style',
          trailingValue: FloxExtendedSettingsStore.tokenFocusCursor,
          onTap: () => _pickStringChoice(
            title: 'Cursor',
            current: FloxExtendedSettingsStore.tokenFocusCursor,
            choices: const ['Glow Ring', 'Crisp Border', 'Solid Pill'],
            onSelected: (v) => FloxExtendedSettingsStore.tokenFocusCursor = v,
          ),
        ),
        _groupHeader('MOTION'),
        _PaneActionRow(
          icon: Icons.animation_rounded,
          title: 'Character',
          subtitle: 'Overall transition curve feel',
          trailingValue: FloxExtendedSettingsStore.tokenMotionCharacter,
          onTap: () => _pickStringChoice(
            title: 'Character',
            current: FloxExtendedSettingsStore.tokenMotionCharacter,
            choices: const ['Fluid', 'Snappy', 'Reduced'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.tokenMotionCharacter = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.login_rounded,
          title: 'Entrances',
          subtitle: 'Screen & modal entrance transitions',
          trailingValue: FloxExtendedSettingsStore.tokenMotionEntrances,
          onTap: () => _pickStringChoice(
            title: 'Entrances',
            current: FloxExtendedSettingsStore.tokenMotionEntrances,
            choices: const ['Fade & Scale', 'Slide', 'Instant'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.tokenMotionEntrances = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.waves_rounded,
          title: 'When idle',
          subtitle: 'Ambient motion while resting on focus',
          trailingValue: FloxExtendedSettingsStore.tokenMotionIdle,
          onTap: () => _pickStringChoice(
            title: 'When idle',
            current: FloxExtendedSettingsStore.tokenMotionIdle,
            choices: const ['Subtle Pulse', 'Static'],
            onSelected: (v) => FloxExtendedSettingsStore.tokenMotionIdle = v,
          ),
        ),
        _groupHeader('SURFACES'),
        _PaneActionRow(
          icon: Icons.layers_outlined,
          title: 'Separation',
          subtitle: 'Card contrast & border layering',
          trailingValue: FloxExtendedSettingsStore.tokenSurfacesSeparation,
          onTap: () => _pickStringChoice(
            title: 'Separation',
            current: FloxExtendedSettingsStore.tokenSurfacesSeparation,
            choices: const ['Glass Borders', 'Tonal Elevation', 'Flat'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.tokenSurfacesSeparation = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.gradient_rounded,
          title: 'Scrims',
          subtitle: 'Hero & player backdrop gradient density',
          trailingValue: FloxExtendedSettingsStore.tokenSurfacesScrims,
          onTap: () => _pickStringChoice(
            title: 'Scrims',
            current: FloxExtendedSettingsStore.tokenSurfacesScrims,
            choices: const ['Deep Cinema', 'Balanced', 'Light'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.tokenSurfacesScrims = v,
          ),
        ),
        _groupHeader('ARTWORK'),
        _PaneActionRow(
          icon: Icons.crop_landscape_rounded,
          title: 'Frames',
          subtitle: 'Poster & landscape card framing',
          trailingValue: FloxExtendedSettingsStore.tokenArtworkFrames,
          onTap: () => _pickStringChoice(
            title: 'Frames',
            current: FloxExtendedSettingsStore.tokenArtworkFrames,
            choices: const ['Bordered', 'Borderless', 'Shadowed'],
            onSelected: (v) => FloxExtendedSettingsStore.tokenArtworkFrames = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.tonality_rounded,
          title: 'Grade',
          subtitle: 'Backdrop tone & saturation',
          trailingValue: FloxExtendedSettingsStore.tokenArtworkGrade,
          onTap: () => _pickStringChoice(
            title: 'Grade',
            current: FloxExtendedSettingsStore.tokenArtworkGrade,
            choices: const ['Balanced', 'Vivid', 'Dimmed'],
            onSelected: (v) => FloxExtendedSettingsStore.tokenArtworkGrade = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.lightbulb_outline_rounded,
          title: 'Room colour',
          subtitle: 'Ambient room backlight tint',
          trailingValue: FloxExtendedSettingsStore.tokenArtworkRoomColor,
          onTap: () => _pickStringChoice(
            title: 'Room colour',
            current: FloxExtendedSettingsStore.tokenArtworkRoomColor,
            choices: const ['Adaptive', 'Neutral', 'Warm'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.tokenArtworkRoomColor = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneToggleRow(
          icon: Icons.auto_fix_high_rounded,
          title: 'Accent from artwork',
          subtitle: 'Sample accent color dynamically from title posters',
          value: FloxExtendedSettingsStore.tokenAccentFromArtwork,
          onChanged: (v) {
            setState(() => FloxExtendedSettingsStore.tokenAccentFromArtwork = v);
            _saveExtended();
          },
        ),
        _groupHeader('TEXTURE'),
        _PaneActionRow(
          icon: Icons.grain_rounded,
          title: 'Film grain',
          subtitle: 'Subtle cinema texture over dark backdrops',
          trailingValue: FloxExtendedSettingsStore.tokenTextureFilmGrain,
          onTap: () => _pickStringChoice(
            title: 'Film grain',
            current: FloxExtendedSettingsStore.tokenTextureFilmGrain,
            choices: const ['Off', 'Subtle', 'Cinema'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.tokenTextureFilmGrain = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.flare_rounded,
          title: 'Sheen',
          subtitle: 'Top edge specular reflection on glass surfaces',
          trailingValue: FloxExtendedSettingsStore.tokenTextureSheen,
          onTap: () => _pickStringChoice(
            title: 'Sheen',
            current: FloxExtendedSettingsStore.tokenTextureSheen,
            choices: const ['Off', 'Subtle', 'Glass'],
            onSelected: (v) => FloxExtendedSettingsStore.tokenTextureSheen = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.vignette_rounded,
          title: 'Vignette',
          subtitle: 'Edge darkening around full-screen canvases',
          trailingValue: FloxExtendedSettingsStore.tokenTextureVignette,
          onTap: () => _pickStringChoice(
            title: 'Vignette',
            current: FloxExtendedSettingsStore.tokenTextureVignette,
            choices: const ['Off', 'Light', 'Medium', 'Strong'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.tokenTextureVignette = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.blur_on_rounded,
          title: 'Focus glow',
          subtitle: 'Ambient bloom around focused TV elements',
          trailingValue: FloxExtendedSettingsStore.tokenTextureFocusGlow,
          onTap: () => _pickStringChoice(
            title: 'Focus glow',
            current: FloxExtendedSettingsStore.tokenTextureFocusGlow,
            choices: const ['Off', 'Soft', 'Radiant'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.tokenTextureFocusGlow = v,
          ),
        ),
        _groupHeader('FEEDBACK'),
        _PaneActionRow(
          icon: Icons.volume_up_outlined,
          title: 'Sound and haptics',
          subtitle: 'Navigation clicks & remote feedback',
          trailingValue: FloxExtendedSettingsStore.tokenFeedbackSoundHaptics,
          onTap: () => _pickStringChoice(
            title: 'Sound and haptics',
            current: FloxExtendedSettingsStore.tokenFeedbackSoundHaptics,
            choices: const ['Off', 'Subtle', 'System'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.tokenFeedbackSoundHaptics = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.hourglass_bottom_rounded,
          title: 'While loading',
          subtitle: 'Placeholder indicator style while fetching catalogs',
          trailingValue: FloxExtendedSettingsStore.tokenFeedbackWhileLoading,
          onTap: () => _pickStringChoice(
            title: 'While loading',
            current: FloxExtendedSettingsStore.tokenFeedbackWhileLoading,
            choices: const ['Shimmer', 'Minimal Spinner', 'Pulse'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.tokenFeedbackWhileLoading = v,
          ),
        ),
      ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_view == 'looks' || _view == 'advanced') {
      return Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
            return _handleBack()
                ? KeyEventResult.handled
                : KeyEventResult.ignored;
          }
          return KeyEventResult.ignored;
        },
        child: _view == 'looks'
            ? _buildLooksScreen()
            : _buildAdvancedTokensScreen(),
      );
    }

    final currentLook = FloxExtendedSettingsStore.currentPreset;
    final accent = FloxExtendedSettingsStore.effectiveAccent;

    return ListView(
      padding: const EdgeInsets.only(right: 6, bottom: 28),
      children: [
        const _PaneSectionHeader(
          eyebrow: 'APPEARANCE',
          title: 'Make the interface feel like yours.',
          subtitle:
              'A Look sets the room. Fine-tune only the controls that matter.',
        ),
        _groupHeader('ACTIVE LOOK'),
        FloxTvFocusable(
          focusNode: _activeLookFocus,
          autofocus: _lastOpenedSubView == 'looks',
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() {
            _lastOpenedSubView = 'looks';
            _view = 'looks';
          }),
          builder: (_, focused) => AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: focused
                  ? FloxExtendedSettingsStore.effectiveFocusFill
                  : currentLook.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: focused ? accent : Colors.white12,
                width: focused ? 2.0 : 1.0,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        currentLook.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.sectionHeaderSize,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        currentLook.tagline,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.62),
                          fontSize: FloxTypography.bodyTitleSize,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _lookSwatchBars(currentLook),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: focused ? accent : Colors.white54,
                ),
              ],
            ),
          ),
        ),
        _groupHeader('PRESETS'),
        FloxTvFocusable(
          focusNode: _advancedRowFocus,
          onTap: () => setState(() {
            _lastOpenedSubView = 'advanced';
            _view = 'advanced';
          }),
          builder: (_, focused) => AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: focused
                  ? FloxExtendedSettingsStore.effectiveFocusFill
                  : FloxExtendedSettingsStore.effectiveSurface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: focused ? accent : Colors.white12,
                width: focused ? 2.0 : 1.0,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: focused
                        ? accent.withValues(alpha: 0.2)
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.tune_rounded,
                    size: 16,
                    color: focused ? accent : Colors.white70,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Advanced',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.bodyTitleSize,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'Colour, shape, motion — one token at a time',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.56),
                          fontSize: FloxTypography.subtitleSize,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 17,
                  color: focused ? accent : Colors.white38,
                ),
              ],
            ),
          ),
        ),
        _groupHeader('THEME'),
        _PaneActionRow(
          icon: Icons.brightness_6_outlined,
          title: 'Text Brightness',
          subtitle: 'Foreground typography luminosity',
          trailingValue: FloxExtendedSettingsStore.themeTextBrightness,
          onTap: () => _pickStringChoice(
            title: 'Text Brightness',
            current: FloxExtendedSettingsStore.themeTextBrightness,
            choices: const ['Soft', 'Standard', 'Bright', 'OLED High'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.themeTextBrightness = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.format_size_rounded,
          title: 'Font Size',
          subtitle: 'Global UI text scale (8–12, default 10)',
          trailingValue: '${FloxExtendedSettingsStore.appFontSize}',
          onTap: () => _pickStringChoice(
            title: 'Font Size',
            current: '${FloxExtendedSettingsStore.appFontSize}',
            choices: const ['8', '9', '10', '11', '12'],
            onSelected: (v) {
              FloxExtendedSettingsStore.appFontSize =
                  (int.tryParse(v) ?? 10).clamp(8, 12);
              FloxExtendedSettingsStore.notifyChanged();
            },
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.bolt_rounded,
          title: 'Launch Animation',
          subtitle: 'Startup entrance effect',
          trailingValue: FloxExtendedSettingsStore.themeLaunchAnimation,
          onTap: () => _pickStringChoice(
            title: 'Launch Animation',
            current: FloxExtendedSettingsStore.themeLaunchAnimation,
            choices: const ['OmiaTV Pulse', 'Minimal Fade', 'Off'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.themeLaunchAnimation = v,
          ),
        ),
        _groupHeader('SCREEN LAYOUTS'),
        for (final entry in [
          (
            label: 'Home Layout',
            val: FloxExtendedSettingsStore.layoutHome,
            choices: const ['Hero + Rails', 'Compact Rows', 'Spotlight First'],
            set: (String v) => FloxExtendedSettingsStore.layoutHome = v,
          ),
          (
            label: 'Discover Layout',
            val: FloxExtendedSettingsStore.layoutDiscover,
            choices: const ['Poster Grid', 'Wide Cards', 'Split Filter'],
            set: (String v) => FloxExtendedSettingsStore.layoutDiscover = v,
          ),
          (
            label: 'Collection list style',
            val: FloxExtendedSettingsStore.layoutCollectionStyle,
            choices: const ['Cards', 'Compact List', 'Cover Wall'],
            set: (String v) =>
                FloxExtendedSettingsStore.layoutCollectionStyle = v,
          ),
          (
            label: 'Details Page',
            val: FloxExtendedSettingsStore.layoutDetailsPage,
            choices: const ['Cinema Hero', 'Compact Header', 'Poster Split'],
            set: (String v) => FloxExtendedSettingsStore.layoutDetailsPage = v,
          ),
          (
            label: 'Sidebar Style',
            val: FloxExtendedSettingsStore.layoutSidebarStyle,
            choices: const ['Frosted Floating', 'Solid Dock', 'Compact'],
            set: (String v) =>
                FloxExtendedSettingsStore.layoutSidebarStyle = v,
          ),
          (
            label: 'IPTV Appearance',
            val: FloxExtendedSettingsStore.layoutIptvAppearance,
            choices: const ['Modern Guide', 'Classic List', 'Channel Grid'],
            set: (String v) =>
                FloxExtendedSettingsStore.layoutIptvAppearance = v,
          ),
          (
            label: 'OmiaTV',
            val: FloxExtendedSettingsStore.layoutFloxTv,
            choices: const ['Channel Cards', 'Rotation Rail', 'Guide First'],
            set: (String v) => FloxExtendedSettingsStore.layoutFloxTv = v,
          ),
          (
            label: 'Player Guide',
            val: FloxExtendedSettingsStore.layoutPlayerGuide,
            choices: const ['Bottom Dock', 'Side Overlay', 'Auto-Hide'],
            set: (String v) => FloxExtendedSettingsStore.layoutPlayerGuide = v,
          ),
          (
            label: 'Play Loader',
            val: FloxExtendedSettingsStore.layoutPlayLoader,
            choices: const ['Minimal Ring', 'Title + Spinner', 'Poster Backdrop'],
            set: (String v) => FloxExtendedSettingsStore.layoutPlayLoader = v,
          ),
          (
            label: 'Parents Guide',
            val: FloxExtendedSettingsStore.layoutParentsGuide,
            choices: const ['Category Cards', 'Inline Bars', 'Collapsed'],
            set: (String v) =>
                FloxExtendedSettingsStore.layoutParentsGuide = v,
          ),
          (
            label: 'Profile Picker',
            val: FloxExtendedSettingsStore.layoutProfilePicker,
            choices: const ['Portrait Cards', 'Circular Orbs', 'Compact Row'],
            set: (String v) =>
                FloxExtendedSettingsStore.layoutProfilePicker = v,
          ),
        ]) ...[
          _PaneActionRow(
            icon: Icons.view_quilt_outlined,
            title: entry.label,
            subtitle: 'Layout & presentation preset',
            trailingValue: entry.val,
            onTap: () => _pickStringChoice(
              title: entry.label,
              current: entry.val,
              choices: entry.choices,
              onSelected: entry.set,
            ),
          ),
          const SizedBox(height: 6),
        ],
        _groupHeader('DISPLAY'),
        _PaneActionRow(
          icon: Icons.aspect_ratio_rounded,
          title: 'Screen Size',
          subtitle: 'HDMI safe area & overscan scaling',
          trailingValue: FloxExtendedSettingsStore.displayScreenSize,
          onTap: () => _pickStringChoice(
            title: 'Screen Size',
            current: FloxExtendedSettingsStore.displayScreenSize,
            choices: const ['Fit 100%', 'Safe Margin (8px)', 'Wide TV (16px)'],
            onSelected: (v) {
              FloxExtendedSettingsStore.displayScreenSize = v;
              FloxExtendedSettingsStore.displayOverscanPx =
                  v.contains('8px') ? 8.0 : (v.contains('16px') ? 16.0 : 0.0);
            },
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.memory_rounded,
          title: 'Rendering',
          subtitle: 'UI compositor & blur acceleration',
          trailingValue: FloxExtendedSettingsStore.displayRendering,
          onTap: () => _pickStringChoice(
            title: 'Rendering',
            current: FloxExtendedSettingsStore.displayRendering,
            choices: const ['Hardware (HW)', 'High Performance', 'Low Power'],
            onSelected: (v) => FloxExtendedSettingsStore.displayRendering = v,
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.high_quality_outlined,
          title: 'Hero Artwork Quality',
          subtitle: 'Backdrop resolution on Home & Details',
          trailingValue: FloxExtendedSettingsStore.displayHeroArtworkQuality,
          onTap: () => _pickStringChoice(
            title: 'Hero Artwork Quality',
            current: FloxExtendedSettingsStore.displayHeroArtworkQuality,
            choices: const ['Original (4K)', 'High (1080p)', 'Balanced (720p)'],
            onSelected: (v) =>
                FloxExtendedSettingsStore.displayHeroArtworkQuality = v,
          ),
        ),
        _groupHeader('PLAYER'),
        _PaneActionRow(
          icon: Icons.smart_display_outlined,
          title: 'Player Controls',
          subtitle: 'OmiaTV Player OSD layout',
          trailingValue: FloxExtendedSettingsStore.playerControlsStyle,
          onTap: () => _pickStringChoice(
            title: 'Player Controls',
            current: FloxExtendedSettingsStore.playerControlsStyle,
            choices: const ['OmiaTV Modern', 'Cinema Bottom Dock', 'Minimal Scrubber'],
            onSelected: (v) {
              FloxExtendedSettingsStore.playerControlsStyle = v;
              FloxExtendedSettingsStore.playerOsdStyle = v;
            },
          ),
        ),
        const SizedBox(height: 6),
        _PaneActionRow(
          icon: Icons.live_tv_outlined,
          title: 'OmiaTV Player',
          subtitle: 'Live channel & EPG overlay behavior',
          trailingValue: FloxExtendedSettingsStore.floxTvPlayerStyle,
          onTap: () => _pickStringChoice(
            title: 'OmiaTV Player',
            current: FloxExtendedSettingsStore.floxTvPlayerStyle,
            choices: const ['Channel Overlay', 'Compact EPG Bar', 'Clean Fullscreen'],
            onSelected: (v) => FloxExtendedSettingsStore.floxTvPlayerStyle = v,
          ),
        ),
      ],
    );
  }
}

// =========================================================================
// SEC 10: PLAYBACK PANE (4-ITEM HUB: PLAYER, VIDEO, AUDIO, SUBTITLES PRIORITY)
// =========================================================================
class FloxPlaybackPane extends StatefulWidget {
  const FloxPlaybackPane({super.key});

  @override
  State<FloxPlaybackPane> createState() => _FloxPlaybackPaneState();
}

class _FloxPlaybackPaneState extends State<FloxPlaybackPane> {
  String _subView = 'hub'; // 'hub' | 'player' | 'tv' | 'video' | 'audio' | 'subtitles'
  int? _movingSubtitleIndex;
  List<String>? _moveBackupOrder;
  final FocusNode _hubPlayerFocus = FocusNode(debugLabel: 'pb_hub_player');
  final FocusNode _hubTvFocus = FocusNode(debugLabel: 'pb_hub_tv');
  final FocusNode _hubVideoFocus = FocusNode(debugLabel: 'pb_hub_video');
  final FocusNode _hubAudioFocus = FocusNode(debugLabel: 'pb_hub_audio');
  final FocusNode _hubSubtitlesFocus = FocusNode(debugLabel: 'pb_hub_subtitles');

  @override
  void initState() {
    super.initState();
    FloxTvBackCoordinator.register(_handleBack);
  }

  @override
  void dispose() {
    FloxTvBackCoordinator.unregister(_handleBack);
    _hubPlayerFocus.dispose();
    _hubTvFocus.dispose();
    _hubVideoFocus.dispose();
    _hubAudioFocus.dispose();
    _hubSubtitlesFocus.dispose();
    super.dispose();
  }

  bool _handleBack() {
    if (!mounted) return false;
    if (_movingSubtitleIndex != null) {
      setState(() {
        if (_moveBackupOrder != null) {
          FloxExtendedSettingsStore.subtitlePriorityOrder =
              List<String>.from(_moveBackupOrder!);
        }
        _movingSubtitleIndex = null;
        _moveBackupOrder = null;
      });
      return true;
    }
    if (_subView != 'hub') {
      final from = _subView;
      setState(() => _subView = 'hub');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final target = switch (from) {
          'player' => _hubPlayerFocus,
          'tv' => _hubTvFocus,
          'video' => _hubVideoFocus,
          'audio' => _hubAudioFocus,
          _ => _hubSubtitlesFocus,
        };
        if (target.canRequestFocus) target.requestFocus();
      });
      return true;
    }
    return false;
  }

  Future<void> _pickString({
    required String title,
    required String current,
    required List<String> options,
    required ValueChanged<String> onSelected,
  }) async {
    final chosen = await showFloxTvPickerModal<String>(
      context: context,
      title: title,
      currentValue: current,
      options: [for (final o in options) FloxTvOption(value: o, label: o)],
    );
    if (chosen != null && mounted) {
      setState(() => onSelected(chosen));
      _saveExtended();
    }
  }

  Widget _playbackBackHeader(String title, {bool autofocus = false}) {
    return Row(
      children: [
        FloxTvFocusable(
          autofocus: autofocus,
          borderRadius: BorderRadius.circular(10),
          onTap: () => _handleBack(),
          builder: (_, focused) => AnimatedScale(
            duration: const Duration(milliseconds: 110),
            scale: focused ? 1.05 : 1.0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: focused
                    ? const Color(0xFF1A2639)
                    : const Color(0xEB141923),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: focused ? const Color(0xFF00E5FF) : Colors.white24,
                  width: focused ? 2.5 : 1.5,
                ),
                boxShadow: focused
                    ? [
                        BoxShadow(
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                          blurRadius: 12,
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.arrow_back_rounded,
                    size: 17,
                    color: focused ? const Color(0xFF00E5FF) : Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.sectionHeaderSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _groupedCard({required String heading, required List<Widget> children}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 7, left: 2),
          child: Text(
            heading,
            style: TextStyle(
              color: FloxExtendedSettingsStore.effectiveAccent,
              fontSize: FloxTypography.badgeSize,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF0E131F),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(children: children),
        ),
      ],
    );
  }

  Widget _buildPlayerSubView() {
    return ListView(
      padding: const EdgeInsets.only(right: 6, bottom: 28),
      children: [
        _playbackBackHeader('Player', autofocus: true),
        _groupedCard(
          heading: 'Unified Playback Engine',
          children: [
            _PaneActionRow(
              icon: Icons.smart_display_rounded,
              title: 'OmiaTV Player (Media3 ExoPlayer)',
              subtitle:
                  'Single hardware-accelerated engine with live reconnect, HDMI passthrough & seamless surface handoff',
              trailingValue: 'Active',
              onTap: () {
                if (FloxSettingsStore.defaultPlayer !=
                    DefaultPlayerMode.floxBuiltIn) {
                  setState(() => FloxSettingsStore.defaultPlayer =
                      DefaultPlayerMode.floxBuiltIn);
                  FloxProfileStorage.savePlayerMode();
                }
              },
            ),
            const SizedBox(height: 6),
            _PanePickerRow<String>(
              icon: Icons.cloud_done_outlined,
              title: 'Default Debrid Provider',
              subtitle: 'Used for Choose provider remember option',
              currentValue: FloxExtendedSettingsStore.preferredDebridProvider,
              displayValue:
                  switch (FloxExtendedSettingsStore.preferredDebridProvider) {
                'real_debrid' => 'Real-Debrid',
                'torbox' => 'TorBox',
                'both' => 'Both (Select All)',
                _ => 'Ask Every Time',
              },
              options: const [
                FloxTvOption(value: '', label: 'Ask Every Time'),
                FloxTvOption(value: 'real_debrid', label: 'Real-Debrid'),
                FloxTvOption(value: 'torbox', label: 'TorBox'),
                FloxTvOption(value: 'both', label: 'Both (Select All)'),
              ],
              onSelected: (v) {
                setState(
                  () => FloxExtendedSettingsStore.preferredDebridProvider = v,
                );
                _saveExtended();
              },
            ),
          ],
        ),
        _groupedCard(
          heading: 'Watch History',
          children: [
            _PanePickerRow<int>(
              icon: Icons.movie_outlined,
              title: 'Mark movies watched at',
              subtitle: 'Completion threshold to mark films watched',
              currentValue: FloxExtendedSettingsStore.markMoviesWatchedPercent,
              displayValue:
                  '${FloxExtendedSettingsStore.markMoviesWatchedPercent}%',
              options: const [
                FloxTvOption(value: 75, label: '75%'),
                FloxTvOption(value: 85, label: '85%'),
                FloxTvOption(value: 90, label: '90%'),
                FloxTvOption(value: 95, label: '95%'),
              ],
              onSelected: (v) {
                setState(
                  () => FloxExtendedSettingsStore.markMoviesWatchedPercent = v,
                );
                _saveExtended();
              },
            ),
            const SizedBox(height: 6),
            _PanePickerRow<int>(
              icon: Icons.tv_rounded,
              title: 'Mark episodes watched at',
              subtitle: 'Completion threshold for series episodes',
              currentValue: FloxExtendedSettingsStore.markEpisodesWatchedPercent,
              displayValue:
                  '${FloxExtendedSettingsStore.markEpisodesWatchedPercent}%',
              options: const [
                FloxTvOption(value: 75, label: '75%'),
                FloxTvOption(value: 85, label: '85%'),
                FloxTvOption(value: 90, label: '90%'),
                FloxTvOption(value: 95, label: '95%'),
              ],
              onSelected: (v) {
                setState(
                  () => FloxExtendedSettingsStore.markEpisodesWatchedPercent = v,
                );
                _saveExtended();
              },
            ),
          ],
        ),
        _groupedCard(
          heading: 'Skip Segments',
          children: [
            _PaneToggleRow(
              icon: Icons.fast_forward_rounded,
              title: 'Offer to skip intros, recaps and credits',
              subtitle: 'Show or auto-skip chapter/heuristic playback segments',
              value: FloxExtendedSettingsStore.playbackSkipIntrosCredits,
              onChanged: (v) {
                setState(
                  () => FloxExtendedSettingsStore.playbackSkipIntrosCredits = v,
                );
                _saveExtended();
              },
            ),
            const SizedBox(height: 10),
            for (final entry in [
              (
                label: 'Intros',
                value: FloxExtendedSettingsStore.skipIntroMode,
                set: (String v) =>
                    FloxExtendedSettingsStore.skipIntroMode = v,
              ),
              (
                label: 'Recaps',
                value: FloxExtendedSettingsStore.skipRecapMode,
                set: (String v) =>
                    FloxExtendedSettingsStore.skipRecapMode = v,
              ),
              (
                label: 'Credits',
                value: FloxExtendedSettingsStore.skipCreditsMode,
                set: (String v) =>
                    FloxExtendedSettingsStore.skipCreditsMode = v,
              ),
            ]) ...[
              Opacity(
                opacity: FloxExtendedSettingsStore.playbackSkipIntrosCredits
                    ? 1.0
                    : 0.42,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 96,
                        child: Text(
                          entry.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.bodyTitleSize,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final opt in const [
                              'No button',
                              'Button',
                              'Skip by itself',
                            ])
                              IgnorePointer(
                                ignoring: !FloxExtendedSettingsStore
                                    .playbackSkipIntrosCredits,
                                child: FloxTvFocusable(
                                  borderRadius: BorderRadius.circular(9),
                                  onTap: !FloxExtendedSettingsStore
                                          .playbackSkipIntrosCredits
                                      ? null
                                      : () {
                                          setState(() => entry.set(opt));
                                          _saveExtended();
                                        },
                                  builder: (_, focused) {
                                    final selected = entry.value == opt;
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? kFloxTvAccent
                                                .withValues(alpha: 0.24)
                                            : (focused
                                                ? kFloxTvFocusFill
                                                : const Color(0xFF0E131F)),
                                        borderRadius: BorderRadius.circular(9),
                                        border: Border.all(
                                          color: focused
                                              ? kFloxTvAccent
                                              : (selected
                                                  ? kFloxTvAccent
                                                      .withValues(alpha: 0.78)
                                                  : Colors.white12),
                                          width: focused ? 2.2 : 1.0,
                                        ),
                                        boxShadow: focused
                                            ? kFloxTvDoubleRingShadows
                                            : null,
                                      ),
                                      child: Text(
                                        opt,
                                        style: TextStyle(
                                          color: focused
                                              ? kFloxTvInvertedText
                                              : (selected
                                                  ? Colors.white
                                                  : Colors.white70),
                                          fontSize: FloxTypography.subtitleSize,
                                          fontWeight: selected || focused
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
            ],
            const SizedBox(height: 6),
            _PaneActionRow(
              icon: Icons.timer_outlined,
              title: 'Timestamp provider',
              subtitle: 'Source for intro and recap chapter markers',
              trailingValue: FloxExtendedSettingsStore.playbackTimestampProvider,
              onTap: () => _pickString(
                title: 'Timestamp provider',
                current: FloxExtendedSettingsStore.playbackTimestampProvider,
                options: const ['IntroDB', 'Cinemeta Chapters', 'Local Heuristic'],
                onSelected: (v) =>
                    FloxExtendedSettingsStore.playbackTimestampProvider = v,
              ),
            ),
          ],
        ),
        _groupedCard(
          heading: 'Clock & Trailers',
          children: [
            _PaneToggleRow(
              icon: Icons.schedule_rounded,
              title: 'Always show clock while watching',
              subtitle:
                  'Time zone: Automatic (${DateTime.now().timeZoneName})',
              value: FloxExtendedSettingsStore.alwaysShowClockWhileWatching,
              onChanged: (v) {
                setState(
                  () => FloxExtendedSettingsStore
                      .alwaysShowClockWhileWatching = v,
                );
                _saveExtended();
              },
            ),
            const SizedBox(height: 6),
            _PaneToggleRow(
              icon: Icons.ondemand_video_rounded,
              title: 'Play trailer behind details artwork',
              subtitle:
                  'Muted in-app preview after ~3.5s behind Movie & Series artwork',
              value: FloxExtendedSettingsStore.playTrailerBehindDetailsArtwork,
              onChanged: (v) {
                setState(
                  () => FloxExtendedSettingsStore
                      .playTrailerBehindDetailsArtwork = v,
                );
                _saveExtended();
              },
            ),
          ],
        ),
        _groupedCard(
          heading: 'Network & Buffering',
          children: [
            _PaneActionRow(
              icon: Icons.network_check_rounded,
              title: 'Connection patience',
              subtitle: 'Wait timeout before reporting stream failure',
              trailingValue:
                  FloxExtendedSettingsStore.playbackConnectionPatience,
              onTap: () => _pickString(
                title: 'Connection patience',
                current: FloxExtendedSettingsStore.playbackConnectionPatience,
                options: const ['Fast (6s)', 'Normal (10s)', 'Patient (20s)'],
                onSelected: (v) =>
                    FloxExtendedSettingsStore.playbackConnectionPatience = v,
              ),
            ),
            const SizedBox(height: 6),
            _PaneActionRow(
              icon: Icons.storage_rounded,
              title: 'Stream buffer',
              subtitle: 'Memory read-ahead buffer for high-bitrate streams',
              trailingValue: FloxExtendedSettingsStore.playbackStreamBuffer,
              onTap: () => _pickString(
                title: 'Stream buffer',
                current: FloxExtendedSettingsStore.playbackStreamBuffer,
                options: const [
                  'Fast Start (6s)',
                  'Default (Recommended)',
                  'High-Bitrate 4K (30s)',
                ],
                onSelected: (v) =>
                    FloxExtendedSettingsStore.playbackStreamBuffer = v,
              ),
            ),
          ],
        ),
        _groupedCard(
          heading: 'APPEARANCE',
          children: [
            _PaneActionRow(
              icon: Icons.smart_display_outlined,
              title: 'Player Controls',
              subtitle: 'On-screen seek & control bar style',
              trailingValue: FloxExtendedSettingsStore.playerControlsStyle,
              onTap: () => _pickString(
                title: 'Player Controls',
                current: FloxExtendedSettingsStore.playerControlsStyle,
                options: const [
                  'OmiaTV Modern',
                  'Cinema Bottom Dock',
                  'Minimal Scrubber',
                ],
                onSelected: (v) {
                  FloxExtendedSettingsStore.playerControlsStyle = v;
                  FloxExtendedSettingsStore.playerOsdStyle = v;
                },
              ),
            ),
            const SizedBox(height: 6),
            _PaneActionRow(
              icon: Icons.live_tv_outlined,
              title: 'OmiaTV Player',
              subtitle: 'Live channel overlay & switcher appearance',
              trailingValue: FloxExtendedSettingsStore.floxTvPlayerStyle,
              onTap: () => _pickString(
                title: 'OmiaTV Player',
                current: FloxExtendedSettingsStore.floxTvPlayerStyle,
                options: const [
                  'Channel Overlay',
                  'Compact EPG Bar',
                  'Clean Fullscreen',
                ],
                onSelected: (v) =>
                    FloxExtendedSettingsStore.floxTvPlayerStyle = v,
              ),
            ),
            const SizedBox(height: 6),
            _PaneActionRow(
              icon: Icons.menu_book_outlined,
              title: 'Player Guide',
              subtitle: 'In-player channel & episode guide dock',
              trailingValue: FloxExtendedSettingsStore.layoutPlayerGuide,
              onTap: () => _pickString(
                title: 'Player Guide',
                current: FloxExtendedSettingsStore.layoutPlayerGuide,
                options: const ['Bottom Dock', 'Side Overlay', 'Auto-Hide'],
                onSelected: (v) =>
                    FloxExtendedSettingsStore.layoutPlayerGuide = v,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFloxTvSettingsSubView() {
    final offset = FloxExtendedSettingsStore.iptvEpgTimeOffsetHours;
    final offsetLabel = offset == 0
        ? '0h (Auto)'
        : '${offset > 0 ? '+' : ''}${offset.toStringAsFixed(offset % 1 == 0 ? 0 : 1)}h';

    return ListView(
      padding: const EdgeInsets.only(right: 6, bottom: 28),
      children: [
        _playbackBackHeader('Live TV & Guide (OmiaTV)', autofocus: true),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left Column: Channel Screen Layout + General / Startup
            Expanded(
              child: Column(
                children: [
                  _groupedCard(
                    heading: 'Channel Screen Layout',
                    children: [
                      _PaneActionRow(
                        icon: Icons.view_sidebar_rounded,
                        title: 'Channel screen layout',
                        subtitle:
                            'Classic list, Schedule beside the list, or Guide grid',
                        trailingValue: FloxExtendedSettingsStore.iptvScreenLayout,
                        onTap: () => _pickString(
                          title: 'Channel screen layout',
                          current: FloxExtendedSettingsStore.iptvScreenLayout,
                          options: const [
                            'Schedule beside the list',
                            'Classic',
                            'Guide grid',
                          ],
                          onSelected: (v) =>
                              FloxExtendedSettingsStore.iptvScreenLayout = v,
                        ),
                      ),
                    ],
                  ),
                  _groupedCard(
                    heading: 'General / Startup',
                    children: [
                      _PaneActionRow(
                        icon: Icons.play_circle_outline,
                        title: 'Start on',
                        subtitle: 'Initial channel list section when opening Live TV',
                        trailingValue: FloxExtendedSettingsStore.iptvStartOnMode,
                        onTap: () => _pickString(
                          title: 'Start on',
                          current: FloxExtendedSettingsStore.iptvStartOnMode,
                          options: const [
                            'All channels',
                            'Favorites',
                            'Recently watched',
                            'Sports',
                          ],
                          onSelected: (v) =>
                              FloxExtendedSettingsStore.iptvStartOnMode = v,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _PaneToggleRow(
                        icon: Icons.home_outlined,
                        title: 'Home screen',
                        subtitle: 'Show Home rail in main navigation drawer',
                        value: FloxExtendedSettingsStore.iptvHomeScreenEnabled,
                        onChanged: (v) {
                          setState(() => FloxExtendedSettingsStore.iptvHomeScreenEnabled = v);
                          _saveExtended();
                        },
                      ),
                      const SizedBox(height: 6),
                      _PaneToggleRow(
                        icon: Icons.movie_creation_outlined,
                        title: 'Separate Movies and Series',
                        subtitle:
                            'Keep Movies and Series separated in Groups drawer & App rail',
                        value: FloxExtendedSettingsStore.iptvSeparateMoviesSeries,
                        onChanged: (v) {
                          setState(() => FloxExtendedSettingsStore.iptvSeparateMoviesSeries = v);
                          _saveExtended();
                        },
                      ),
                      const SizedBox(height: 6),
                      _PaneToggleRow(
                        icon: Icons.restore_rounded,
                        title: 'Resume last channel',
                        subtitle:
                            'Automatically start playing last watched channel on entry',
                        value: FloxExtendedSettingsStore.iptvResumeLastChannel,
                        onChanged: (v) {
                          setState(() => FloxExtendedSettingsStore.iptvResumeLastChannel = v);
                          _saveExtended();
                        },
                      ),
                      const SizedBox(height: 6),
                      _PaneToggleRow(
                        icon: Icons.fullscreen_rounded,
                        title: 'Resume it full screen',
                        subtitle:
                            'Expand resumed channel straight to full screen',
                        value: FloxExtendedSettingsStore.iptvResumeFullscreen,
                        onChanged: (v) {
                          setState(() => FloxExtendedSettingsStore.iptvResumeFullscreen = v);
                          _saveExtended();
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            // Right Column: EPG / Guide + Remote Control
            Expanded(
              child: Column(
                children: [
                  _groupedCard(
                    heading: 'EPG / Guide',
                    children: [
                      _PanePickerRow<double>(
                        icon: Icons.schedule_rounded,
                        title: 'EPG time offset',
                        subtitle:
                            'Shift XMLTV program schedule times to match your local clock',
                        currentValue:
                            FloxExtendedSettingsStore.iptvEpgTimeOffsetHours,
                        displayValue: offsetLabel,
                        options: [
                          for (double h = -12.0; h <= 12.0; h += 1.0)
                            FloxTvOption(
                              value: h,
                              label: h == 0
                                  ? '0h (Auto)'
                                  : '${h > 0 ? '+' : ''}${h.toStringAsFixed(0)}h',
                            ),
                        ],
                        onSelected: (v) {
                          setState(() => FloxExtendedSettingsStore.iptvEpgTimeOffsetHours = v);
                          _saveExtended();
                        },
                      ),
                    ],
                  ),
                  _groupedCard(
                    heading: 'Remote Control',
                    children: [
                      _PaneActionRow(
                        icon: Icons.swap_vert_rounded,
                        title: 'Channel zapping',
                        subtitle: 'Quickly change live channels while watching full screen',
                        trailingValue:
                            FloxExtendedSettingsStore.iptvChannelZappingMode,
                        onTap: () => _pickString(
                          title: 'Channel zapping',
                          current:
                              FloxExtendedSettingsStore.iptvChannelZappingMode,
                          options: const [
                            'Up / Down in Full Screen',
                            'Channel +/- Buttons Only',
                            'Off',
                          ],
                          onSelected: (v) =>
                              FloxExtendedSettingsStore.iptvChannelZappingMode =
                                  v,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _PaneActionRow(
                        icon: Icons.arrow_upward_rounded,
                        title: 'Up arrow direction',
                        subtitle: 'Channel order when pressing Up in full-screen Live TV',
                        trailingValue:
                            FloxExtendedSettingsStore.iptvUpArrowDirection,
                        onTap: () => _pickString(
                          title: 'Up arrow direction',
                          current:
                              FloxExtendedSettingsStore.iptvUpArrowDirection,
                          options: const ['Next channel', 'Previous channel'],
                          onSelected: (v) =>
                              FloxExtendedSettingsStore.iptvUpArrowDirection = v,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _PaneActionRow(
                        icon: Icons.replay_circle_filled_outlined,
                        title: 'Hold OK',
                        subtitle: 'Long-press OK action on channel & VOD items',
                        trailingValue:
                            FloxExtendedSettingsStore.iptvHoldOkAction,
                        onTap: () => _pickString(
                          title: 'Hold OK',
                          current: FloxExtendedSettingsStore.iptvHoldOkAction,
                          options: const [
                            'Channel menu / Catch-up',
                            'Toggle Favorite',
                            'Show EPG Guide',
                          ],
                          onSelected: (v) =>
                              FloxExtendedSettingsStore.iptvHoldOkAction = v,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _PaneActionRow(
                        icon: Icons.double_arrow_rounded,
                        title: 'Double OK',
                        subtitle: 'Quick double-click OK action during playback',
                        trailingValue:
                            FloxExtendedSettingsStore.iptvDoubleOkAction,
                        onTap: () => _pickString(
                          title: 'Double OK',
                          current: FloxExtendedSettingsStore.iptvDoubleOkAction,
                          options: const [
                            'Show EPG & Quick Menu',
                            'Toggle Full Screen',
                            'Mute Audio',
                          ],
                          onSelected: (v) =>
                              FloxExtendedSettingsStore.iptvDoubleOkAction = v,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildVideoSubView() {
    return ListView(
      padding: const EdgeInsets.only(right: 6, bottom: 28),
      children: [
        _playbackBackHeader('Video', autofocus: true),
        _groupedCard(
          heading: 'Picture & decoding',
          children: [
            _PaneActionRow(
              icon: Icons.aspect_ratio_rounded,
              title: 'Default Aspect',
              subtitle: 'Initial video aspect ratio mode',
              trailingValue: FloxExtendedSettingsStore.defaultAspectRatio,
              onTap: () => _pickString(
                title: 'Default Aspect',
                current: FloxExtendedSettingsStore.defaultAspectRatio,
                options: const ['Fit', 'Fill / Crop', '16:9', 'Original'],
                onSelected: (v) =>
                    FloxExtendedSettingsStore.defaultAspectRatio = v,
              ),
            ),
            const SizedBox(height: 6),
            _PaneActionRow(
              icon: Icons.monitor_rounded,
              title: 'Match content display',
              subtitle: 'Sync TV refresh rate and dynamic range',
              trailingValue: FloxExtendedSettingsStore.matchFrameRateMode,
              onTap: () => _pickString(
                title: 'Match content display',
                current: FloxExtendedSettingsStore.matchFrameRateMode,
                options: const ['Start & Stop', 'Start Only', 'Off'],
                onSelected: (v) =>
                    FloxExtendedSettingsStore.matchFrameRateMode = v,
              ),
            ),
            const SizedBox(height: 6),
            _PaneActionRow(
              icon: Icons.memory_rounded,
              title: 'Video decoder',
              subtitle:
                  'Switch to a software decoder if you see green screens, stuttering, or crashes on certain streams.',
              trailingValue: FloxExtendedSettingsStore.playbackIptvDecoder,
              onTap: () => _pickString(
                title: 'Video decoder',
                current: FloxExtendedSettingsStore.playbackIptvDecoder,
                options: const [
                  'Hardware (MediaCodec)',
                  'Software (FFmpeg)',
                  'Auto',
                ],
                onSelected: (v) {
                  FloxExtendedSettingsStore.setVideoDecoder(v);
                },
              ),
            ),
            const SizedBox(height: 6),
            _PanePickerRow<String>(
              icon: Icons.hdr_on_rounded,
              title: 'Dolby Vision',
              subtitle:
                  'Adjust this if Dolby Vision streams look washed out, tinted, or broken.',
              currentValue: FloxExtendedSettingsStore.dolbyVisionMode,
              displayValue: switch (FloxExtendedSettingsStore.dolbyVisionMode) {
                'hevc' => 'Prefer HEVC',
                'hdr10' => 'Prefer HDR10',
                _ => 'Automatic',
              },
              options: const [
                FloxTvOption(
                  value: 'auto',
                  label: 'Automatic',
                  subtitle: 'Use stream default color space and HDR metadata',
                ),
                FloxTvOption(
                  value: 'hevc',
                  label: 'Prefer HEVC',
                  subtitle: 'Avoid Dolby Vision profile and select standard HEVC',
                ),
                FloxTvOption(
                  value: 'hdr10',
                  label: 'Prefer HDR10',
                  subtitle:
                      'Force HDR10 / SDR tone-mapping fallback for tinted streams',
                ),
              ],
              onSelected: (v) {
                setState(() {
                  FloxExtendedSettingsStore.setDolbyVisionMode(v);
                });
                _saveExtended();
              },
            ),
            const SizedBox(height: 6),
            _PaneToggleRow(
              icon: Icons.auto_fix_high_rounded,
              title: 'Playback learning',
              subtitle:
                  'Remembers fixes applied after playback glitches on this device so streams start with them next time.',
              value: FloxExtendedSettingsStore.playbackLearningEnabled,
              onChanged: (v) {
                setState(() {
                  FloxExtendedSettingsStore.playbackLearningEnabled = v;
                });
                _saveExtended();
              },
            ),
            const SizedBox(height: 6),
            _PaneActionRow(
              icon: Icons.restart_alt_rounded,
              title: 'Reset playback learning',
              subtitle:
                  'Clears saved playback workarounds so channels start fresh on default settings.',
              trailingValue: FloxExtendedSettingsStore
                      .learnedChannelWorkarounds.isEmpty
                  ? 'Clear'
                  : '${FloxExtendedSettingsStore.learnedChannelWorkarounds.length} saved',
              onTap: () {
                setState(() {
                  FloxExtendedSettingsStore.resetPlaybackLearning();
                });
                _saveExtended();
                if (mounted) {
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        backgroundColor: Color(0xFF162032),
                        duration: Duration(seconds: 2),
                        content: Text(
                          'Playback learning cleared — streams will start with default settings.',
                        ),
                      ),
                    );
                }
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAudioSubView() {
    const nightLevels = [
      (label: 'Off', level: 0, badge: 'Recommended'),
      (label: 'Low', level: 1, badge: ''),
      (label: 'Medium', level: 2, badge: ''),
      (label: 'High', level: 3, badge: ''),
      (label: 'Higher', level: 4, badge: ''),
      (label: 'Extreme', level: 5, badge: ''),
      (label: 'Max', level: 6, badge: ''),
      (label: 'Sleeping Baby', level: 7, badge: ''),
    ];
    final accent = FloxExtendedSettingsStore.effectiveAccent;

    return ListView(
      padding: const EdgeInsets.only(right: 6, bottom: 28),
      children: [
        _playbackBackHeader('Audio', autofocus: true),
        _groupedCard(
          heading: 'Audio defaults',
          children: [
            _PaneActionRow(
              icon: Icons.language_rounded,
              title: 'Default Audio',
              subtitle: 'Preferred audio track language',
              trailingValue: FloxExtendedSettingsStore.preferredAudioLang,
              onTap: () => _pickString(
                title: 'Default Audio',
                current: FloxExtendedSettingsStore.preferredAudioLang,
                options: const [
                  'English',
                  'Original',
                  'Hindi',
                  'Spanish',
                  'Japanese',
                ],
                onSelected: (v) =>
                    FloxExtendedSettingsStore.preferredAudioLang = v,
              ),
            ),
            const SizedBox(height: 6),
            _PaneToggleRow(
              icon: Icons.equalizer_rounded,
              title: 'Allow system audio effects',
              subtitle: 'Use Fire TV / AVR sound enhancement profiles',
              value: FloxExtendedSettingsStore.playbackAllowSystemAudioEffects,
              onChanged: (v) {
                setState(
                  () => FloxExtendedSettingsStore
                      .playbackAllowSystemAudioEffects = v,
                );
                _saveExtended();
              },
            ),
            const SizedBox(height: 6),
            _PaneToggleRow(
              icon: Icons.surround_sound_rounded,
              title: 'Audio passthrough (AC3 · EAC3 · DTS core)',
              subtitle: 'Send compressed surround bitstreams directly to AVR',
              value: FloxExtendedSettingsStore.audioPassthrough,
              onChanged: (v) {
                setState(
                  () => FloxExtendedSettingsStore.audioPassthrough = v,
                );
                _saveExtended();
              },
            ),
            const SizedBox(height: 6),
            _PaneActionRow(
              icon: Icons.tune_rounded,
              title: 'Audio Compatibility Mode',
              subtitle:
                  'Force stereo PCM downmix or software decode for silent live channels',
              trailingValue: FloxExtendedSettingsStore.audioCompatibilityMode,
              onTap: () => _pickString(
                title: 'Audio Compatibility Mode',
                current: FloxExtendedSettingsStore.audioCompatibilityMode,
                options: const [
                  'Auto',
                  'Stereo PCM Compatibility',
                  'Software Decode',
                ],
                onSelected: (v) {
                  FloxExtendedSettingsStore.audioCompatibilityMode = v;
                  unawaited(
                    FloxPlayerService.instance.setAudioCompatibilityMode(
                      FloxExtendedSettingsStore.nativeAudioCompatibilityMode,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            _PaneActionRow(
              icon: Icons.tv_rounded,
              title: 'Video Output',
              subtitle:
                  'Fix green borders or scaling quirks on select TV chipsets',
              trailingValue: FloxExtendedSettingsStore.videoOutputMode,
              onTap: () => _pickString(
                title: 'Video Output',
                current: FloxExtendedSettingsStore.videoOutputMode,
                options: const [
                  'Auto',
                  'Texture',
                  'Software Fallback',
                ],
                onSelected: (v) {
                  FloxExtendedSettingsStore.videoOutputMode = v;
                  unawaited(
                    FloxPlayerService.instance.setVideoOutputMode(
                      FloxExtendedSettingsStore.nativeVideoOutputMode,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        _groupedCard(
          heading: 'Night Mode',
          children: [
            for (int i = 0; i < nightLevels.length; i++) ...[
              FloxTvFocusable(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  setState(() {
                    FloxExtendedSettingsStore.playbackNightModeLabel =
                        nightLevels[i].label;
                    FloxExtendedSettingsStore.nightModeDrcLevel =
                        nightLevels[i].level;
                  });
                  _saveExtended();
                },
                builder: (_, focused) {
                  final selected =
                      FloxExtendedSettingsStore.playbackNightModeLabel ==
                              nightLevels[i].label ||
                          FloxExtendedSettingsStore.nightModeDrcLevel ==
                              nightLevels[i].level;
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: focused
                          ? FloxExtendedSettingsStore.effectiveFocusFill
                          : (selected
                              ? accent.withValues(alpha: 0.12)
                              : Colors.transparent),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: focused
                            ? accent
                            : (selected
                                ? accent.withValues(alpha: 0.45)
                                : Colors.transparent),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          selected
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 18,
                          color: selected
                              ? accent
                              : (focused ? accent : Colors.white38),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          nightLevels[i].label,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.bodyTitleSize,
                            fontWeight:
                                selected ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                        if (nightLevels[i].badge.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              nightLevels[i].badge,
                              style: TextStyle(
                                color: accent,
                                fontSize: FloxTypography.badgeSize,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
              if (i < nightLevels.length - 1) const SizedBox(height: 4),
            ],
          ],
        ),
      ],
    );
  }

  void _movePriorityItem(int delta) {
    final idx = _movingSubtitleIndex;
    if (idx == null) return;
    final list = FloxExtendedSettingsStore.subtitlePriorityOrder;
    final nextIdx = idx + delta;
    if (nextIdx < 0 || nextIdx >= list.length) return;
    setState(() {
      final item = list.removeAt(idx);
      list.insert(nextIdx, item);
      _movingSubtitleIndex = nextIdx;
    });
  }

  Widget _buildSubtitlesSubView() {
    final order = FloxExtendedSettingsStore.subtitlePriorityOrder;
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    final movingName = _movingSubtitleIndex != null &&
            _movingSubtitleIndex! >= 0 &&
            _movingSubtitleIndex! < order.length
        ? order[_movingSubtitleIndex!]
        : null;

    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent || _movingSubtitleIndex == null) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          _movePriorityItem(-1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          _movePriorityItem(1);
          return KeyEventResult.handled;
        }
        if (isTvSelectKey(event.logicalKey)) {
          setState(() {
            _movingSubtitleIndex = null;
            _moveBackupOrder = null;
          });
          _saveExtended();
          return KeyEventResult.handled;
        }
        if (isTvBackKey(event.logicalKey)) {
          _handleBack();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: ListView(
        padding: const EdgeInsets.only(right: 6, bottom: 28),
        children: [
          _playbackBackHeader('Subtitles'),
          if (movingName != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: accent),
              ),
              child: Text(
                'Moving $movingName. Up / Down moves it; select saves; Back cancels.',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.bodyTitleSize,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          _groupedCard(
            heading: 'Subtitle priority',
            children: [
              for (int i = 0; i < order.length; i++) ...[
                Builder(
                  builder: (_) {
                    final isMoving = _movingSubtitleIndex == i;
                    return FloxTvFocusable(
                      autofocus: i == 0,
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        if (isMoving) {
                          setState(() {
                            _movingSubtitleIndex = null;
                            _moveBackupOrder = null;
                          });
                          _saveExtended();
                        } else {
                          setState(() {
                            _moveBackupOrder = List<String>.from(order);
                            _movingSubtitleIndex = i;
                          });
                        }
                      },
                      builder: (_, focused) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isMoving
                              ? accent.withValues(alpha: 0.2)
                              : (focused
                                  ? FloxExtendedSettingsStore.effectiveFocusFill
                                  : const Color(0xFF111520)),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isMoving
                                ? accent
                                : (focused ? accent : Colors.white12),
                            width: isMoving || focused ? 2.0 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(
                              '${i + 1}.',
                              style: TextStyle(
                                color: isMoving ? accent : Colors.white54,
                                fontSize: FloxTypography.bodyTitleSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                order[i],
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: FloxTypography.bodyTitleSize,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (isMoving) ...[
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _movePriorityItem(-1),
                                icon: const Icon(
                                  Icons.arrow_upward_rounded,
                                  size: 17,
                                  color: Colors.white,
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _movePriorityItem(1),
                                icon: const Icon(
                                  Icons.arrow_downward_rounded,
                                  size: 17,
                                  color: Colors.white,
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  setState(() {
                                    _movingSubtitleIndex = null;
                                    _moveBackupOrder = null;
                                  });
                                  _saveExtended();
                                },
                                child: Text(
                                  'Done',
                                  style: TextStyle(
                                    color: accent,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ] else
                              const Icon(
                                Icons.drag_indicator_rounded,
                                size: 17,
                                color: Colors.white38,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                if (i < order.length - 1) const SizedBox(height: 6),
              ],
            ],
          ),
          _groupedCard(
            heading: 'Captions & Styling',
            children: [
              _PaneToggleRow(
                icon: Icons.subtitles_rounded,
                title: 'Auto-Attach Provider Subtitles',
                subtitle:
                    'Automatically select English or default embedded subtitles on IPTV start',
                value: FloxExtendedSettingsStore.autoAttachIptvSubtitles,
                onChanged: (v) {
                  setState(() {
                    FloxExtendedSettingsStore.autoAttachIptvSubtitles = v;
                  });
                  _saveExtended();
                },
              ),
              const SizedBox(height: 6),
              _PaneToggleRow(
                icon: Icons.hearing_rounded,
                title: 'AI Live Captions (Beta)',
                subtitle:
                    'Show live captioning cues when streams have no embedded subtitle track',
                value: FloxExtendedSettingsStore.aiLiveCaptionsBeta,
                onChanged: (v) {
                  setState(() {
                    FloxExtendedSettingsStore.aiLiveCaptionsBeta = v;
                  });
                  _saveExtended();
                },
              ),
              const SizedBox(height: 6),
              _PaneActionRow(
                icon: Icons.translate_rounded,
                title: 'Preferred Subtitle Language',
                subtitle: 'Primary subtitle language selected automatically',
                trailingValue: FloxExtendedSettingsStore.preferredSubLang,
                onTap: () => _pickString(
                  title: 'Preferred Subtitle Language',
                  current: FloxExtendedSettingsStore.preferredSubLang,
                  options: const [
                    'English',
                    'Hindi',
                    'Spanish',
                    'French',
                    'Japanese',
                    'Off',
                  ],
                  onSelected: (v) =>
                      FloxExtendedSettingsStore.preferredSubLang = v,
                ),
              ),
              const SizedBox(height: 6),
              _PaneActionRow(
                icon: Icons.font_download_outlined,
                title: 'Font Family',
                subtitle: 'Subtitle typeface used during playback',
                trailingValue: FloxExtendedSettingsStore.subtitleFontFamily,
                onTap: () => _pickString(
                  title: 'Subtitle Font Family',
                  current: FloxExtendedSettingsStore.subtitleFontFamily,
                  options: const [
                    'Roboto',
                    'OpenDyslexic',
                    'Monospace',
                    'Serif',
                  ],
                  onSelected: (v) =>
                      FloxExtendedSettingsStore.subtitleFontFamily = v,
                ),
              ),
              const SizedBox(height: 6),
              _PaneActionRow(
                icon: Icons.format_size_rounded,
                title: 'Font Size',
                subtitle: '10-foot Fire TV caption text size',
                trailingValue:
                    '${FloxExtendedSettingsStore.subtitleFontSize.round()} pt',
                onTap: () async {
                  final chosen = await showFloxTvPickerModal<double>(
                    context: context,
                    title: 'Subtitle Font Size',
                    currentValue: FloxExtendedSettingsStore.subtitleFontSize,
                    options: const [
                      FloxTvOption(value: 14.0, label: '14 pt (Compact)'),
                      FloxTvOption(value: 16.0, label: '16 pt'),
                      FloxTvOption(value: 18.0, label: '18 pt (Default)'),
                      FloxTvOption(value: 20.0, label: '20 pt'),
                      FloxTvOption(value: 22.0, label: '22 pt (Large)'),
                      FloxTvOption(value: 26.0, label: '26 pt (Extra Large)'),
                    ],
                  );
                  if (chosen != null && mounted) {
                    setState(
                      () => FloxExtendedSettingsStore.subtitleFontSize = chosen,
                    );
                    _saveExtended();
                  }
                },
              ),
              const SizedBox(height: 6),
              _PaneActionRow(
                icon: Icons.auto_awesome_rounded,
                title: 'Gemini API Key (AI Subtitles)',
                subtitle:
                    'Translate non-English subtitles & generate AI English subtitles from audio',
                trailingValue: FloxSettingsStore.geminiApiKey.trim().isNotEmpty
                    ? 'Configured'
                    : 'Not set',
                onTap: () => showFloxGeminiKeyDialog(
                  context,
                  onSaved: () {
                    if (mounted) setState(() {});
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_subView != 'hub') {
      return Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              _movingSubtitleIndex == null &&
              isTvBackKey(event.logicalKey)) {
            return _handleBack()
                ? KeyEventResult.handled
                : KeyEventResult.ignored;
          }
          return KeyEventResult.ignored;
        },
        child: switch (_subView) {
          'player' => _buildPlayerSubView(),
          'tv' => _buildFloxTvSettingsSubView(),
          'video' => _buildVideoSubView(),
          'audio' => _buildAudioSubView(),
          _ => _buildSubtitlesSubView(),
        },
      );
    }

    return ListView(
      padding: const EdgeInsets.only(right: 6, bottom: 28),
      children: [
        const _PaneSectionHeader(
          eyebrow: 'PLAYBACK',
          title: 'Playback without surprises.',
          subtitle: 'Configure OmiaTV Player, Live TV layout, Video, Audio, and Subtitles.',
        ),
        const SizedBox(height: 16),
        _PaneActionRow(
          focusNode: _hubPlayerFocus,
          icon: Icons.smart_display_rounded,
          title: 'Player',
          subtitle: 'OmiaTV Media3 ExoPlayer, watch history, skip segments & buffering',
          trailingValue: 'OmiaTV Player',
          onTap: () => setState(() => _subView = 'player'),
        ),
        const SizedBox(height: 8),
        _PaneActionRow(
          focusNode: _hubTvFocus,
          icon: Icons.live_tv_rounded,
          title: 'Live TV & Guide (OmiaTV)',
          subtitle:
              'Channel screen layout, Startup options, EPG time offset & Remote control shortcuts',
          trailingValue: FloxExtendedSettingsStore.iptvScreenLayout,
          onTap: () => setState(() => _subView = 'tv'),
        ),
        const SizedBox(height: 8),
        _PaneActionRow(
          focusNode: _hubVideoFocus,
          icon: Icons.movie_filter_rounded,
          title: 'Video',
          subtitle:
              'Default aspect, video decoder, Dolby Vision & playback learning',
          trailingValue: FloxExtendedSettingsStore.defaultAspectRatio,
          onTap: () => setState(() => _subView = 'video'),
        ),
        const SizedBox(height: 8),
        _PaneActionRow(
          focusNode: _hubAudioFocus,
          icon: Icons.volume_up_rounded,
          title: 'Audio',
          subtitle: 'Audio defaults, system effects, passthrough & Night Mode',
          trailingValue: FloxExtendedSettingsStore.playbackNightModeLabel,
          onTap: () => setState(() => _subView = 'audio'),
        ),
        const SizedBox(height: 8),
        _PaneActionRow(
          focusNode: _hubSubtitlesFocus,
          icon: Icons.subtitles_rounded,
          title: 'Subtitles',
          subtitle: 'Reorderable subtitle priority & caption defaults',
          trailingValue: FloxExtendedSettingsStore.preferredSubLang,
          onTap: () => setState(() => _subView = 'subtitles'),
        ),
      ],
    );
  }
}

// =========================================================================
// SEC 11A: HOME & DISPLAY PANE (INCLUDES FLOX KEYBOARD TOGGLE)
// =========================================================================
class FloxHomeAndDisplayPane extends StatefulWidget {
  const FloxHomeAndDisplayPane({super.key});

  @override
  State<FloxHomeAndDisplayPane> createState() => _FloxHomeAndDisplayPaneState();
}

class _FloxHomeAndDisplayPaneState extends State<FloxHomeAndDisplayPane> {
  Future<void> _openHomeScreenSubMenu() async {
    await showFloxDialogWithFocusRestore<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => PopScope(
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
            child: Dialog(
              backgroundColor: const Color(0xFF0E131F),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side:
                    BorderSide(color: FloxExtendedSettingsStore.effectiveAccent),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620, maxHeight: 520),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.home_rounded,
                              color: FloxExtendedSettingsStore.effectiveAccent,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Home Screen Settings',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: FloxTypography.sectionHeaderSize,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            FloxTvFocusable(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => Navigator.pop(ctx),
                              builder: (c, f) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: f
                                      ? FloxExtendedSettingsStore
                                          .effectiveFocusFill
                                      : Colors.white10,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'Done',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: FloxTypography.subtitleSize,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: ListView(
                            children: [
                              _PaneToggleRow(
                                autofocus: true,
                                icon: Icons.slideshow_rounded,
                                title: 'Hero Auto-Rotate Backdrop',
                                subtitle:
                                    'Automatically cycle spotlight hero titles every ${FloxExtendedSettingsStore.homeHeroRotateSec}s',
                                value:
                                    FloxExtendedSettingsStore.homeAutoRotateHero,
                                onChanged: (v) {
                                  setModalState(
                                    () => FloxExtendedSettingsStore
                                        .homeAutoRotateHero = v,
                                  );
                                  setState(() {});
                                  _saveExtended();
                                },
                              ),
                          const SizedBox(height: 8),
                          _PaneToggleRow(
                            icon: Icons.play_circle_outline_rounded,
                            title: 'Show Continue Watching Row',
                            subtitle: 'Resume unfinished movies & episodes on Home',
                            value: FloxExtendedSettingsStore.homeShowContinueWatching,
                            onChanged: (v) {
                              setModalState(
                                () => FloxExtendedSettingsStore.homeShowContinueWatching = v,
                              );
                              setState(() {});
                              _saveExtended();
                            },
                          ),
                          const SizedBox(height: 8),
                          _PaneToggleRow(
                            icon: Icons.sync_alt_rounded,
                            title: 'Show Trakt / Simkl Up Next',
                            subtitle: 'Surface synced next episodes directly in Home',
                            value: FloxExtendedSettingsStore.homeShowTrackerUpNext,
                            onChanged: (v) {
                              setModalState(
                                () => FloxExtendedSettingsStore.homeShowTrackerUpNext = v,
                              );
                              setState(() {});
                              _saveExtended();
                            },
                          ),
                          const SizedBox(height: 8),
                          _PaneToggleRow(
                            icon: Icons.bookmark_border_rounded,
                            title: 'Show Watchlist Row',
                            subtitle: 'Quick access to saved profile titles',
                            value: FloxExtendedSettingsStore.homeShowWatchlistRow,
                            onChanged: (v) {
                              setModalState(
                                () => FloxExtendedSettingsStore.homeShowWatchlistRow = v,
                              );
                              setState(() {});
                              _saveExtended();
                            },
                          ),
                          const SizedBox(height: 8),
                          _PaneToggleRow(
                            icon: Icons.collections_bookmark_outlined,
                            title: 'Show Collections Row',
                            subtitle: 'Pin custom Collections on the Home canvas',
                            value: FloxExtendedSettingsStore.homeShowCollectionsRow,
                            onChanged: (v) {
                              setModalState(
                                () => FloxExtendedSettingsStore.homeShowCollectionsRow = v,
                              );
                              setState(() {});
                              _saveExtended();
                            },
                          ),
                          const SizedBox(height: 8),
                          _PaneToggleRow(
                            icon: Icons.movie_creation_outlined,
                            title: 'Show Card Trailer Hints',
                            subtitle: 'Allow trailer action directly from focused home cards',
                            value: FloxExtendedSettingsStore.homeShowCardTrailers,
                            onChanged: (v) {
                              setModalState(
                                () => FloxExtendedSettingsStore.homeShowCardTrailers = v,
                              );
                              setState(() {});
                              _saveExtended();
                            },
                          ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const _PaneSectionHeader(
          eyebrow: 'HOME & DISPLAY',
          title: 'Home canvas rows, hero spotlight & OmiaTV Keyboard.',
          subtitle: 'Control what appears on Home and how Fire TV text entry behaves.',
        ),
        const SizedBox(height: 14),
        _PaneActionRow(
          icon: Icons.home_outlined,
          title: 'Home Screen',
          subtitle: 'Hero rotation, Continue Watching, Up Next, Watchlist & Collections rows',
          trailingValue: 'Customize',
          onTap: _openHomeScreenSubMenu,
        ),
        const SizedBox(height: 8),
        _PaneToggleRow(
          icon: Icons.keyboard_alt_outlined,
          title: 'OmiaTV Keyboard',
          subtitle: 'Use OmiaTV built-in TV keyboard layout for searches, URLs & pairing keys',
          value: FloxExtendedSettingsStore.useFloxKeyboard,
          onChanged: (v) {
            setState(() => FloxExtendedSettingsStore.useFloxKeyboard = v);
            _saveExtended();
          },
        ),
        const SizedBox(height: 8),
        _PanePickerRow<String>(
          icon: Icons.view_carousel_outlined,
          title: 'Catalog Row Density',
          subtitle: 'Vertical spacing between rows on Home, Movies & Series',
          currentValue: FloxExtendedSettingsStore.homeRowDensity,
          displayValue: FloxExtendedSettingsStore.homeRowDensity,
          options: const [
            FloxTvOption(value: 'Compact', label: 'Compact (TV Optimal)'),
            FloxTvOption(value: 'Comfortable', label: 'Comfortable'),
          ],
          onSelected: (v) {
            setState(() => FloxExtendedSettingsStore.homeRowDensity = v);
            _saveExtended();
          },
        ),
      ],
    );
  }
}

// =========================================================================
// SEC 11B: COLLECTIONS PANE
// =========================================================================
class FloxCollectionsPane extends StatefulWidget {
  const FloxCollectionsPane({super.key});

  @override
  State<FloxCollectionsPane> createState() => _FloxCollectionsPaneState();
}

class _FloxCollectionsPaneState extends State<FloxCollectionsPane> {
  Future<void> _showTextImportModal({
    required String title,
    required String hint,
    required Future<void> Function(String input) onSubmit,
  }) async {
    final controller = TextEditingController();
    final inputFocus = FocusNode();
    final saveFocus = FocusNode();
    await showFloxDialogWithFocusRestore<void>(
      context: context,
      builder: (ctx) => PopScope(
        canPop: true,
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent && isTvBackKey(event.logicalKey)) {
              if (MediaQuery.viewInsetsOf(ctx).bottom > 0) {
                FocusScope.of(ctx).unfocus();
                SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
                if (saveFocus.canRequestFocus) saveFocus.requestFocus();
              } else {
                Navigator.pop(ctx);
              }
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: AlertDialog(
            backgroundColor: const Color(0xFF131824),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: FloxExtendedSettingsStore.effectiveAccent),
            ),
            title: Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: FloxTypography.sectionHeaderSize,
                fontWeight: FontWeight.w800,
              ),
            ),
            content: SizedBox(
              width: 440,
              child: FloxTvDialogTextField(
                controller: controller,
                focusNode: inputFocus,
                nextFocusNode: saveFocus,
                autofocus: true,
                textInputAction: TextInputAction.done,
                hintText: hint,
                maxLines: 3,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel',
                    style: TextStyle(color: Colors.white70)),
              ),
              Focus(
                focusNode: saveFocus,
                child: ElevatedButton(
                  onPressed: () async {
                    final raw = controller.text.trim();
                    Navigator.pop(ctx);
                    if (raw.isNotEmpty) {
                      await onSubmit(raw);
                    }
                  },
                  child: const Text('Import / Save'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    controller.dispose();
    inputFocus.dispose();
    saveFocus.dispose();
  }

  void _addCollection(String name, String sourceLabel, List<String> itemIds) {
    setState(() {
      FloxExtendedSettingsStore.collections.insert(
        0,
        FloxCollectionEntry(
          id: 'col_${DateTime.now().millisecondsSinceEpoch}',
          name: name,
          sourceLabel: sourceLabel,
          itemIds: itemIds,
        ),
      );
    });
    _saveExtended();
  }

  void _importRawCollectionJson(String raw, String sourceLabel) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final name = (decoded['name'] ?? 'Imported Collection').toString();
        final ids = (decoded['itemIds'] ?? decoded['items'] ?? const [])
            .map((e) => e is Map ? (e['id'] ?? '').toString() : e.toString())
            .where((e) => e.isNotEmpty)
            .toList()
            .cast<String>();
        _addCollection(name, sourceLabel, ids);
        return;
      }
      if (decoded is List) {
        for (final entry in decoded) {
          if (entry is Map<String, dynamic>) {
            _addCollection(
              (entry['name'] ?? 'Imported Collection').toString(),
              sourceLabel,
              const [],
            );
          }
        }
      }
    } catch (_) {
      _addCollection(raw.split('/').last, sourceLabel, const []);
    }
  }

  Future<void> _importFromFile() async {
    final fileOptions = <FloxTvOption<String>>[];
    if (!kIsWeb) {
      final found = flox_io.listLocalFiles(
        const [
          '/sdcard/Download',
          '/storage/emulated/0/Download',
        ],
        const ['.json'],
      );
      for (final f in found) {
        fileOptions.add(
          FloxTvOption(
            value: f.path,
            label: f.name,
            subtitle: f.path,
          ),
        );
      }
    }

    if (fileOptions.isEmpty) {
      await _showTextImportModal(
        title: kIsWeb ? 'Paste Collection JSON' : 'Import Collection from File Path',
        hint: kIsWeb
            ? '{"name":"My Picks","itemIds":["tt0816692"]}'
            : '/sdcard/Download/my_collection.json',
        onSubmit: (path) async {
          if (kIsWeb) {
            _importRawCollectionJson(path, 'JSON');
          } else {
            final text = await flox_io.readLocalTextFile(path);
            if (text != null) {
              _importRawCollectionJson(text, 'File');
            }
          }
        },
      );
      return;
    }

    final chosen = await showFloxTvPickerModal<String>(
      context: context,
      title: 'Select Collection JSON File',
      currentValue: fileOptions.first.value,
      options: fileOptions,
    );
    if (chosen != null && !kIsWeb) {
      final text = await flox_io.readLocalTextFile(chosen);
      if (text != null) {
        _importRawCollectionJson(text, 'File');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const _PaneSectionHeader(
          eyebrow: 'COLLECTIONS',
          title: 'Curated shelves, imported JSON & folder behavior.',
          subtitle: 'Create, import from file/link/JSON, toggle GIF covers & tabbed folders.',
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _showTextImportModal(
                title: 'Create Collection',
                hint: 'Collection name (e.g. Sci-Fi Favorites)',
                onSubmit: (name) async => _addCollection(name, 'Local', const []),
              ),
              builder: (c, f) => _chipButton(Icons.add_rounded, 'Create', f),
            ),
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(10),
              onTap: _importFromFile,
              builder: (c, f) =>
                  _chipButton(Icons.upload_file_rounded, 'Import from File', f),
            ),
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _showTextImportModal(
                title: 'Import Collection from Link',
                hint: 'https://example.com/collections.json',
                onSubmit: (url) async {
                  try {
                    final res = await http
                        .get(Uri.parse(url))
                        .timeout(const Duration(seconds: 6));
                    if (res.statusCode == 200) {
                      _importRawCollectionJson(res.body, 'Link');
                    }
                  } catch (_) {}
                },
              ),
              builder: (c, f) =>
                  _chipButton(Icons.link_rounded, 'Import from Link', f),
            ),
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _showTextImportModal(
                title: 'Paste Collection JSON',
                hint: '{"name":"My Picks","itemIds":["tt0816692"]}',
                onSubmit: (raw) async => _importRawCollectionJson(raw, 'JSON'),
              ),
              builder: (c, f) =>
                  _chipButton(Icons.data_object_rounded, 'Paste JSON', f),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _PaneToggleRow(
          icon: Icons.visibility_off_outlined,
          title: 'Hide collection names',
          subtitle: 'Display clean poster/banner artwork without overlaid collection titles',
          value: FloxExtendedSettingsStore.hideCollectionNames,
          onChanged: (v) {
            setState(() => FloxExtendedSettingsStore.hideCollectionNames = v);
            _saveExtended();
          },
        ),
        const SizedBox(height: 8),
        _PanePickerRow<String>(
          icon: Icons.gif_box_outlined,
          title: 'GIF Playback Mode',
          subtitle: 'Control animated collection covers on TV',
          currentValue: FloxExtendedSettingsStore.collectionGifMode,
          displayValue: FloxExtendedSettingsStore.collectionGifMode,
          options: const [
            FloxTvOption(value: 'Auto', label: 'Auto (Animate continuously)'),
            FloxTvOption(value: 'On Focus Only', label: 'On Focus Only (Save GPU)'),
            FloxTvOption(value: 'Static', label: 'Static Cover Image'),
          ],
          onSelected: (v) {
            setState(() => FloxExtendedSettingsStore.collectionGifMode = v);
            _saveExtended();
          },
        ),
        const SizedBox(height: 8),
        _PaneToggleRow(
          icon: Icons.tab_rounded,
          title: 'Tabbed folders',
          subtitle: 'Group nested collection categories as horizontal TV tabs',
          value: FloxExtendedSettingsStore.collectionTabbedFolders,
          onChanged: (v) {
            setState(
              () => FloxExtendedSettingsStore.collectionTabbedFolders = v,
            );
            _saveExtended();
          },
        ),
        const SizedBox(height: 14),
        Text(
          'SAVED COLLECTIONS (${FloxExtendedSettingsStore.collections.length})',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.55),
            fontSize: FloxTypography.badgeSize,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 8),
        for (final col in FloxExtendedSettingsStore.collections) ...[
          _PaneActionRow(
            icon: Icons.collections_bookmark_rounded,
            title: col.name,
            subtitle: '${col.sourceLabel} • ${col.itemIds.length} titles • ${col.isEnabled ? 'Visible on Home' : 'Hidden'}',
            trailingValue: col.isEnabled ? 'Active' : 'Hidden',
            onTap: () async {
              final action = await showFloxTvPickerModal<String>(
                context: context,
                title: col.name,
                currentValue: col.isEnabled ? 'toggle' : 'toggle',
                options: [
                  FloxTvOption(
                    value: 'toggle',
                    label: col.isEnabled ? 'Hide from Home' : 'Show on Home',
                  ),
                  const FloxTvOption(
                    value: 'delete',
                    label: 'Delete Collection',
                    labelColor: Color(0xFFF87171),
                  ),
                ],
              );
              if (action == 'toggle') {
                setState(() => col.isEnabled = !col.isEnabled);
                _saveExtended();
              } else if (action == 'delete') {
                setState(() => FloxExtendedSettingsStore.collections.remove(col));
                _saveExtended();
              }
            },
          ),
          const SizedBox(height: 6),
        ],
      ],
    );
  }

  Widget _chipButton(IconData icon, String label, bool focused) {
    final accent = FloxExtendedSettingsStore.effectiveAccent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      decoration: BoxDecoration(
        color: focused
            ? FloxExtendedSettingsStore.effectiveFocusFill
            : FloxExtendedSettingsStore.effectiveSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: focused ? accent : Colors.white12,
          width: focused ? 2.0 : 1.0,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: focused ? accent : Colors.white70),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: focused ? accent : Colors.white,
              fontSize: FloxTypography.bodyTitleSize,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class FloxAboutPane extends StatefulWidget {
  const FloxAboutPane({super.key});

  @override
  State<FloxAboutPane> createState() => _FloxAboutPaneState();
}

class _FloxAboutPaneState extends State<FloxAboutPane> {
  final ScrollController _scrollController = ScrollController();
  String _currentVersion = FloxVersionService.instance.current.version;
  String _buildNumber = FloxVersionService.instance.current.buildNumber;

  String get _displayVersion =>
      _buildNumber.isNotEmpty ? '$_currentVersion+$_buildNumber' : _currentVersion;

  String get _versionName => _buildNumber.isNotEmpty
      ? 'OmiaTV v$_currentVersion (Build $_buildNumber)'
      : 'OmiaTV v$_currentVersion';

  @override
  void initState() {
    super.initState();
    unawaited(_loadPackageInfo());
  }

  Future<void> _loadPackageInfo() async {
    try {
      final info = await FloxVersionService.instance.load(forceRefresh: kIsWeb);
      if (!mounted) return;
      if (info.version.isEmpty) return;
      setState(() {
        _currentVersion = info.version;
        _buildNumber = info.buildNumber;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _checkAndInstallUpdate() async {
    final updater = UpdateService.instance;
    if (updater.isChecking || updater.isDownloading) return;
    if (updater.hasUpdate) {
      await updater.installAvailableUpdate();
      return;
    }
    final release = await updater.checkForUpdate(force: true);
    if (release != null && release.hasNewer) {
      await updater.installAvailableUpdate();
    }
  }

  void _scrollToEdge({required bool toBottom}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_scrollController.hasClients ||
          !_scrollController.position.hasContentDimensions) {
        return;
      }
      final target =
          toBottom ? _scrollController.position.maxScrollExtent : 0.0;
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final surface = FloxExtendedSettingsStore.effectiveSurface;
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: Scrollbar(
        controller: _scrollController,
        thumbVisibility: true,
        trackVisibility: true,
        thickness: 8,
        radius: const Radius.circular(6),
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.only(right: 12, bottom: 28),
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(16),
              onFocusChange: (focused) {
                if (focused) _scrollToEdge(toBottom: false);
              },
              onTap: () {},
              builder: (_, focused) => Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: FloxBrandColors.matteBlack,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: focused
                        ? kFloxTvAccent
                        : FloxBrandColors.softBlue.withValues(alpha: 0.45),
                    width: focused ? 2.0 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    const FloxBrandLogo(
                      iconSize: 40,
                      fontSize: FloxTypography.heroTitleSize,
                      letterSpacing: 3.4,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color:
                                FloxBrandColors.softBlue.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color:
                                  FloxBrandColors.mint.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Text(
                            'v$_displayVersion',
                            style: const TextStyle(
                              color: FloxBrandColors.mint,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _versionName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.58),
                            fontSize: FloxTypography.subtitleSize,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const OmiaGuideScreen(),
                  ),
                );
              },
              builder: (_, focused) => Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: focused ? kTvFocusGradient : null,
                  color: focused ? null : surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: focused ? kFloxTvAccentLight : Colors.white12,
                    width: focused ? 2.0 : 1.0,
                  ),
                  boxShadow: focused ? const [kFloxTvFocusGlow] : null,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.menu_book_rounded,
                      size: 20,
                      color: focused ? kFloxTvInvertedText : kFloxTvAccent,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'OmiaTV Guide (Setup & Help)',
                            style: TextStyle(
                              color: focused
                                  ? kFloxTvInvertedText
                                  : Colors.white,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Interactive walkthrough for Profiles, Playlists, Debrid, Player & Sync',
                            style: TextStyle(
                              color: focused
                                  ? kFloxTvInvertedText
                                  : Colors.white60,
                              fontSize: FloxTypography.subtitleSize,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: focused ? kFloxTvInvertedText : kFloxTvAccent,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: ListenableBuilder(
                listenable: UpdateService.instance,
                builder: (context, _) {
                  final updater = UpdateService.instance;
                  final isChecking = updater.isChecking;
                  final isDownloading = updater.isDownloading;
                  final progress = updater.downloadProgress;
                  final hasUpdate = updater.hasUpdate;
                  final latestTag = updater.latestVersionTag;
                  final apkUrl = updater.latestApkUrl;
                  final statusText = updater.statusMessage.isNotEmpty
                      ? updater.statusMessage
                      : '$_versionName • Press Check & Install New Version to verify OTA releases.';

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.system_update_rounded,
                            size: 19,
                            color: kFloxTvAccent,
                          ),
                          const SizedBox(width: 9),
                          const Expanded(
                            child: Text(
                              'In-App Version Updater (OTA)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: FloxTypography.sectionHeaderSize,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (latestTag.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: (hasUpdate
                                        ? FloxBrandColors.mint
                                        : kFloxTvAccent)
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: (hasUpdate
                                          ? FloxBrandColors.mint
                                          : kFloxTvAccent)
                                      .withValues(alpha: 0.5),
                                ),
                              ),
                                child: Text(
                                  hasUpdate
                                      ? 'Update Ready: $latestTag'
                                      : 'Latest: $latestTag',
                                  style: const TextStyle(
                                    color: FloxBrandColors.mint,
                                    fontSize: FloxTypography.subtitleSize,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        statusText,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.82),
                          fontSize: FloxTypography.bodyTitleSize,
                        ),
                      ),
                      if (isChecking || isDownloading) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 5,
                            backgroundColor: Colors.white12,
                            color: kFloxTvAccent,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          FloxTvFocusable(
                            borderRadius: BorderRadius.circular(10),
                            onTap: _checkAndInstallUpdate,
                            builder: (_, focused) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 11,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    focused ? kFloxTvAccent : kFloxTvFocusFill,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color:
                                      focused ? Colors.white : kFloxTvAccent,
                                  width: focused ? 2.0 : 1.0,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isChecking || isDownloading
                                        ? Icons.sync_rounded
                                        : (kIsWeb && hasUpdate
                                            ? Icons.refresh_rounded
                                            : Icons
                                                .download_for_offline_rounded),
                                    size: 17,
                                    color: focused
                                        ? Colors.black
                                        : kFloxTvAccent,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    isDownloading
                                        ? (kIsWeb
                                            ? 'Reloading...'
                                            : 'Downloading Update...')
                                        : (isChecking
                                            ? 'Checking Releases...'
                                            : (hasUpdate
                                                ? (kIsWeb
                                                    ? 'Reload New Version'
                                                    : 'Download & Install')
                                                : 'Check & Install New Version')),
                                    style: TextStyle(
                                      color:
                                          focused ? Colors.black : Colors.white,
                                      fontSize: FloxTypography.bodyTitleSize,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (kIsWeb && apkUrl.isNotEmpty)
                            FloxTvFocusable(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () =>
                                  unawaited(updater.openAndroidApkDownload()),
                              builder: (_, focused) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: focused
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xEB141923),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: focused
                                        ? kFloxTvAccent
                                        : Colors.white24,
                                    width: focused ? 2.0 : 1.2,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.android_rounded,
                                      size: 17,
                                      color: focused
                                          ? kFloxTvAccent
                                          : FloxBrandColors.mint,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Download Android / Fire TV APK',
                                      style: TextStyle(
                                        color: focused
                                            ? kFloxTvAccent
                                            : Colors.white,
                                        fontSize: FloxTypography.bodyTitleSize,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (apkUrl.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Package: $apkUrl',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.5),
                            fontSize: FloxTypography.badgeSize,
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const OmiaGuideScreen(),
                  ),
                );
              },
              builder: (_, focused) => Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: focused ? kTvFocusGradient : null,
                  color: focused ? null : surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: focused ? kFloxTvAccentLight : Colors.white12,
                    width: focused ? 2.0 : 1.0,
                  ),
                  boxShadow: focused ? const [kFloxTvFocusGlow] : null,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.menu_book_rounded,
                      size: 20,
                      color: focused ? kFloxTvInvertedText : kFloxTvAccent,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'OmiaTV Guide (Setup & Help)',
                            style: TextStyle(
                              color: focused
                                  ? kFloxTvInvertedText
                                  : Colors.white,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Interactive walkthrough for Profiles, Playlists, Debrid, Player & Sync',
                            style: TextStyle(
                              color: focused
                                  ? kFloxTvInvertedText
                                  : Colors.white60,
                              fontSize: FloxTypography.subtitleSize,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: focused ? kFloxTvInvertedText : kFloxTvAccent,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.new_releases_outlined,
                        size: 19,
                        color: FloxBrandColors.mint,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          'Release Notes • $_versionName',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.sectionHeaderSize,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (FloxChangelogData.releases.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: FloxBrandColors.mint.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: FloxBrandColors.mint.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'What\'s New in ${FloxChangelogData.releases.first.version.replaceFirst('v', '') == _currentVersion ? 'v$_displayVersion' : FloxChangelogData.releases.first.version} — ${FloxChangelogData.releases.first.title}',
                            style: const TextStyle(
                              color: FloxBrandColors.mint,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final bullet
                              in FloxChangelogData.releases.first.changes)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Text(
                                '• $bullet',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  fontSize: FloxTypography.subtitleSize,
                                  height: 1.4,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  ListenableBuilder(
                    listenable: UpdateService.instance,
                    builder: (_, _) {
                      final notes = UpdateService.instance.availableRelease?.notes
                              .trim() ??
                          '';
                      if (!UpdateService.instance.hasUpdate || notes.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color:
                                FloxBrandColors.softBlue.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: FloxBrandColors.softBlue
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            notes,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.86),
                              fontSize: FloxTypography.subtitleSize,
                              height: 1.45,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 310,
                    child: Scrollbar(
                      child: ListView.separated(
                        itemCount: FloxChangelogData.releases.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (_, idx) {
                          final rel = FloxChangelogData.releases[idx];
                          final isCurrent = rel.version.replaceFirst('v', '') ==
                              _currentVersion;
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? FloxBrandColors.softBlue
                                      .withValues(alpha: 0.10)
                                  : Colors.white.withValues(alpha: 0.03),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isCurrent
                                    ? FloxBrandColors.mint
                                        .withValues(alpha: 0.45)
                                    : Colors.white10,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isCurrent
                                            ? FloxBrandColors.mint
                                                .withValues(alpha: 0.18)
                                            : Colors.white10,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        rel.version,
                                        style: TextStyle(
                                          color: isCurrent
                                              ? FloxBrandColors.mint
                                              : Colors.white70,
                                          fontSize: FloxTypography.badgeSize,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        rel.title,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize:
                                              FloxTypography.bodyTitleSize,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                for (final bullet in rel.changes) ...[
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      '• $bullet',
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.76),
                                        fontSize: FloxTypography.subtitleSize,
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _aboutCard(
              surface: surface,
              accent: FloxBrandColors.softBlue,
              icon: Icons.tv_rounded,
              title: 'What is OmiaTV?',
              body:
                  'A unified TV-first media center bringing on-demand movies and series via Real-Debrid & TorBox, Live IPTV with EPG guide & UP NEXT previews, and Sports Hub fixtures together in one fast interface.',
            ),
            const SizedBox(height: 12),
            _aboutCard(
              surface: surface,
              accent: FloxBrandColors.mint,
              icon: Icons.auto_awesome_rounded,
              title: 'Why "OmiaTV"?',
              body:
                  'Built so movies, series, live TV, and live sports stream seamlessly inside a clean, distraction-free Fire TV experience.',
            ),
            const SizedBox(height: 12),
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const OmiaGuideScreen(),
                  ),
                );
              },
              builder: (_, focused) => Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: focused ? kTvFocusGradient : null,
                  color: focused ? null : surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: focused ? kFloxTvAccentLight : Colors.white12,
                    width: focused ? 2.0 : 1.0,
                  ),
                  boxShadow: focused ? const [kFloxTvFocusGlow] : null,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.menu_book_rounded,
                      size: 20,
                      color: focused ? kFloxTvInvertedText : kFloxTvAccent,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'OmiaTV Guide (Setup & Help)',
                            style: TextStyle(
                              color: focused
                                  ? kFloxTvInvertedText
                                  : Colors.white,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Interactive walkthrough for Profiles, Playlists, Debrid, Player & Sync',
                            style: TextStyle(
                              color: focused
                                  ? kFloxTvInvertedText
                                  : Colors.white60,
                              fontSize: FloxTypography.subtitleSize,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: focused ? kFloxTvInvertedText : kFloxTvAccent,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Core USPs',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: FloxTypography.sectionHeaderSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const _AboutUspRow(
                    icon: Icons.live_tv_rounded,
                    title: 'Dominant Live Preview & EPG Stage',
                    desc:
                        'Instant D-pad preview stage with UP NEXT EPG guide and slide-over category drawer.',
                  ),
                  const SizedBox(height: 8),
                  const _AboutUspRow(
                    icon: Icons.dns_rounded,
                    title: 'Multi-Source Debrid + Unified Media3 ExoPlayer',
                    desc:
                        'Real-Debrid & TorBox aggregation paired with OmiaTV singleton Media3 ExoPlayer, SQLite EPG indexing, DoH DNS presets, and custom stream User-Agents.',
                  ),
                  const SizedBox(height: 8),
                  const _AboutUspRow(
                    icon: Icons.shield_outlined,
                    title: 'Inline AI + IMDb Parents Guide',
                    desc:
                        'Spoiler-safe 5-category content advisories with scene context and timestamps.',
                  ),
                  const SizedBox(height: 8),
                  const _AboutUspRow(
                    icon: Icons.gamepad_rounded,
                    title: 'Couch-First D-Pad Architecture',
                    desc:
                        'Crisp TV focus rings, hierarchical Back navigation, Seekr scrubbing, and profile-scoped playback controls.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _buildDownloadAppCard(surface),
            const SizedBox(height: 12),
            // Official unmodified TMDB logo asset slot:
            // Download unmodified SVG/PNG from https://www.themoviedb.org/about/logos-attribution
            // before replacing the neutral text badge below. Do not recolor, distort, flip, or rotate.
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                final uri = Uri.parse('https://www.themoviedb.org');
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              builder: (_, focused) => Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: focused ? const Color(0x2400D4FF) : surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: focused ? kFloxTvAccent : Colors.white12,
                    width: focused ? 2.5 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: const Text(
                            'TMDB',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: FloxTypography.bodyTitleSize,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Credits & Attribution — The Movie Database (TMDB)',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: FloxTypography.sectionHeaderSize,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'https://www.themoviedb.org',
                                style: TextStyle(
                                  color: FloxBrandColors.softBlue
                                      .withValues(alpha: 0.95),
                                  fontSize: FloxTypography.badgeSize,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.open_in_new_rounded,
                          size: 16,
                          color: Colors.white.withValues(alpha: 0.65),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'This product uses the TMDB API but is not endorsed or certified by TMDB.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: FloxTypography.bodyTitleSize,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            FloxTvFocusable(
              borderRadius: BorderRadius.circular(14),
              onFocusChange: (focused) {
                if (focused) _scrollToEdge(toBottom: true);
              },
              onTap: () {},
              builder: (_, focused) => Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: focused ? const Color(0x2400D4FF) : surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: focused ? kFloxTvAccent : Colors.white12,
                    width: focused ? 2.5 : 1.0,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.verified_user_outlined,
                      size: 19,
                      color: FloxBrandColors.mint,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'OmiaTV is currently free for private testing and is not selling Pro plans, paid upgrades, or activation codes. Anyone asking you for payment for OmiaTV is unauthorized.',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: FloxTypography.bodyTitleSize,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }

  Future<void> _copyDownloadValue(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied: $value'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _buildDownloadAppCard(Color surface) {
    final rows = [
      (
        label: 'Short Code',
        value: FloxVersionService.downloadShortCode,
      ),
      (
        label: 'Short URL',
        value: FloxVersionService.downloadShortUrl,
      ),
      (
        label: 'Direct APK',
        value: FloxVersionService.directLatestApkUrl,
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.download_for_offline_rounded,
                size: 19,
                color: FloxBrandColors.mint,
              ),
              SizedBox(width: 9),
              Text(
                'Download / Update App',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: FloxTypography.sectionHeaderSize,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          rows[i].label,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.62),
                            fontSize: FloxTypography.badgeSize,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        SelectableText(
                          rows[i].value,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: FloxTypography.bodyTitleSize,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  FloxTvFocusable(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () =>
                        _copyDownloadValue(rows[i].label, rows[i].value),
                    builder: (_, focused) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: focused
                            ? kFloxTvAccent
                            : FloxBrandColors.softBlue.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: focused
                              ? Colors.white
                              : FloxBrandColors.softBlue.withValues(alpha: 0.55),
                          width: focused ? 1.8 : 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.copy_rounded,
                            size: 14,
                            color: focused ? Colors.black : Colors.white,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Copy',
                            style: TextStyle(
                              color: focused ? Colors.black : Colors.white,
                              fontSize: FloxTypography.badgeSize,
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
          ],
        ],
      ),
    );
  }

  Widget _aboutCard({
    required Color surface,
    required Color accent,
    required IconData icon,
    required String title,
    required String body,
  }) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(14),
      onTap: () {},
      builder: (_, focused) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: focused ? const Color(0x2400D4FF) : surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: focused ? kFloxTvAccent : Colors.white12,
            width: focused ? 2.5 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 19, color: accent),
                const SizedBox(width: 9),
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: FloxTypography.sectionHeaderSize,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              body,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.78),
                fontSize: FloxTypography.bodyTitleSize,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AboutUspRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String desc;

  const _AboutUspRow({
    required this.icon,
    required this.title,
    required this.desc,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      borderRadius: BorderRadius.circular(10),
      onTap: () {},
      builder: (_, focused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: focused ? kFloxTvFocusFill : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: focused ? kFloxTvAccent : Colors.transparent,
            width: focused ? 1.5 : 1.0,
          ),
          boxShadow: focused ? kFloxTvDoubleRingShadows : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                icon,
                size: 16,
                color: focused ? kFloxTvInvertedText : FloxBrandColors.softBlue,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: focused ? kFloxTvInvertedText : Colors.white,
                      fontSize: FloxTypography.bodyTitleSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    desc,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: FloxTypography.subtitleSize,
                      height: 1.35,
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

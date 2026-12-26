import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flox_qr_import.dart';
import 'flox_typography.dart';
import 'flox_version_service.dart';
import 'profile_screen.dart';
import 'services/update_service.dart';
import 'tv_focus.dart';
import 'vod_screen.dart';

enum OmiaGuideAction {
  switchProfile,
  openPlaylists,
  openExplore,
  openSportsHub,
  openMovies,
  parentalControls,
  openSettings,
  openAddons,
  playbackSettings,
  openLiveTv,
  openSync,
  checkUpdates,
}

class _GuideStep {
  final String number;
  final String title;
  final String description;
  final String? actionLabel;
  final OmiaGuideAction? action;

  const _GuideStep({
    required this.number,
    required this.title,
    required this.description,
    this.actionLabel,
    this.action,
  });
}

class _GuideTopic {
  final String id;
  final String label;
  final String subtitle;
  final IconData icon;
  final List<_GuideStep> steps;

  const _GuideTopic({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.steps,
  });
}

const List<_GuideTopic> _kGuideTopics = [
  _GuideTopic(
    id: 'quick_start',
    label: 'Quick Start',
    subtitle: 'Get OmiaTV set up on Fire TV, Android, or Web in minutes.',
    icon: Icons.rocket_launch_rounded,
    steps: [
      _GuideStep(
        number: '01',
        title: 'Pick or Lock Your TV Profile',
        description:
            'Configure a 4-digit Parental PIN and maturity rating limits per viewer profile.',
        actionLabel: 'Switch Profile >',
        action: OmiaGuideAction.switchProfile,
      ),
      _GuideStep(
        number: '02',
        title: 'Add IPTV Playlists & Sources',
        description:
            'Import M3U/M3U8 playlists, Xtream Codes logins, or Stalker Portals.',
        actionLabel: 'Open Playlists >',
        action: OmiaGuideAction.openPlaylists,
      ),
      _GuideStep(
        number: '03',
        title: 'Explore, Search & Discover',
        description:
            'Use the unified 2-tab Explore screen (landing on Search) to browse all sources.',
        actionLabel: 'Open Explore >',
        action: OmiaGuideAction.openExplore,
      ),
      _GuideStep(
        number: '04',
        title: 'Remote Navigation & Pinning',
        description:
            'Navigate with D-pad, Pin verified SportsHub channels, and Favourite Live TV channels.',
        actionLabel: 'Open SportsHub >',
        action: OmiaGuideAction.openSportsHub,
      ),
    ],
  ),
  _GuideTopic(
    id: 'playlists_epg',
    label: 'Add Playlists & EPG',
    subtitle: 'Connect live channels, XMLTV EPG guides, and VOD catalogs.',
    icon: Icons.live_tv_rounded,
    steps: [
      _GuideStep(
        number: '01',
        title: 'From URL / M3U8 & Xtream Login',
        description:
            'Enter your M3U playlist URL or Xtream server credentials for instant channel & VOD sync.',
        actionLabel: 'Open Playlists >',
        action: OmiaGuideAction.openPlaylists,
      ),
      _GuideStep(
        number: '02',
        title: 'From File & Stalker Portal',
        description:
            'Load local #EXTM3U files or connect MAC-authenticated Stalker Portals.',
        actionLabel: 'Open Playlists >',
        action: OmiaGuideAction.openPlaylists,
      ),
      _GuideStep(
        number: '03',
        title: 'Unlimited VOD & Series Language Tree',
        description:
            'Browse expandable language folders with full, uncapped provider movie & series catalogs.',
        actionLabel: 'Open Movies >',
        action: OmiaGuideAction.openMovies,
      ),
      _GuideStep(
        number: '04',
        title: 'Parental Lock for (18+) Categories',
        description:
            'Protect restricted categories and mature titles behind your 4-digit profile PIN.',
        actionLabel: 'Parental Controls >',
        action: OmiaGuideAction.parentalControls,
      ),
    ],
  ),
  _GuideTopic(
    id: 'debrid_addons',
    label: 'Debrid & Add-ons',
    subtitle: 'Stream cached 4K releases and manage catalog add-ons.',
    icon: Icons.extension_rounded,
    steps: [
      _GuideStep(
        number: '01',
        title: 'Connect Real-Debrid / TorBox API',
        description:
            'Link your Debrid token in Settings to unlock instant cached 4K priority streams.',
        actionLabel: 'Open Settings >',
        action: OmiaGuideAction.openSettings,
      ),
      _GuideStep(
        number: '02',
        title: 'Install External & Catalog Add-ons',
        description:
            'Enable community catalog and stream add-ons like Flix-Streams and Easynews.',
        actionLabel: 'Open Add-ons >',
        action: OmiaGuideAction.openAddons,
      ),
      _GuideStep(
        number: '03',
        title: 'Best Stream Available • Verified',
        description:
            'Look for explicit 4K, EN Audio, and EN Sub badges on verified stream cards.',
        actionLabel: 'Open Explore >',
        action: OmiaGuideAction.openExplore,
      ),
      _GuideStep(
        number: '04',
        title: 'Source Diagnostics',
        description:
            'Inspect add-on health, response timeouts, and active stream counts inside Settings.',
        actionLabel: 'Open Settings >',
        action: OmiaGuideAction.openSettings,
      ),
    ],
  ),
  _GuideTopic(
    id: 'player_subtitles',
    label: 'Player & Subtitles',
    subtitle: 'Tune live buffering, audio compatibility, and subtitle sync.',
    icon: Icons.subtitles_rounded,
    steps: [
      _GuideStep(
        number: '01',
        title: 'Live Edge Reconnect & Buffering',
        description:
            'Automatic live-edge recovery and tuned HLS/MPEG-TS buffers prevent replay loops.',
        actionLabel: 'Playback Settings >',
        action: OmiaGuideAction.playbackSettings,
      ),
      _GuideStep(
        number: '02',
        title: 'Subtitle Sync Offset',
        description:
            'Nudge subtitle timing (-0.5s / -0.1s / Reset / +0.1s / +0.5s) live without restarting.',
        actionLabel: 'Playback Settings >',
        action: OmiaGuideAction.playbackSettings,
      ),
      _GuideStep(
        number: '03',
        title: 'Top-of-Screen Single-Line Subtitles',
        description:
            'Position captions below the live clock overlay to keep sports scoreboards clear.',
        actionLabel: 'Playback Settings >',
        action: OmiaGuideAction.playbackSettings,
      ),
      _GuideStep(
        number: '04',
        title: 'Live Player Overlay Controls',
        description:
            'Use Sources, Audio, Subtitles, Aspect, Pin, and Favourite buttons right on the OSD.',
        actionLabel: 'Open Live TV >',
        action: OmiaGuideAction.openLiveTv,
      ),
    ],
  ),
  _GuideTopic(
    id: 'updates_sync',
    label: 'Updates & Sync',
    subtitle: 'Keep your config synced and your app build up to date.',
    icon: Icons.system_update_rounded,
    steps: [
      _GuideStep(
        number: '01',
        title: 'Firebase Cloud / QR Device Pairing',
        description:
            'Sync provider configs, playlists, and profile preferences across your TV & devices.',
        actionLabel: 'Open Sync >',
        action: OmiaGuideAction.openSync,
      ),
      _GuideStep(
        number: '02',
        title: 'Check Current Version & Build',
        description:
            'Inspect your installed build and fetch the latest OTA release anytime.',
        actionLabel: 'Check Updates >',
        action: OmiaGuideAction.checkUpdates,
      ),
      _GuideStep(
        number: '03',
        title: 'Enable Install Unknown Apps on Fire TV',
        description:
            'Allow OmiaTV in Device Settings > My Fire TV > Developer Options for direct APK updates.',
      ),
      _GuideStep(
        number: '04',
        title: 'Keep Cache Lean on Fire TV',
        description:
            'Clear artwork and temp caches from Settings whenever storage runs low.',
        actionLabel: 'Open Settings >',
        action: OmiaGuideAction.openSettings,
      ),
    ],
  ),
];

/// Interactive 2-pane Setup & Help Guide screen with solid `#00D4FF` D-pad cursor.
class OmiaGuideScreen extends StatefulWidget {
  final VoidCallback? onBackToHome;
  final void Function(OmiaGuideAction action)? onAction;

  const OmiaGuideScreen({
    super.key,
    this.onBackToHome,
    this.onAction,
  });

  @override
  State<OmiaGuideScreen> createState() => _OmiaGuideScreenState();
}

class _OmiaGuideScreenState extends State<OmiaGuideScreen> {
  int _selectedTopicIndex = 0;
  final FocusNode _homeBtnNode = FocusNode(debugLabel: 'guide_home_btn');
  final List<FocusNode> _topicNodes = List.generate(
    _kGuideTopics.length,
    (i) => FocusNode(debugLabel: 'guide_topic_$i'),
  );
  final List<FocusNode> _stepActionNodes = List.generate(
    4,
    (i) => FocusNode(debugLabel: 'guide_step_action_$i'),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      safeRequestFocus(_homeBtnNode, isMounted: () => mounted);
    });
  }

  @override
  void dispose() {
    _homeBtnNode.dispose();
    for (final n in _topicNodes) {
      n.dispose();
    }
    for (final n in _stepActionNodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _handleBack() {
    if (widget.onBackToHome != null) {
      widget.onBackToHome!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _runAction(OmiaGuideAction action) {
    if (widget.onAction != null) {
      widget.onAction!(action);
      return;
    }
    switch (action) {
      case OmiaGuideAction.switchProfile:
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ProfileSelectionScreen()),
        );
      case OmiaGuideAction.openMovies:
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const FloxVodScreen(initialKind: 'movie'),
          ),
        );
      case OmiaGuideAction.openSync:
        FloxQrImportService.showImportDialog(
          context,
          initialTarget: FloxQrTarget.all,
        );
      case OmiaGuideAction.checkUpdates:
        UpdateService.instance.checkForUpdate(force: true);
        FloxVersionService.showChangelogModal(context);
      case OmiaGuideAction.openPlaylists:
      case OmiaGuideAction.openExplore:
      case OmiaGuideAction.openSportsHub:
      case OmiaGuideAction.parentalControls:
      case OmiaGuideAction.openSettings:
      case OmiaGuideAction.openAddons:
      case OmiaGuideAction.playbackSettings:
      case OmiaGuideAction.openLiveTv:
        _handleBack();
    }
  }

  @override
  Widget build(BuildContext context) {
    final topic = _kGuideTopics[_selectedTopicIndex];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF090B10),
        body: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Header Bar
                Container(
                  padding: const EdgeInsets.fromLTRB(28, 14, 28, 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0C1220),
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(0),
                        child: _GuidePillButton(
                          focusNode: _homeBtnNode,
                          icon: Icons.arrow_back_rounded,
                          label: 'Home',
                          onTap: _handleBack,
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Text(
                        'OmiaTV Guide',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: FloxTypography.sectionHeaderSize,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF141B2D),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: kFloxTvAccent.withValues(alpha: 0.45),
                          ),
                        ),
                        child: const Text(
                          'Setup & Help',
                          style: TextStyle(
                            color: kFloxTvAccent,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(1),
                        child: _GuidePillButton(
                          icon: Icons.qr_code_2_rounded,
                          label: 'QR Sync / Pair',
                          onTap: () => _runAction(OmiaGuideAction.openSync),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(2),
                        child: _GuidePillButton(
                          icon: Icons.system_update_rounded,
                          label: 'Check Updates',
                          onTap: () => _runAction(OmiaGuideAction.checkUpdates),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(3),
                        child: _GuidePillButton(
                          icon: Icons.person_outline_rounded,
                          label: 'Profile',
                          onTap: () =>
                              _runAction(OmiaGuideAction.switchProfile),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FocusTraversalOrder(
                        order: const NumericFocusOrder(4),
                        child: _GuidePillButton(
                          icon: Icons.settings_outlined,
                          label: 'Settings',
                          onTap: () => _runAction(OmiaGuideAction.openSettings),
                        ),
                      ),
                    ],
                  ),
                ),

                // Main 2-Pane Body
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Left Pane: TOPICS Sidebar Rail
                      Container(
                        width: 270,
                        padding: const EdgeInsets.fromLTRB(22, 18, 16, 18),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0B0F1A),
                          border: Border(
                            right: BorderSide(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(left: 8, bottom: 10),
                              child: Text(
                                'TOPICS',
                                style: TextStyle(
                                  color: Colors.white54,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.3,
                                ),
                              ),
                            ),
                            for (var i = 0; i < _kGuideTopics.length; i++) ...[
                              FocusTraversalOrder(
                                order: NumericFocusOrder(10.0 + i),
                                child: _GuideTopicRow(
                                  focusNode: _topicNodes[i],
                                  topic: _kGuideTopics[i],
                                  selected: _selectedTopicIndex == i,
                                  onTap: () =>
                                      setState(() => _selectedTopicIndex = i),
                                  onMoveRight: () {
                                    for (final node in _stepActionNodes) {
                                      if (safeRequestFocus(
                                        node,
                                        isMounted: () => mounted,
                                      )) {
                                        break;
                                      }
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(height: 6),
                            ],
                          ],
                        ),
                      ),

                      // Right Pane: Topic Header + Numbered Step Cards
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(26, 20, 28, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF141B2D),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: kFloxTvAccent.withValues(
                                          alpha: 0.4,
                                        ),
                                      ),
                                    ),
                                    child: Icon(
                                      topic.icon,
                                      color: kFloxTvAccent,
                                      size: 22,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          topic.label,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize:
                                                FloxTypography.sectionHeaderSize,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          topic.subtitle,
                                          style: const TextStyle(
                                            color: Colors.white60,
                                            fontSize:
                                                FloxTypography.subtitleSize,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF141B2D),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: Colors.white12),
                                    ),
                                    child: Text(
                                      '${topic.steps.length} Steps',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Expanded(
                                child: ListView.separated(
                                  itemCount: topic.steps.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 10),
                                  itemBuilder: (_, idx) {
                                    final step = topic.steps[idx];
                                    final actionNode =
                                        idx < _stepActionNodes.length
                                            ? _stepActionNodes[idx]
                                            : null;
                                    return Container(
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF101624),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: Colors.white
                                              .withValues(alpha: 0.1),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 38,
                                            height: 38,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF162032),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                color: kFloxTvAccent.withValues(
                                                  alpha: 0.4,
                                                ),
                                              ),
                                            ),
                                            child: Text(
                                              step.number,
                                              style: const TextStyle(
                                                color: kFloxTvAccent,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 14),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  step.title,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                                const SizedBox(height: 3),
                                                Text(
                                                  step.description,
                                                  style: const TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 12.5,
                                                    height: 1.35,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (step.actionLabel != null &&
                                              step.action != null) ...[
                                            const SizedBox(width: 14),
                                            FocusTraversalOrder(
                                              order:
                                                  NumericFocusOrder(30.0 + idx),
                                              child: _GuidePillButton(
                                                focusNode: actionNode,
                                                label: step.actionLabel!,
                                                onTap: () =>
                                                    _runAction(step.action!),
                                                onMoveLeft: () {
                                                  safeRequestFocus(
                                                    _topicNodes[
                                                        _selectedTopicIndex],
                                                    isMounted: () => mounted,
                                                  );
                                                },
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Bottom Key-Hint Bar
                Container(
                  padding: const EdgeInsets.fromLTRB(28, 10, 28, 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0C1220),
                    border: Border(
                      top: BorderSide(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Text(
                        'D-Pad Select Card  •  OK Action  •  Back Exit to Home',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      ValueListenableBuilder<FloxAppVersionInfo>(
                        valueListenable:
                            FloxVersionService.instance.versionNotifier,
                        builder: (_, info, _) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141B2D),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Text(
                            info.versionTag,
                            style: const TextStyle(
                              color: kFloxTvAccent,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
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

class _GuidePillButton extends StatelessWidget {
  final FocusNode? focusNode;
  final IconData? icon;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onMoveLeft;

  const _GuidePillButton({
    this.focusNode,
    this.icon,
    required this.label,
    required this.onTap,
    this.onMoveLeft,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      scaleOnFocus: 1.03,
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      onKeyEvent: onMoveLeft == null
          ? null
          : (_, event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                onMoveLeft!();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          gradient: focused ? kTvFocusGradient : null,
          color: focused ? null : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: focused ? kFloxTvAccentLight : Colors.white24,
            width: focused ? 2.0 : 1.0,
          ),
          boxShadow: focused ? const [kFloxTvFocusGlow] : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 15,
                color: focused ? kFloxTvInvertedText : Colors.white70,
              ),
              const SizedBox(width: 7),
            ],
            Text(
              label,
              style: TextStyle(
                color: focused ? kFloxTvInvertedText : Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuideTopicRow extends StatelessWidget {
  final FocusNode focusNode;
  final _GuideTopic topic;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onMoveRight;

  const _GuideTopicRow({
    required this.focusNode,
    required this.topic,
    required this.selected,
    required this.onTap,
    required this.onMoveRight,
  });

  @override
  Widget build(BuildContext context) {
    return FloxTvFocusable(
      focusNode: focusNode,
      scaleOnFocus: 1.03,
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowRight) {
          onMoveRight();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      builder: (_, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          gradient: focused ? kTvFocusGradient : null,
          color: focused
              ? null
              : selected
                  ? const Color(0xFF142033)
                  : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: focused
                ? kFloxTvAccentLight
                : selected
                    ? kFloxTvAccent.withValues(alpha: 0.45)
                    : Colors.white.withValues(alpha: 0.08),
            width: focused ? 2.0 : 1.0,
          ),
          boxShadow: focused ? const [kFloxTvFocusGlow] : null,
        ),
        child: Row(
          children: [
            Icon(
              topic.icon,
              size: 17,
              color: focused
                  ? kFloxTvInvertedText
                  : selected
                      ? kFloxTvAccent
                      : Colors.white60,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                topic.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: focused ? kFloxTvInvertedText : Colors.white,
                  fontSize: 13.5,
                  fontWeight:
                      focused || selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
            if (focused || selected)
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: focused ? kFloxTvInvertedText : kFloxTvAccent,
              ),
          ],
        ),
      ),
    );
  }
}

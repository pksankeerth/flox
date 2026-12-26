import 'package:flutter/material.dart';
import '../flox_typography.dart';
import '../flox_version_service.dart';
import '../iptv_ingestion.dart';
import '../profile_storage.dart';
import '../services/flox_nav_shell.dart';
import '../services/update_service.dart';

const Color kAuroraCyan = Color(0xFF00D4FF);

class AuroraPreviewHighlight {
  final IconData icon;
  final String text;
  const AuroraPreviewHighlight(this.icon, this.text);
}

class AuroraPreviewSpec {
  final String title;
  final String pillSubtitle;
  final IconData heroIcon;
  final List<AuroraPreviewHighlight> highlights;
  final String? metricsKind; // 'iptv_all' | 'iptv_live' | 'iptv_vod' | 'iptv_series' | 'settings' | 'profile'
  final String ctaLabel;

  const AuroraPreviewSpec({
    required this.title,
    required this.pillSubtitle,
    required this.heroIcon,
    required this.highlights,
    this.metricsKind,
    this.ctaLabel = 'Press OK to Launch →',
  });
}

AuroraPreviewSpec auroraPreviewForMenuIndex(int index) {
  return switch (index) {
    0 => const AuroraPreviewSpec(
        title: 'Explore',
        pillSubtitle: 'Search • Discover',
        heroIcon: Icons.explore_outlined,
        highlights: [
          AuroraPreviewHighlight(
            Icons.search_rounded,
            'Instant search across Movies, Series & Live TV',
          ),
          AuroraPreviewHighlight(
            Icons.tune_rounded,
            '7 cumulative Discover filters: Genre, Year, Rating & more',
          ),
          AuroraPreviewHighlight(
            Icons.layers_rounded,
            'Unified results from all enabled sources',
          ),
        ],
      ),
    1 => const AuroraPreviewSpec(
        title: 'Home',
        pillSubtitle: 'Personalized Hub',
        heroIcon: Icons.home_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.auto_awesome_rounded,
            'Curated hero spotlight & trending carousels',
          ),
          AuroraPreviewHighlight(
            Icons.play_circle_outline_rounded,
            'Continue Watching synced across your profile',
          ),
          AuroraPreviewHighlight(
            Icons.dashboard_customize_rounded,
            'Quick-launch rows for Movies, Series & Live',
          ),
        ],
      ),
    2 => const AuroraPreviewSpec(
        title: 'OTT Hub',
        pillSubtitle: 'Sports • Indian • Global',
        heroIcon: Icons.apps_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.sports_rounded,
            'Live & upcoming sports fixtures and channels',
          ),
          AuroraPreviewHighlight(
            Icons.tv_rounded,
            'Regional Indian OTT catalogs & originals',
          ),
          AuroraPreviewHighlight(
            Icons.public_rounded,
            'Global streaming libraries with rating filters',
          ),
        ],
      ),
    3 => const AuroraPreviewSpec(
        title: 'IPTV',
        pillSubtitle: '24/7 Channels & EPG',
        heroIcon: Icons.live_tv_rounded,
        metricsKind: 'iptv_all',
        highlights: [
          AuroraPreviewHighlight(
            Icons.live_tv_rounded,
            'Live TV channels with full XMLTV EPG guide',
          ),
          AuroraPreviewHighlight(
            Icons.movie_outlined,
            'On-demand IPTV Movies & Series libraries',
          ),
          AuroraPreviewHighlight(
            Icons.grid_view_rounded,
            'Catchup replays & 4-screen MultiView deck',
          ),
        ],
      ),
    4 => const AuroraPreviewSpec(
        title: 'SportsHub',
        pillSubtitle: 'Live Scores & Broadcasts',
        heroIcon: Icons.sports_soccer_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.scoreboard_rounded,
            'Live match center for Cricket, Football, F1 & more',
          ),
          AuroraPreviewHighlight(
            Icons.cast_connected_rounded,
            'Verified broadcast channel & EPG stream matching',
          ),
          AuroraPreviewHighlight(
            Icons.analytics_outlined,
            'Team stats, standings, venue & session updates',
          ),
        ],
      ),
    5 => const AuroraPreviewSpec(
        title: 'Addons',
        pillSubtitle: 'Catalog Extensions',
        heroIcon: Icons.extension_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.extension_outlined,
            'Manage community & custom catalog addons',
          ),
          AuroraPreviewHighlight(
            Icons.subtitles_outlined,
            'Expand metadata, streams & subtitle providers',
          ),
          AuroraPreviewHighlight(
            Icons.sync_rounded,
            'Per-profile addon sync & quick toggle controls',
          ),
        ],
      ),
    6 => const AuroraPreviewSpec(
        title: 'Watchlist',
        pillSubtitle: 'Saved & In-Progress',
        heroIcon: Icons.bookmark_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.bookmark_added_rounded,
            'Your saved Movies & Series in one library',
          ),
          AuroraPreviewHighlight(
            Icons.history_toggle_off_rounded,
            'Continuous Screening to resume where you left off',
          ),
          AuroraPreviewHighlight(
            Icons.cloud_done_outlined,
            'Cloud-synced watchlist across all your devices',
          ),
        ],
      ),
    7 => const AuroraPreviewSpec(
        title: 'OmiaTV Guide',
        pillSubtitle: 'Setup & Help',
        heroIcon: Icons.menu_book_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.rocket_launch_rounded,
            'Quick Start walkthrough for Profiles, Playlists & Explore',
          ),
          AuroraPreviewHighlight(
            Icons.extension_rounded,
            'Debrid, Add-ons, Player & Subtitle Sync guides',
          ),
          AuroraPreviewHighlight(
            Icons.qr_code_2_rounded,
            'Direct deep-links to QR Sync, Updates & Settings',
          ),
        ],
      ),
    _ => const AuroraPreviewSpec(
        title: 'Settings',
        pillSubtitle: 'App & Playback Controls',
        heroIcon: Icons.settings_rounded,
        metricsKind: 'settings',
        highlights: [
          AuroraPreviewHighlight(
            Icons.playlist_add_check_rounded,
            'Manage IPTV playlists, EPG & provider sources',
          ),
          AuroraPreviewHighlight(
            Icons.shield_outlined,
            'Configure parental PINs, subtitles & player engine',
          ),
          AuroraPreviewHighlight(
            Icons.system_update_rounded,
            'Cloud backup, OTA updates & diagnostics',
          ),
        ],
      ),
  };
}

AuroraPreviewSpec auroraPreviewForSubmenu({
  required FloxSubmenuTarget? target,
  required bool isBackItem,
  required String parentTitle,
}) {
  if (isBackItem || target == null) {
    return AuroraPreviewSpec(
      title: 'Back to Menu',
      pillSubtitle: '$parentTitle • Navigation',
      heroIcon: Icons.arrow_back_rounded,
      ctaLabel: 'Press OK to Return ←',
      highlights: const [
        AuroraPreviewHighlight(
          Icons.keyboard_return_rounded,
          'Return focus directly to the main menu column',
        ),
        AuroraPreviewHighlight(
          Icons.gamepad_outlined,
          'Tip: Left Arrow or Back also closes this sub-menu',
        ),
      ],
    );
  }

  return switch (target) {
    FloxSubmenuTarget.ottSports => const AuroraPreviewSpec(
        title: 'Sports',
        pillSubtitle: 'OTT Hub • Live & Replay',
        heroIcon: Icons.sports_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.sports_cricket_rounded,
            'Live cricket, football, motorsport & combat events',
          ),
          AuroraPreviewHighlight(
            Icons.schedule_rounded,
            'Upcoming fixtures, replays & broadcaster links',
          ),
          AuroraPreviewHighlight(
            Icons.live_tv_rounded,
            'One-click launch to matching live sports channels',
          ),
        ],
      ),
    FloxSubmenuTarget.ottIndian => const AuroraPreviewSpec(
        title: 'Indian OTT',
        pillSubtitle: 'OTT Hub • Regional & Hindi',
        heroIcon: Icons.tv_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.movie_filter_rounded,
            'Curated Hindi & regional Indian streaming catalogs',
          ),
          AuroraPreviewHighlight(
            Icons.verified_user_outlined,
            'Maturity rating filter with parental PIN protection',
          ),
          AuroraPreviewHighlight(
            Icons.date_range_rounded,
            'Release windows: Today, This Week, Month & Year',
          ),
        ],
      ),
    FloxSubmenuTarget.ottGlobal => const AuroraPreviewSpec(
        title: 'Global OTT',
        pillSubtitle: 'OTT Hub • International',
        heroIcon: Icons.public_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.local_movies_rounded,
            'Top global originals, series & feature films',
          ),
          AuroraPreviewHighlight(
            Icons.filter_alt_outlined,
            'Filter by provider, genre, language & certification',
          ),
          AuroraPreviewHighlight(
            Icons.recommend_outlined,
            'Enriched cast, studio & similar title discovery',
          ),
        ],
      ),
    FloxSubmenuTarget.iptvLive => const AuroraPreviewSpec(
        title: 'Live TV',
        pillSubtitle: '24/7 Channels & EPG',
        heroIcon: Icons.live_tv_rounded,
        metricsKind: 'iptv_live',
        highlights: [
          AuroraPreviewHighlight(
            Icons.view_list_rounded,
            'Category-organized 24/7 channels & favorites',
          ),
          AuroraPreviewHighlight(
            Icons.calendar_view_day_rounded,
            'Real-time XMLTV Now & Next program guide',
          ),
          AuroraPreviewHighlight(
            Icons.speed_rounded,
            'Low-latency playback with instant channel zapping',
          ),
        ],
      ),
    FloxSubmenuTarget.iptvMovies => const AuroraPreviewSpec(
        title: 'Movies (VOD)',
        pillSubtitle: 'On-Demand Cinema',
        heroIcon: Icons.movie_outlined,
        metricsKind: 'iptv_vod',
        highlights: [
          AuroraPreviewHighlight(
            Icons.folder_copy_outlined,
            'Browse all IPTV movie categories & collections',
          ),
          AuroraPreviewHighlight(
            Icons.search_rounded,
            'Instant sidebar search & recently-added sorting',
          ),
          AuroraPreviewHighlight(
            Icons.hd_rounded,
            'Direct stream playback with subtitle & audio options',
          ),
        ],
      ),
    FloxSubmenuTarget.iptvSeries => const AuroraPreviewSpec(
        title: 'Series (VOD)',
        pillSubtitle: 'Seasons & Episodes',
        heroIcon: Icons.video_library_rounded,
        metricsKind: 'iptv_series',
        highlights: [
          AuroraPreviewHighlight(
            Icons.view_carousel_outlined,
            'Full season & episode browser for IPTV shows',
          ),
          AuroraPreviewHighlight(
            Icons.play_arrow_rounded,
            'Auto-next episode continuity & resume tracking',
          ),
          AuroraPreviewHighlight(
            Icons.sort_rounded,
            'Filter by category, search & release order',
          ),
        ],
      ),
    FloxSubmenuTarget.iptvCatchup => const AuroraPreviewSpec(
        title: 'Catchup',
        pillSubtitle: 'TV Replay Archive',
        heroIcon: Icons.replay_circle_filled_outlined,
        highlights: [
          AuroraPreviewHighlight(
            Icons.history_rounded,
            'Replay aired programs from catchup-enabled channels',
          ),
          AuroraPreviewHighlight(
            Icons.event_note_rounded,
            'Browse past EPG schedules by channel & date',
          ),
          AuroraPreviewHighlight(
            Icons.fast_forward_rounded,
            'Full seek, pause & resume on archived broadcasts',
          ),
        ],
      ),
    FloxSubmenuTarget.iptvMultiView => const AuroraPreviewSpec(
        title: 'MultiView',
        pillSubtitle: '4-Screen Live Deck',
        heroIcon: Icons.grid_view_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.grid_4x4_rounded,
            'Watch up to 4 live IPTV channels simultaneously',
          ),
          AuroraPreviewHighlight(
            Icons.volume_up_rounded,
            'Switch active audio focus with D-pad navigation',
          ),
          AuroraPreviewHighlight(
            Icons.fullscreen_rounded,
            'Expand any tile to full screen with one click',
          ),
        ],
      ),
    FloxSubmenuTarget.watchlistSaved => const AuroraPreviewSpec(
        title: 'Watchlist',
        pillSubtitle: 'Saved Library',
        heroIcon: Icons.bookmark_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.grid_view_rounded,
            'Clean 2:3 poster grid of your saved Movies & Series',
          ),
          AuroraPreviewHighlight(
            Icons.filter_list_rounded,
            'Filter saved titles by type, genre & availability',
          ),
          AuroraPreviewHighlight(
            Icons.cloud_sync_rounded,
            'Synced automatically with your active profile',
          ),
        ],
      ),
    FloxSubmenuTarget.watchlistContinue => const AuroraPreviewSpec(
        title: 'Continuous Screening',
        pillSubtitle: 'Resume Playback',
        heroIcon: Icons.play_circle_outline_rounded,
        highlights: [
          AuroraPreviewHighlight(
            Icons.play_lesson_rounded,
            'Jump straight back into in-progress movies & episodes',
          ),
          AuroraPreviewHighlight(
            Icons.linear_scale_rounded,
            'Visual progress bars & exact timestamp recovery',
          ),
          AuroraPreviewHighlight(
            Icons.devices_rounded,
            'Playback history synced across your devices',
          ),
        ],
      ),
  };
}

class FloxAuroraPreviewPane extends StatelessWidget {
  final AuroraPreviewSpec spec;
  final FloxProfile? profile;

  const FloxAuroraPreviewPane({
    super.key,
    required this.spec,
    this.profile,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xCC0C1428),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 1.0,
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF13203F).withValues(alpha: 0.72),
            const Color(0xFF0A1022).withValues(alpha: 0.88),
          ],
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 24, 26, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: kAuroraCyan.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: kAuroraCyan.withValues(alpha: 0.35),
                        width: 1.0,
                      ),
                    ),
                    child: Icon(
                      spec.heroIcon,
                      color: kAuroraCyan,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          spec.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: kAuroraCyan.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: kAuroraCyan.withValues(alpha: 0.34),
                              width: 0.9,
                            ),
                          ),
                          child: Text(
                            spec.pillSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: kAuroraCyan,
                              fontSize: FloxTypography.badgeSize,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Divider(
                height: 1,
                color: Colors.white.withValues(alpha: 0.10),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (int i = 0; i < spec.highlights.length; i++) ...[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.10),
                                ),
                              ),
                              child: Icon(
                                spec.highlights[i].icon,
                                color: kAuroraCyan,
                                size: 15,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  spec.highlights[i].text,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.86),
                                    fontSize: FloxTypography.bodyTitleSize,
                                    fontWeight: FontWeight.w600,
                                    height: 1.32,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (i + 1 < spec.highlights.length)
                          const SizedBox(height: 13),
                      ],
                      if (spec.metricsKind != null) ...[
                        const SizedBox(height: 18),
                        _buildLiveMetricsSection(spec.metricsKind!),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: kAuroraCyan.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: kAuroraCyan.withValues(alpha: 0.55),
                    width: 1.1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: kAuroraCyan,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      spec.ctaLabel,
                      style: const TextStyle(
                        color: kAuroraCyan,
                        fontSize: FloxTypography.bodyTitleSize,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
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

  Widget _buildLiveMetricsSection(String kind) {
    if (kind == 'settings') {
      return ListenableBuilder(
        listenable: UpdateService.instance,
        builder: (_, _) {
          final hasUpdate = UpdateService.instance.hasUpdate;
          return ValueListenableBuilder<FloxAppVersionInfo>(
            valueListenable: FloxVersionService.instance.versionNotifier,
            builder: (_, verInfo, _) => Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                _metricChip('Version', verInfo.versionTag),
                _metricChip(
                  'Status',
                  hasUpdate ? 'Update Available' : 'Up to Date',
                  accent: hasUpdate ? const Color(0xFF34D399) : kAuroraCyan,
                ),
              ],
            ),
          );
        },
      );
    }

    if (kind == 'profile') {
      final name = profile?.name ?? 'Admin';
      final role = switch (profile?.role ?? ProfileRole.admin) {
        ProfileRole.admin => 'Admin',
        ProfileRole.member => 'Member',
        ProfileRole.kid => 'Kid',
      };
      return Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          _metricChip('Active Profile', name),
          _metricChip('Role', role),
        ],
      );
    }

    return ValueListenableBuilder<IptvHydratedCounts>(
      valueListenable: FloxIptvIngestionStore.countsNotifier,
      builder: (_, counts, _) {
        final live = counts.liveCount > 0
            ? counts.liveCount
            : FloxIptvIngestionStore.effectiveLiveCount;
        final vod = counts.vodCount > 0
            ? counts.vodCount
            : FloxIptvIngestionStore.effectiveVodCount;
        final series = counts.seriesCount > 0
            ? counts.seriesCount
            : FloxIptvIngestionStore.effectiveSeriesCount;

        final chips = <Widget>[];
        if ((kind == 'iptv_all' || kind == 'iptv_live') && live > 0) {
          chips.add(_metricChip('Live Channels', '$live'));
        }
        if ((kind == 'iptv_all' || kind == 'iptv_vod') && vod > 0) {
          chips.add(_metricChip('Movies', '$vod'));
        }
        if ((kind == 'iptv_all' || kind == 'iptv_series') && series > 0) {
          chips.add(_metricChip('Series', '$series'));
        }
        if (chips.isEmpty) return const SizedBox.shrink();
        return Wrap(spacing: 10, runSpacing: 8, children: chips);
      },
    );
  }

  Widget _metricChip(
    String label,
    String value, {
    Color accent = kAuroraCyan,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: accent.withValues(alpha: 0.28),
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.60),
              fontSize: FloxTypography.subtitleSize,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: accent,
              fontSize: FloxTypography.subtitleSize,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

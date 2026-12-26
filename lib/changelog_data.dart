class FloxChangelogRelease {
  final String version;
  final String title;
  final List<String> changes;

  const FloxChangelogRelease({
    required this.version,
    required this.title,
    required this.changes,
  });
}

class FloxChangelogData {
  static const List<FloxChangelogRelease> releases = [
    FloxChangelogRelease(
      version: 'v1.7.51',
      title: 'Uniform Dark-on-Cyan Double-Ring Focus Pills',
      changes: [
        'Added double-ring halo (2.5px #050B14 dark gap + 2px #00D4FF outer ring + glow) and forced #06121E dark text/icons via DefaultTextStyle.merge + IconTheme.merge in FloxTvFocusable and ThemeData button styles',
        'Audited and removed hardcoded white/cyan text & icon colors inside focused pills, tabs, headers, and modal actions across Home, Explore, OmiaTV Guide, Settings, Add-ons, Movies, Series, Profiles, and Details',
        'Updated AGENTS.md Immutable UI Standard with the double-ring dark-on-cyan focus pill and no-hardcoded-white rule',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.50',
      title: 'D-Pad Focus Lifecycle Hardening & Crash Safety Net',
      changes: [
        'Added safeRequestFocus and safeEnsureVisible helpers in tv_focus.dart with mounted/context/canRequestFocus guards to prevent disposed FocusNode crashes on Fire TV',
        'Hardened post-frame focus landing, modal focus restoration, and Scrollable.ensureVisible calls across IPTV Playlists, Explore, OmiaTV Guide, Settings, Add-ons, My Media, Details, and Parental PIN dialogs',
        'Upgraded FlutterError.onError and PlatformDispatcher.instance.onError logging with widget context and full stack traces',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.49',
      title: 'Solid #00D4FF D-Pad Cursor & Interactive OmiaTV Guide',
      changes: [
        'Upgraded focused buttons, tabs, topic pills, and sidebar controls to solid #00D4FF -> #38E8FF Aurora Cyan fill with inverted #06121E dark text/icons and outer glow, locked in AGENTS.md',
        'Added interactive 2-pane OmiaTV Guide (Setup & Help) screen accessible from the main menu and Settings > About with Quick Start, Playlists & EPG, Debrid & Add-ons, Player & Subtitles, and Updates & Sync walkthroughs',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.48',
      title: 'Standardized Poster Rating/Maturity Badges & 4-Digit PIN Controls',
      changes: [
        'Added FloxScoreBadge (★) and unified FloxPosterMaturityOverlay (with NR fallback and lock indicator) across Home, Explore (Search & Discover), OTT Hubs, IPTV Movies & Series, Watchlist, and Related Titles',
        'Added D-pad-friendly 4-digit numeric PIN keypad modal and Settings > Profiles > Parental Controls (4-digit PIN lock, Max Allowed Rating, and Blur Locked Posters toggle)',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.47',
      title: 'Regenerated OmiaTV TV-Mark Icons & Native Splash',
      changes: [
        'Regenerated Android adaptive/mipmap icons, iOS icons, Web icons/favicon, Windows app_icon.ico, Android native launch_logo.png, and Fire TV banner.png from the updated OmiaTV TV-mark logo assets',
        'Verified clean assets/images/ bundle (omiatv_icon.png + OmiaTV.png only) and cleared Flutter build caches',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.46',
      title: 'Unified Explore (Search + Discover 2-Tab Container)',
      changes: [
        'Merged Search and Discover into a single Explore main navigation entry with a 2-tab IndexedStack container (Search default | Discover) preserving search queries, results, and Discover filters across tab switches',
        'Added high-contrast #00D4FF D-pad focus on the top tab bar with Left/Right tab switching and Down/Up traversal into the active tab content',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.45',
      title: 'IPTV Movies & Series Language Accordion & Uncapped Carousels',
      changes: [
        'Upgraded the IPTV Movies & Series sidebar to a 2-level expandable Language Accordion (parent language + live sub-category count badge + expand/collapse chevron) with verbatim sub-category rows and 18+ parental lock badges',
        'Added horizontal scrollable poster carousels per sub-category when All or a parent language is selected, and uncapped lazy GridView pagination when a specific sub-category is selected',
        'Landed initial #00D4FF D-pad focus on the top-most category row with deterministic 4-way navigation across carousels, grid, and sidebar',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.44',
      title: 'High-Contrast #00D4FF TV Focus Ring & Top-First Landing',
      changes: [
        'Added TvFocusHighlight and upgraded FloxTvFocusable / FloxTvDialogTextField / ThemeData to 2.5px solid #00D4FF Aurora Cyan borders, soft glow, cyan tint, 1.03x scale lift (120ms), and 0.2 alignment Scrollable.ensureVisible',
        'Removed stray autofocus from bottom Close/action buttons in Settings, IPTV Playlist, and Connection dialogs so focus lands on the top-most, left-most interactive control first',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.43',
      title: 'Instant Fire TV Startup & Always-Visible Settings on Main Menu',
      changes: [
        'Added strict short timeouts (2s-5s) to profile bootstrap, Firebase initialization/cloud pull, version check, watchlist restore, and external backup restore so startup never stalls waiting on slow storage or network calls',
        'Skipped redundant SharedPreferences reloads on cold start and added a 4s cap on Preparing your profile & playlists… plus faster auto-advance (~180ms) into Home',
        'Opened straight into Home whenever local cached SQLite IPTV data exists instead of blocking on playlist/EPG re-download, refreshing stale playlists silently in the background',
        'Replaced lazy ListView.builder in the main TV menu drawer with an always-mounted SingleChildScrollView + Scrollable.ensureVisible() on focus and pinned Settings right above Profile with compact TV overscan-safe spacing so Settings is always visible and D-pad reachable on 720p/1080p Fire TV',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.42',
      title: 'Live TV Reconnect/Buffer Stability, Subtitle Sync Offset & Top-Below-Clock Subtitles',
      changes: [
        'Tuned Live IPTV buffering (minBufferMs 15000, maxBufferMs 45000, bufferForPlaybackMs 2500, bufferForPlaybackAfterRebufferMs 5000, zero stale back-buffer) to reduce micro-stuttering on transient ISP jitter',
        'Fixed Live TV reconnect/replay loops and overlapping audio/video by cleanly flushing buffers before re-preparing, resetting to live edge on reconnect/behind-live-window recovery, preventing duplicate Dart/native retry timers, and using silent exponential backoff (1s -> 2s -> 4s) with playlist URL refresh',
        'Added Subtitle Delay / Sync Offset controls (-0.5s, -0.1s, Reset (0.0s), +0.1s, +0.5s) and a lightweight Sync quick-nudge HUD inside the Subtitles menu, persisted per channel/title for the session and applied dynamically without restarting playback',
        'Moved default subtitles to Top (Below Clock) with high-contrast pill styling and added Subtitle Position (Top / Bottom) and Subtitle Max Lines (1 / 2 lines) settings persisted via extended settings storage',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.41',
      title: 'Always-Visible Pin/Verify & Favourite Buttons on Live IPTV Player Overlay',
      changes: [
        'Made the D-pad-focusable Pin / Verified button always visible on the Live IPTV player overlay across Live TV, search, recents, and SportsHub by inferring the broadcaster key via canonicalBroadcasterKey() (falling back to the normalized channel name) when sportsBroadcasterKey is not supplied',
        'Kept 15-second Verified Match auto-learning strictly scoped to explicit SportsHub launches so browsing Live TV never silently overwrites pinned network mappings while manual Pin/Verified taps persist directly to VerifiedSportsMatchStore',
        'Added a D-pad-focusable Favourite toggle button (star icon) next to Pin / Verified on the Live IPTV player overlay, wired directly to Live TV favourites storage with live state sync and instant toast feedback',
        'Compacted long Pin / Verified fallback labels so all live overlay buttons remain cleanly aligned on a single horizontal row on TV screens with Aurora Split D-pad focus',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.40',
      title: 'Explicit 4K, EN Audio & EN Subtitles Badges on Best Stream Cards',
      changes: [
        'Expanded stream metadata detection across name, title, description, behaviorHints.filename, and inline stream subtitles arrays (checking lang for en/eng) without letting external subtitle lookups falsely mark a stream as having English subtitles',
        'Updated Best Stream Available • Verified cards and stream rows to always display explicit pills for Resolution (4K / 1080p / 720p / SD / Res: Unknown), Audio (EN Audio / <LANG> Audio / Audio: Unknown), and Subtitles (EN Sub / ESub / CC / No EN Sub / Sub: Unknown) with Aurora Split #00D4FF D-pad focus',
        'Refined Best Stream Available verification and ranking priority to strongly prefer candidates matching all three (4K + EN Audio + EN Sub) before falling back gracefully to 4K + EN Audio and then 1080p + EN Audio + EN Sub',
        'Fixed SDH subtitle tags being misclassified as SD resolution and prevented EN.SUB / MultiSub tokens from falsely triggering EN Audio badges',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.39',
      title: 'Fix Green Right/Bottom Video Border on Fire TV Stick 4K Plus',
      changes: [
        'Switched Amazon Fire TV default playback surface from uncropped SurfaceProducer/ImageReader to SurfaceTexture with explicit setDefaultBufferSize() and VIDEO_SCALING_MODE_SCALE_TO_FIT so MediaCodec crop rectangles are applied cleanly without green YUV stride padding',
        'Updated SurfaceProducer resize handling (setSize on onVideoSizeChanged/onRenderedFirstFrame/onSurfaceAvailable) and forwarded anamorphic pixelWidthHeightRatio for accurate decoded display aspect ratios',
        'Hardened buildVideoSurface() across Android, Web, and desktop with solid black (#000000) backing behind ClipRect + FittedBox so both Live TV preview panes and full-screen playback show clean letterboxing',
        'Added Settings > Playback > Video Output fallback selector (Auto / Texture / Software Fallback) with software video MediaCodec fallback for chipsets with buggy hardware crop drivers',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.38',
      title: 'Expanded Sports Call Signs, Broad Group Scan & Verified Match Memory',
      changes: [
        'Expanded SportsChannelMatcher broadcaster alias & call-sign dictionary (NBC: wbts/wrc, CBS: ktvt/wbz/wusa/paramount, FOX: kdfw/wfxp/wttg, ABC: wfaa/wcvb/wjla/espn, plus espn/tnt/prime and uk/global sports bundles) and added canonicalBroadcasterKey()',
        'Expanded parallel multi-provider querySportsCandidatePool() and priority ranking groups to include US Local, USA, Entertainment, Sports, PPV, and Live Events while keeping VOD movies/series strictly excluded',
        'Added VerifiedSportsMatchStore local memory backed by SharedPreferences: auto-learns any SportsHub live stream that plays continuously for >15s without error, never overwrites explicit manual pins, and guarantees pinned channels are fetched into the candidate pool',
        'Added a D-pad-focusable Pin / Verified toggle button on the live player overlay when launched from SportsHub, and pinned saved Verified Match channels at #1 with a crisp #00D4FF Verified badge and provider tag on Sports Match Detail',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.37',
      title: 'SportsHub Live Channel Matching & Parallel Multi-Provider Search',
      changes: [
        'Added a pure-Dart isolate-safe SportsChannelMatcher with region/quality/codec normalization, word-boundary token matching, and an expanded broadcaster alias & US/UK/IN local call-sign dictionary (NBC/CBS/ABC/FOX affiliates, Sky Sports, TNT Sports, Star Sports, Sony Ten/Sports, JioCinema, Willow, beIN, DAZN, SuperSport, TSN, Sportsnet)',
        'Upgraded SportsHub-to-IPTV verification to run parallel multi-provider queries across all active playlists plus local active EPG lookup (strictly excluding VOD movies/series), with Title/Group fallback prioritizing PPV, Live Events, Sports, and US Local groups and off-UI-thread ranking via compute()',
        'Ranked matches strictly by exact event/team match, priority-group broadcaster alias, and stream quality (4K/UHD -> FHD -> HD -> SD) with per-provider deduplication that keeps separate provider feeds visible',
        'Updated Sports Match Detail channel rows with clean provider badges, quality/match pills (e.g. EPG Match • 4K), Aurora Split #00D4FF D-pad focus, and a Search Live Channels action on zero matches opening global Live TV search pre-filled',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.36',
      title: 'Clean Live IPTV Player Overlay & Hint Bar Auto-Hide',
      changes: [
        'Removed the seek/progress bar and timestamps from Live IPTV player controls even when a stream reports a rolling duration window, keeping the seek bar strictly for VOD Movies, Series, and Catch-up',
        'Tightened the Live IPTV floating pill control bar padding and compacted the external player action label to "Open in External" with clean bottom clearance above the hint bar',
        'Fixed the bottom key-hint bar auto-hide lifecycle so it no longer re-triggers when entering full-screen video, fades out and collapses cleanly with a fallback timer, hides alongside player OSD dismissal, and wakes briefly on Fire TV remote keypresses',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.35',
      title: 'Instant Auto-Play In-App Trailers & Settings Brand Cleanup',
      changes: [
        'Unlocked Android TV / Fire TV WebView autoplay via setMediaPlaybackRequiresUserGesture(false) using a Web-safe conditional import so embedded trailers start automatically without landing on a paused play button',
        'Configured embedded trailers with autoplay=1, mute=1/0, controls=0, rel=0, modestbranding=1, playsinline=1, pointer-events isolation, and strict NavigationDelegate blocking to suppress external redirects and Watch on YouTube overlays while keeping playback inside OmiaTV',
        'Removed the startup delay on Details background trailer previews, added a concurrent-start guard, and re-triggered preview startup as soon as trailer keys arrive',
        'Updated remaining legacy Settings and UI strings to OmiaTV (OmiaTV Pulse, OmiaTV Modern, OmiaTV Classic, OmiaTV 4K HDR Showcase, User-Agent=OmiaTV/1.0 hint, and sync/backup messages) with seamless migration for saved preferences',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.34',
      title: 'Discover Stream Resolution & On-Demand Debrid Search',
      changes: [
        'Removed premature "No Streams" badges from Discover posters caused by incomplete or timed-out background pre-checks',
        'Unified Discover poster selection with the Movies/Series stream resolver (RD/TorBox, FlixStreams, Easynews, HDHub) using normalized IMDb/TMDB + title/year identifiers and 4K | EN Audio | EN Subtitles scoring for Best Stream Available • Verified',
        'Added Aurora Split D-pad fallback modal ("No Cached Streams Found — Search Debrid?") with Run with RD, Run with TOR, and Run with Both actions, inline loading/empty feedback, and exact poster focus restoration on Cancel/Back',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.33',
      title: 'Source Priority Hierarchy & Verified Best Stream Card',
      changes: [
        'Enforced strict 3-tier stream source priority: Tier 1 Cached Real-Debrid (RD/RD+) and TorBox (TB/TB+), Tier 2 Priority External Add-ons (FlixStreams, Easynews, HDHub), and Tier 3 remaining add-ons sorted dynamically by stream count descending with zero-result sources collapsed',
        'Applied default 4K | EN Audio | EN Subtitles preference scoring with graceful fallback across 4K+EN, 1080p+EN+Sub, and 4K tiers',
        'Added pinned "Best Stream Available • Verified" top card with non-blocking 2.8s HEAD/Range background verification probe, connection abort on timeout/cancel, Checking/Verified status badges, and default D-pad focus',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.32',
      title: 'Remove Legacy IPTV Side Drawer Overlay',
      changes: [
        'Removed the legacy IPTV side drawer overlay (FloxIptvAppRailDrawer) from IPTV Live TV so Back, Escape, and the top-left Back button return directly to the Aurora Split Main Menu',
        'Updated Left Arrow on Live TV channel rows to move D-pad focus cleanly to the category filter chip instead of opening the legacy drawer',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.31',
      title: 'Deck Fan Profile Screen, Aqua-Speed Startup & Logo Cleanup',
      changes: [
        'Archived legacy logo assets, cropped the central 1024x1024 OmiaTV icon mark on #010102, and regenerated launcher icons for Android, iOS, Web, and Windows',
        'Redesigned the Profile Selection screen with the Aurora Split "Deck Fan" overlapping card carousel, instant cold-start rendering, live clock header, and D-pad-accessible Add Profile & Manage Profiles pills',
        'Fixed initial setup hanging by keeping the screen awake during setup, syncing only the Live TV index with a 7s timeout before entering Home, and indexing Movies/Series VOD silently in background isolates with 750-row batched transactions',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.30',
      title: 'Aurora Split 3-Column Navigation Shell',
      changes: [
        'Standardized the main menu and flyout sub-menus onto the Aurora Split 3-column design with a deep navy-to-indigo gradient surface, frosted glass panels, OmiaTV wordmark header, network status icon, and live 24-hour clock',
        'Styled Column 1 with a crisp vertical cyan (#00D4FF) accent bar and soft translucent highlight across all 9 top-level items, plus Column 2 flyout sub-menus for OTT Hub, IPTV (Live TV, Movies VOD, Series VOD, Catchup, MultiView), and Watchlist with Back to Menu pinned at the bottom',
        'Added Column 3 live preview pane updating dynamically with D-pad focus across Column 1 and Column 2 items, complete with feature highlights, live IPTV counts, and Press OK to Launch indicator',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.29',
      title: 'IPTV VOD Back Navigation & Search-to-Back D-Pad Focus Fix',
      changes: [
        'Removed the legacy IPTV drawer popup from OmiaTV MOVIES and OmiaTV SERIES so pressing Back, Left Arrow, or clicking the top-left Back arrow pops cleanly back to the main menu',
        'Fixed D-pad Up navigation from the left-sidebar Search item (and active search input) to focus the top-left Back button instead of jumping diagonally to Sort: Recently added, and wired Down Arrow on the Back button to return straight to Search',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.28',
      title: 'Right-Side Flyout Sub-Menus for OTT Hub, IPTV & Watchlist',
      changes: [
        'Added a reusable second-column flyout sub-menu panel in the main navigation drawer for OTT Hub (Sports, Indian OTT, Global OTT), IPTV (IPTV Live TV, Movies, Series, Catchup, MultiView), and Watchlist (Watchlist, Continuous Screening)',
        'Implemented Fire TV D-pad-first flyout navigation (OK / Right opens flyout and focuses first item; Left / Back / Back to Menu closes flyout and restores parent row focus) with guarded FocusNode.requestFocus() calls',
        'Wired direct section entry into OTT Hub and Watchlist/Continuous Screening while preserving all existing providers, logos, filters, VOD, Catchup, and MultiView features',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.27',
      title: 'OTT Hub Maturity Rating Filter & Release Period Windows',
      changes: [
        'Added canonical Rating filter pill (Filter by Rating) with PIN-lock enforcement via ParentalControlService, TMDB certification filtering, and client-side IN -> US -> first non-empty verification across Indian OTT and Global OTT catalog screens',
        'Expanded the Year filter with Today, This Week, This Month, This Quarter, and This Year date windows wired to TMDB primary_release_date (Movies) and air_date (Series / Soaps / Shows), plus a focusable Try This Week fallback when Today is empty',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.26',
      title: 'OTT Hub Similar Series/Movies & Maturity Badges',
      changes: [
        'Normalized tmdb: prefixed IDs in FloxDetailsScreen so titles opened from Indian OTT, Global OTT, and Similar cards always run TMDB enrichment, true similarity matching, and maturity badge resolution',
        'Preserved Sports-only live fixture views cleanly without forcing movie/TV TMDB similarity',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.25',
      title: 'Real Maturity Ratings on Similar Series & Movies Cards',
      changes: [
        'Stopped caching NR when background certification lookups time out or are still pending on Similar Series / Similar Movies cards',
        'Wired FloxPosterMaturityOverlay directly onto each Similar card so TV-MA, TV-14, A, UA 16+, and R badges resolve and display identically to Home and Discover',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.24',
      title: 'Visible Maturity Rating Badges on Similar Series & Movies Cards',
      changes: [
        'Rendered FloxMaturityBadge above the card gradient overlay on every Similar Series / Similar Movies card with subtle NR fallback when no regional certification exists',
        'Updated background certification enrichment to refresh cards incrementally after each 4-title batch with a 6s budget',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.23',
      title: 'SportsHub Hang, Timeout & D-Pad Safety Fix',
      changes: [
        'Added strict 4s per-feed and 6s overall hard deadlines with try/finally spinner dismissal and monotonic request tokens so SportsHub never hangs on stalled endpoints',
        'Pre-computed single-pass league counts and fixture filters outside build() and limited live-card pulse animations to active live fixtures to eliminate Fire TV UI freezes',
        'Hardened SportsHub D-pad initial focus assignment, PopScope/Back-button exit handling, and focusable Retry / Back offline fallback actions',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.22',
      title: 'Instant Similar Series / Similar Movies Rendering',
      changes: [
        'Switched Similar Series / Similar Movies to two-phase loading so matched posters render immediately without waiting on per-title certification lookups',
        'Added strict 4s per-request and 6s overall deadlines with guaranteed spinner dismissal and Cinemeta fallback',
        'Enriched maturity badges and tier-refined sorting in the background with bounded concurrency',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.21',
      title: 'True Similarity Matching on Details Screen',
      changes: [
        'Upgraded Similar Movies / Similar Series to merge TMDB recommendations, similar titles, and genre-matched discovery fallback',
        'Enforced strict media-type matching, overlapping genre scoring, language/era boosts, and maturity-tier matching',
        'Strictly respects active profile PIN-lock, max maturity cap, and blocked genres before displaying similar titles',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.20',
      title: 'Restore Cinemeta, Addon & IPTV Sources in Discover (Filter by Source)',
      changes: [
        'Renamed the Discover source modal header to Filter by Source and kept TMDB (Default), Cinemeta (with guaranteed offline/timeout fallback), configured catalog addons, and configured IPTV playlists selectable in the same modal',
        'Added IPTV source browsing directly inside Discover (with Movies/Series/All filter, canonical Genre, Year, Score, Language, Sort, pagination, and direct VOD details navigation) using optional sourceName filtering on FloxIptvDatabase.queryVodItems',
        'Applied uniform PIN gating and Kid-profile filtering to adult-labeled IPTV playlists alongside existing maturity rating and Adult (18+) / Erotic genre locks',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.19',
      title: 'Full Star Score Scale, 9-Tier Maturity Ratings & Uniform Filter Headers',
      changes: [
        'Expanded the canonical star score filter across Discover, Provider/OTT catalogs, and IPTV Movies/Series to include All Scores, ★ 9+ down to ★ 1+, and Unrated / No Score (with backend query and client filtering support), and standardized the modal header to Filter by Score',
        'Unified all 9 real-world content/maturity ratings (All / Unrestricted (18+), U / G / TV-G, TV-Y / TV-Y7, U/A 7+ / PG / TV-PG, U/A 13+ / PG-13 / TV-14, U/A 16+, R / TV-MA (17+), A / NC-17 (18+), and Unrated / NR) in a single shared canonical catalog and standardized the modal header to Filter by Rating everywhere',
        'Updated ParentalControlService ranking and TMDB certification mapping for all 9 tiers, keeping restricted tiers (All / Unrestricted (18+), R / TV-MA (17+), A / NC-17 (18+)) and Adult (18+) / Erotic genres PIN-locked on protected profiles while keeping Kid profiles restricted to kid-safe tiers',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.18',
      title: 'Restore Adult (18+) & Erotic Genres, Uniform PIN Gating & Filter Titles',
      changes: [
        'Restored Adult (18+) and Erotic to the shared canonical genre list across Home, Discover, OTT Hub, provider catalogs, IPTV Movies/Series, Movies, Series, Search, and Watchlist, mapping provider 18+, XXX, NC-17, adult, and erotic tags cleanly onto those labels',
        'Enforced uniform PIN-profile gating on every screen via shared helpers: non-PIN adult and PIN-unlocked sessions keep All / Unrestricted (18+), <= R / TV-MA (17+), Adult (18+), and Erotic unlocked; PIN-protected locked profiles default to their max unlocked tier (e.g. <= PG-13 / TV-14) and display a padlock icon requiring PIN verification before unlocking',
        'Standardized filter modal titles to Filter by Genre and Filter by Rating across Discover, Watchlist, and IPTV Movies/Series',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.17',
      title: 'OmiaTV About & Release Notes Sync (Wave 6C + 6D + 6E)',
      changes: [
        'Wave 6C — Hardened Continue Watching and Watchlist poster guards/backfill and FocusNode safety; added 4-way Fire TV D-pad traversal inside the Cloud Vault dialog; upgraded Skip Intro/Recap/Next Episode and Subtitles modal focus handling; added single compatible container retry and Open in External Player fallback on unsupported streams',
        'Wave 6D — Unified alphabetical genres, minimum ratings, and shared PIN / Non-PIN maturity enforcement across screens; upgraded Audio Track ISO language and channel layout labels; tightened stream aggregation timeouts, sorted Sources by stream count, added zero-stream guidance, aligned SportsHub filters, and defaulted initial focus to the first poster',
        'Wave 6E — Added trailer key and stream pre-warming with instant in-app autoplay (sound on explicit Trailer click), separated the Close Trailer header bar above embedded playback to avoid title overlap, ensured clean Back exit with focus restoration, added Discover Checking... timeout watchdog and queue cleanup, and enriched missing poster ratings across the first row and loaded catalogs',
        'About & OTA Updater — Synchronized About release notes header to display full OmiaTV v1.7.17+150 versioning and latest release package URL',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.16',
      title: 'Wave 6E Polish: Instant In-App Trailers & Discover Timeout/Ratings',
      changes: [
        'Pre-warmed trailer keys and direct stream URLs on Details (sharing in-flight extraction and muxed URLs with background previews), tightened fallback timeouts, and enabled instant autoplay in both direct and embedded in-app trailer playback (sound on explicit Trailer click)',
        'Separated the Close Trailer bar above embedded video playback so it never overlaps the video title, wired clean Back dismissal that halts playback immediately, and restored focus cleanly to the triggering button',
        'Added strict queue/probe deadlines and a watchdog timer to Discover stream probing so posters never stay stuck on Checking..., cleared stale queued probes on filter/page changes, and enriched missing poster ratings consistently across the first row and all loaded catalog cards',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.15',
      title: 'Fix CI Analyzer Warning in Discover Maturity Option',
      changes: [
        'Removed unused optional includeAdult constructor parameter on _DiscoverMaturityOption to resolve unused_element_parameter warning in CI analyze',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.14',
      title: 'Fix Watchlist Poster Card Initial Focus Compile Error',
      changes: [
        'Added missing autofocus named parameter to _WatchlistPosterCard and forwarded it to its underlying Focus widget for first-poster initial focus',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.13',
      title: 'Wave 6D: Unified Genres & Ratings (PIN/Non-PIN), Audio Track Labels, Stream Sorting & SportsHub',
      changes: [
        'Standardized the canonical alphabetical Genre list (All Genres plus 20 unified genres), minimum rating options (All Ratings, ★ 9+ down to ★ 4+), and shared PIN / Non-PIN Ratings & Maturity enforcement across Home, Discover, OTT Hub, Provider Catalogs, IPTV Movies, IPTV Series, Watchlist, and Search',
        'Upgraded Audio Track picker labels to parse ISO language tags (tel, tam, hin, eng, mal, kan, and more) and channel layouts (Atmos, 7.1, 5.1, Stereo, Mono) while stripping release domains and filename noise',
        'Improved EasyNews++ and FlixStreams handling, tightened stream aggregation timeouts (8s per provider / 10s ceiling), sorted the Sources sidebar by stream count descending, and added helpful zero-stream guidance when Streams (0) occurs',
        'Aligned SportsHub Region and Sport/League filter modals with all configured regions and sports, unified Home top-bar pill idle/focus styling, and defaulted initial focus to the first poster across catalog grids',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.12',
      title: 'Wave 6C Essentials: Continue Watching Posters/Focus, Cloud Vault D-Pad, Player Focus & Container Fallback',
      changes: [
        'Guarded Continue Watching and Watchlist cards against null/empty/corrupted poster URLs after fresh login or Cloud Vault sync, cross-referenced Watchlist metadata, added async TMDB/metadata poster backfill, and hardened FocusNode attachment/disposal so OK/Back navigation never throws',
        'Wired explicit 4-way Fire TV D-pad FocusNode traversal across Existing User Sign In, Create Account (Sign Up), Email, Password, OTP, action buttons, and Close inside the Cloud Vault dialog; preserved local IPTV loaded counts during Cloud Sync merges/pushes',
        'Wired explicit Skip Intro / Skip Recap / Next Episode / Dismiss FocusNodes with automatic focus claim, Left/Right switching, and immediate OK handling; upgraded Subtitles modal with explicit Up/Down FocusNode traversal and scroll-into-view across Reload, Off, embedded, external, and AI tracks',
        'Added automatic single secondary compatible retry (PCM / Matroska container hint) on ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED and surfaced an immediate Open in External Player fallback directly on the player overlay with zero third-party app names in UI copy',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.11',
      title: 'Discover Navigation & Font Chip, Standardized Ratings, IPTV 2-Level Parser & Drawer Actions',
      changes: [
        'Added explicit Back button and Menu pill clearance on Discover, added Text Size filter chip, and enriched missing first-batch poster ratings',
        'Wired Multi-view and Recordings actions in the IPTV navigation rail so neither item fails silently',
        'Moved Custom Avatar URL (Optional) after Role in Edit Profile',
        'Standardized Ratings & Maturity options (including Unrated / NR) and Minimum Rating options (All, 9+ down to 4+)',
        'Fixed IPTV 2-level category parser to strip redundant VOD prefixes and split mixed delimiters (|, -, :) into real region/language groups',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.10',
      title: 'Fix Web Custom Domain Base Href (tv.omiahub.com)',
      changes: [
        'Updated GitHub Pages Flutter web build --base-href from /flox/ to / so tv.omiahub.com loads version.json and web assets from the root',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.9',
      title: 'Unified Watchlist & Continue Watching, Clear/Delete Controls & UI Consistency',
      changes: [
        'Unified Watchlist and Continue Watching inside the Watchlist screen with the same 2:3 poster card structure, D-pad action menu, per-item Delete/Remove, and Clear confirmation dialog',
        'Fixed VOD/IPTV Add to Watchlist persistence so saved titles immediately appear in Watchlist, and standardized Add to Watchlist / In Watchlist labels across Details, VOD, and poster menus',
        'Aligned the Home hero action button row on a single horizontal line and standardized Season pill focus and spacing on Details',
        'Improved Audio Track picker labels (e.g. English • 5.1) when language/channel metadata is available, and wired 2-way D-pad traversal between Sort and Create Profile on Profiles',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.8',
      title: '2-Level IPTV Category Sidebar, Global Font Filter & Consistent Rating Dropdown',
      changes: [
        'Preserved exact provider category order from get_vod_categories and get_series_categories in IPTV Movies & Series and synced 2-level collapsible PREFIX | SUBCATEGORY sidebar with live parental-control updates',
        'Exposed the global Font Size selector (8–12) as a compact, D-pad focusable quick filter chip across Home, OTT Hub, Movies, Series, IPTV, Watchlist, and Search with live text scaling',
        'Replaced hardcoded Rated <= PG-13 pills with a standardized, PIN-aware Ratings & Maturity filter dropdown across OTT Hub, Home, Movies, Series, IPTV, Watchlist, and Search',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.7',
      title: 'Discover Source Consistency, Global Pill & D-Pad/Ratings Fix',
      changes: [
        'Unified Discover toolbar and action strip buttons across TMDB, Cinemeta, and all addon sources so controls remain in consistent positions',
        'Added Global toggle pill next to Playable on Discover with full Fire TV D-pad focus and high-contrast selected state',
        'Fixed double-click D-pad navigation in the Discover poster grid by preventing the card overflow button from stealing focus (1 click = 1 poster move)',
        'Added a clean timeout to Discover stream probing so posters never get stuck on Checking..., and displayed rating badges consistently across poster cards',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.6',
      title: 'Fix CI Dart Analyzer Errors Across Details, Profile & VOD Screens',
      changes: [
        'Promoted resolved stream option to a non-null local variable before entering FloxPlayerScreen route builder in Details screen',
        'Removed dangling _precacheAvatars calls in Profile selection screen',
        'Imported ParentalControlService in IPTV VOD screen to resolve adult category filtering',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.5',
      title: 'Fix CI Build Errors & Add Structured Hierarchical IPTV Categories',
      changes: [
        'Fixed CI build/analyze compile error in Details screen (nullable _bgTrailerCtrl?.setVolume inside unawaited()), removed unnecessary resolved! assertion, tightened playback context map cast, and removed redundant AnimatedOpacity(1.0) wrapper in Profiles',
        'Preserved provider category order in IPTV VOD Movies & Series sync/queries (respecting parental controls for 18+/ADULT categories with a lock icon when unlocked)',
        'Added 2-level collapsible/expandable PREFIX | SUBCATEGORY sidebar grouping in IPTV Movies & Series with prefix-group querying across both SQLite and in-memory modes and full Fire TV D-pad traversal',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.4',
      title: 'Prevent Release Tag / APK Download URL 404 Mismatch',
      changes: [
        'Pointed defaultReleaseApkUrl to releases/latest/download/app-release.apk so no fallback ever hardcodes a potentially mismatched version tag URL',
        'Confirmed checkForOtaUpdate() queries GitHub Releases API releases/latest first and uses the exact .apk asset browser_download_url (falling back to version.json only if the API call fails)',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.3',
      title: 'Fix Recurring HTTP 404 in In-App Updater',
      changes: [
        'Prioritized GitHub Releases API `releases/latest` exact `.apk` asset `browser_download_url` so the updater never guesses or overwrites with an unbuilt `version.json` tag URL while CI is still compiling',
        'Encoded literal `+` as `%2B` in GitHub Release asset URLs (`version.json`, `web/version.json`, and URL normalizer) to match actual GitHub Releases download URLs',
        'Replaced raw HTTP 404 failures with a clear "Release APK is still building — try again in 2 minutes." message when the APK asset is not yet uploaded',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.2',
      title: 'Continue Watching, Skip Controls, Always-On Clock & In-App Trailers',
      changes: [
        'Added per-profile FloxPlaybackContextStore persisting full playback resume context (position, duration, lastStreamUrl, provider, quality, audio/subtitle language & index, filter snapshot) plus series-level carryover preferences for seamless Next Episode playback',
        'Updated Movie & Series Details to replace Start Watching with Continue Watching (showing remaining time) when progress is 10s–95%, resuming directly with saved stream/audio/subtitle context and supporting direct episode resume',
        'Added Settings → Playback controls for Offer to skip intros, recaps and credits (master toggle), segmented Intros / Recaps / Credits options (No button | Button | Skip by itself, default Button), Always show clock while watching (default ON, automatic local time zone), and Play trailer behind details artwork (default ON)',
        'Wired player Skip Recap (Ep 2+ only), Skip Intro, Credits / Next Episode (hidden on final episode), saved track restoration, and crisp 12-hour top-right always-on playback clock',
        'Removed external url_launcher trailer handoffs completely, hardened trailer direct stream extraction with fresh-session retry and muted-preview video-only fallback, added in-app Web error fallback, and added delayed muted background trailer preview behind Details artwork with immediate disposal on exit/playback',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.1',
      title: 'Profiles Polish (Avatars, Delete, Reorder, Contrast) & Cloudflare CI Deploy',
      changes: [
        'Replaced washed-out white radial gradients and bright fallback ovals behind profile avatars with rich dark gradients, tinted vector fallbacks, and Image.network frameBuilder progressive loading',
        'Eliminated the Splash → Profiles buffering spinner by displaying cached profiles immediately on frame 1 without blocking avatar precaching, and wrapped profile cards in RepaintBoundary',
        'Hardened Profile Delete (case-insensitive ID matching, tombstones, allowEmpty cloud sync/merge fixes, immediate UI refresh with feedback, and clean fallback/Create redirect when zero profiles remain)',
        'Unified inline ↑/↓ arrows and modal Move Up/Move Down through one _moveProfile helper with optimistic reordering, cloud sync, keyed FocusNodes, and deterministic horizontal/vertical D-pad traversal',
        'Fixed low-contrast focused buttons in the Profile action modal using dark tinted fills with crisp cyan borders (and high-contrast red danger styling for Delete) with Back focus restoration',
        'Updated .github/workflows/release.yml to deploy build/web to Cloudflare Worker (tv.omiahub.com) via cloudflare/wrangler-action@v3 after build-web when CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID secrets are configured',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.7.0',
      title: 'Audio Track Labels, Auto-Hide Hint Bar, Studio Browse, Font Size & CC Filter',
      changes: [
        'Formatted player audio track picker labels with human-readable ISO language names, clean channel layouts (7.1 Surround, 5.1 Surround, Stereo, Mono), and clear Unknown Language fallbacks instead of raw UND/AUDIO/EAC3 strings while keeping Auto (HDMI Passthrough / PCM) first',
        'Updated the bottom remote key-hint bar to hide automatically during uninterrupted playback and reappear only briefly (~3.5s) on D-pad/media key presses or control activity',
        'Made Studios & networks badges on title Details clickable and D-pad focusable, opening a filtered TMDB Studio/Network catalog screen with Back navigation (and /search/company fallback when ID is absent)',
        'Added a persisted Font Size selector (8, 9, 10 default, 11, 12) in Settings → Appearance scaling UI text globally across OmiaTV',
        'Added a Subtitles / CC (Base: English) filter section inside the Filter streams dialog (All, English CC / Subs, Has Subtitles / CC) with regex-based stream marker detection',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.25',
      title: 'Immediate Profile Selection Transition (Zero Tap Delay)',
      changes: [
        'Updated Who\'s Watching? profile selection to set the in-memory active profile synchronously and navigate immediately to the Sync Gate on the tap frame instead of awaiting SharedPreferences reload, backup reads, connection/cache hydration, Watchlist load, or Cloud Vault sync',
        'Moved heavy profile persistence, adult unlock sync, IPTV cache hydration, and sync-gate evaluation into background bootstrap inside FloxInitialSyncScreen with graceful error fallback and instant Skip support',
        'Added a _isSelecting double-tap guard and immediate subtle cyan pressed highlight on tapped profile cards to prevent duplicate route pushes and give instant visual feedback',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.24',
      title: 'Fix Watchlist D-Pad Navigation, Focus Traversal & Back Exit',
      changes: [
        'Added a dedicated top-left back arrow button inside Watchlist and hid the conflicting floating Menu pill and greeting overlay on the Watchlist route',
        'Guaranteed reliable initial D-pad focus via FocusScope and post-frame focus request, plus focus restoration after returning from title details',
        'Replaced wrapping header chips with a single horizontal filter bar and wired predictable directional traversal (including KeyRepeatEvent and off-screen lazy grid scroll-to-focus) across Back, Filter Chips, and Poster Grid',
        'Registered Watchlist with the top-level focus anchor so hardware Back exits cleanly from any filter chip or jumps to top from scrolled cards instead of hitting Home\'s stale anchor',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.23',
      title: 'Illustrated Character Avatars, Category Tabs, Custom URL & Profile Delete',
      changes: [
        'Added 26 open-license DiceBear v9 illustrated character avatars (adventurer, lorelei, bottts, avataaars, fun-emoji) with radial gradient backdrops, Image.network caching/preloading, and automatic vector/icon fallback, plus 10 Cinema & Minimal Icon fallbacks',
        'Upgraded Who\'s Watching? cards to full-bleed rounded-square avatars with smooth D-pad/hover scale and crisp cyan focus rings, and organized the Edit/Create Profile avatar picker into Characters, Stylized, and Icons category tabs',
        'Added an optional Custom Avatar URL field with Apply/Clear controls, http/https validation, and fallback to the selected illustrated avatar on load error',
        'Added a clearly styled Delete button for every profile (including Admin and Member) in the Manage Profiles action modal and Edit Profile screen with a D-pad-friendly confirmation dialog, Back escape, local preference cleanup, active-profile switching, and Create Profile redirect when zero profiles remain',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.22',
      title: 'Fix OTT Hub Navigation, Compact Back Arrow & D-Pad Focus Traversal',
      changes: [
        'Added a compact top-left back arrow button inside OTT Hub and hid the conflicting floating Menu pill and greeting overlay on the OTT Hub route',
        'Guaranteed reliable initial D-pad focus on OTT Hub entry via a dedicated FocusScope and post-frame focus request, plus focus restoration after closing Filter or returning from a provider catalog',
        'Registered OTT Hub with the top-level focus anchor so hardware Back jumps to top / exits cleanly to the navigation rail instead of hitting Home\'s stale offstage anchor',
        'Replaced lazy ListView with mounted SingleChildScrollView and wired full directional D-pad traversal across Header, Section Chips, Sports Streaming, Indian OTT, Rest of the World OTT, and Genres',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.21',
      title: 'Fix Literal \$1/ TMDB URLs, Settings -> IPTV Routing & Recent Searches Clear',
      changes: [
        'Fixed the regex bug in FloxPosterArtwork.normalizeImageUrl where replaceAll(..., r"\$1/") emitted literal \$1/\$1/ paths that caused Fire TV ArgumentError: No host specified in URI file:///\$1/\$1/...',
        'Switched duplicate-slash normalization to replaceAllMapped with cached \$1/ recovery and strict http/https + non-empty host URI validation, and routed Details Cast & Crew profile_path, studio logos, watch provider logos, stills, backdrops, and filmography through normalizeImageUrl',
        'Fixed Settings -> IPTV navigation clearing any stale pushed Movie Details or Settings routes back to root before switching tabs',
        'Added a D-pad-focusable Clear button next to Recent Searches on Search (leaving the 2-column keypad layout unchanged), clearing saved searches and moving focus cleanly to Trending Searches',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.20',
      title: 'Rollback v1.6.19 Regressions, Fix Home Routing, Artwork Error Details & Settings Scrollbar',
      changes: [
        'Rolled back v1.6.19+126 regressions in Details, Discover, Search, Watchlist, Services Rail, and Poster Artwork back to v1.6.18+125 baseline',
        'Fixed Home top-bar Settings button opening Watchlist (_selectMenuIndex(7) -> _selectMenuIndex(8)) and Hero Open Sports Hub button opening IPTV (_selectMenuIndex(4) -> _selectMenuIndex(5))',
        'Updated FloxArtworkDiagnostics (Artwork Health) to surface actual error.runtimeType and shortened error.toString() (~80 chars) across up to 3 lines in Settings -> About instead of generic "other"',
        'Added always-visible Scrollbar (thumbVisibility, trackVisibility, thickness 8) with explicit ScrollControllers to the Settings rail, core Settings panes, and About pane for clear D-pad scrolling',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.19',
      title: 'Shared Poster/Rating Card, 2x2 Unified Filters, Cast/Studios & Watchlist Nav',
      changes: [
        'Added shared FloxPosterCard loader with 4.5s timeout-based Metahub/Cinemeta poster fallback (images.metahub.space/poster/small/<imdbId>/img), w500 posters, w185 cast avatars, and standardized certification badges across Home, Discover, OTT Hub, and Search',
        'Upgraded Home Hero Banner to FloxBannerArtwork with faster 140ms transitions and multi-slide preloading (current, +1, +2, -1) for instant D-pad switching',
        'Added shared compact 2x2 filter panel (Type, Genre, Country/Language, Year, Rating, Sort) across TMDB, Cinemeta, and addon sources in Discover while enforcing active profile PIN restrictions',
        'Fixed Cast & Crew w185 profile_path loading, wired Studios & Networks cards to open a filtered studio/network catalog screen, and added explicit ArrowDown/ArrowUp focus links through Cast & Crew, Studios & Networks, and Where to Watch',
        'Fixed Watchlist D-pad Back/Left navigation traps to return smoothly to the navigation rail/Home, and added Recent Searches Clear button plus compact Genre/Rating filter chips on Search without changing the 2-column keypad layout',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.18',
      title: 'OTT Hub, TMDB Poster Fixes, Sports-Only Queries & Profile Restrictions',
      changes: [
        'Added dedicated OTT Hub screen directly below Home in the navigation rail (housing Sports Streaming, Indian OTT, Rest of the World OTT, and Genres) and removed OTT rows from Home to keep Home fast and clean',
        'Fixed blank TMDB posters and logos across Home, Discover, and OTT by routing URL builders through FloxPosterArtwork.normalizeImageUrl, adding provider ID 2336 for JioHotstar, and loading w185 provider logos instead of multi-megabyte originals',
        'Switched DAZN, ESPN+, F1 TV, and NBA League Pass to Sports-only fixture & broadcast channel queries alongside FanCode instead of generic movie/series feeds',
        'Standardized compact 2-column filter pickers across OTT Hub and Discover (both Cinemeta and TMDB)',
        'Enforced active profile maxRating and blockedGenres restrictions consistently inside ParentalControlService across Cinemeta, TMDB, Discover, Home, and OTT Hub',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.17',
      title: 'Web No-Cache Headers, OTA Cache-Busting & Automated Cloudflare Deploy',
      changes: [
        'Fixed FloxGenrePreset getter (genre.name) in flox_services_rail.dart that blocked v1.6.16 CI builds',
        'Added web/_headers setting Cache-Control: no-cache, no-store, must-revalidate for index.html, flutter_bootstrap.js, flutter_service_worker.js, and version.json on Cloudflare Worker assets',
        'Updated OTA version checks to cache-bust GitHub Releases with ?t=<timestamp>, prioritize GitHub Releases over stale edge-cached version.json, and always select the highest available version across endpoints',
        'Added deploy-web GitHub Actions job on release tags (v*) and manual dispatch to build web and deploy to Cloudflare Worker (floxtv) using CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID secrets',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.16',
      title: 'Wave 36: Fix Blank Posters, Curved Hero Banner & Compact 2-Column Picker',
      changes: [
        'Fixed blank empty poster boxes across Home, JioHotstar/OTT, Watchlist, and Discover by enabling titled styled fallback cards during load/error, sending standard HTTP image headers on native Android/Fire TV, dropping paired cacheHeight distortion, removing /t/p/original/ Watchlist downgrade, and keeping legacy http:// fallback URLs',
        'Redesigned the Home Hero Banner inside a curved rounded-corner card (BorderRadius 22) with border, shadow, smooth gradient scrim, faster 300ms transitions, and adjacent-slide precacheImage preloading so switching feels instant',
        'Standardized compact 2-column rounded card grid pickers in FloxFilterBoxDialog and Discover _SearchableFilterBoxDialog with tightened height/padding, keyboard-aware Back dismissal, and existing PIN-based content/genre filtering intact',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.15',
      title: 'Wave 35.1: Multi-view Polish (2-Split, 3-Split, 4-Grid, Audio & Focus)',
      changes: [
        'Added 2-Split, 3-Split, and 4-Grid Multi-view layouts with automatic decoder teardown for hidden tiles and clean exit disposal so audio never bleeds across screens',
        'Improved D-pad tile navigation with high-contrast focus borders, auto audio routing to the active tile, one-click Audio On/Off mute toggle, and quick action bar (Fullscreen, Change Channel, Mute Audio / Audio On, Remove Tile)',
        'Replaced blank empty slots with clear + Add Channel buttons opening the picker directly, and added auto-fading corner Channel Name + LIVE + audio badges',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.14',
      title: 'Wave 35: Series Episode Posters & Shared 32x D-Pad Seek Bar',
      changes: [
        'Replaced text-only Series Details episode pills with Home-style episode cards showing episode poster thumbnail (falling back to series artwork), clean episode title (E1 • Title) without duplicate filename/tag clutter, duration, watched indicator, and progress bar',
        'Added shared D-pad-focusable and touch-draggable FloxSeekBar widget with smooth speed ramp up to 32x (1x -> 2x -> 4x -> 8x -> 16x -> 32x), live speed pill (>> 32x / << 32x), timestamp preview, and OK/pause commit',
        'Wired FloxSeekBar across all seekable players (player_screen.dart for Movies, Series, Catch-up, Recordings & seekable Live TV; trailer_player_screen.dart for non-WebView trailers) and kept it hidden on non-seekable live streams',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.13',
      title: 'Hotfix: Fix Search Screen Null-Check Crash on Open',
      changes: [
        'Fixed a null-check operator crash when opening Search without an explicit provider region (widget.initialProviderRegion! inside initState)',
        'Replaced remaining unsafe null-assertion operators in Search and FloxSearchBar with safe local null guards',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.12',
      title: 'Live TV Header: Dual Navigation Rail Arrow & Menu Button',
      changes: [
        'Restored the Menu pill alongside the compact top-left Back arrow on Live TV so both are visible and D-pad/touch focusable: the arrow opens the main OmiaTV navigation rail and Menu navigates back to Home / previous screen',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.11',
      title: 'Wave 34.1: Remove TV Catalogue, Inline Stop Reload, Live TV Focus & Catch-up Filters',
      changes: [
        'Removed TV Catalogue from the main navigation rail so destinations stay distinct (Home, Search, Movies, Series, Multi-view, Playlists, Catch-up, Recordings)',
        'Turned the Settings Reload Playlist row into an inline Stop Reload toggle with a red Stop button while syncing, preserving D-pad focus and cancelling cleanly across Settings, Live TV, and the floating toast',
        'Removed the redundant floating Menu pill on Live TV so only the standardized top-left Back arrow opens the main rail, and added safe initial focus fallback so D-pad never stalls on entry',
        'Added horizontal Country pills (All, US, UK, IN, CA, AU, Global) and Sports Hub filter chips to Catch-up, strictly honoring configured Sports visibility and order preferences',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.10',
      title: 'Wave 34: Sync Toast ETA/Stop/Opacity, Compact Back Arrow, Playlists D-Pad Fix & Catch-up',
      changes: [
        'Fixed floating Syncing toast with solid opaque surface (no Settings text bleed-through), live step counter/elapsed/ETA/percentage, D-pad-focusable Stop button, and clean auto-dismiss on finish, error, or cancel',
        'Added standardized compact 38x38 top-left Back arrow button across Live TV, Movies, Series, Catch-up, IPTV Playlists, Multi-view, and Details screens',
        'Fixed D-pad freeze on IPTV Playlists screen by fixing the Back-key focus loop inside text fields, adding initial autofocus on mount, wrapping sections in FocusTraversalGroups, adding PopScope, and fixing prev/next focus chains',
        'Added tv_archive schema support (DB v4), queryCatchupChannels(), and dedicated Catch-up screen wired from the main navigation rail with a clear empty state when no archive channels exist',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.9',
      title: 'Wave 33.1: Always-Shown Post-Profile Sync Gate (New, Up-to-Date & Stale)',
      changes: [
        'Routed every profile selection through the dedicated Sync Gate screen with three clear modes: no playlist configured (Configure Playlist / Continue to App), up to date (brief cached transition with zero re-sync or XMLTV overlay), and initial or expired sync (live step progress with Skip / Go to App)',
        'Removed unused iptv_service.dart import in settings_screen.dart to clear the analyzer warning',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.8',
      title: 'Wave 33: First-Time Sync Screen, Stop Auto-Sync on Reopen & Reload Playlist',
      changes: [
        'Added a dedicated full-screen initial sync screen with progress bar, step status, retry on failure, and D-pad-focusable Skip / Go to App button shown only on first-time setup or newly added playlists',
        'Persisted initialSyncCompleted and lastFullSyncAt per playlist and added a per-playlist single-flight mutex to prevent duplicate overlapping sync runs',
        'Stopped automatic playlist and TV Guide re-sync on app launch, web reload, Home/Search/Live TV mounts, and non-credential edits; enforced the configured update interval strictly and suppressed foreground overlays during silent background runs',
        'Renamed manual refresh actions to Reload Playlist, kept Stop update clearing spinners cleanly, and fixed Live TV top bar channel count formatting (e.g., All channels (9906))',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.7',
      title: 'Wave 32: IPTV Navigation Cleanup, Single App Rail, VOD Filters & Metadata Sync',
      changes: [
        'Removed the redundant middle Live TV overlay drawer and broken Live TV | Movies | Series 3-tab switcher; pressing Back once from Live TV or Movies/Series top level now opens the main OmiaTV navigation rail directly',
        'Moved All channels next to Providers on the Live TV top bar alongside Favourites and Category: (with Hold OK to Pin preserved in the Category picker)',
        'Removed the right-edge A–Z jump rail on IPTV Movies & Series and added a Discovery-style top filter bar (Sort, Genre, Year, Rating, Language, Reset, Search) defaulting to Recently added / New',
        'Labeled the focused title explicitly on the VOD top synopsis strip with active item ID binding so single-show genres and synopses are never mistaken for category-wide tags',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.6',
      title: 'OmiaTV Fire TV Banner & Crisp Logo Rendering',
      changes: [
        'Replaced legacy FLOX Fire TV banner & launcher icons across all Android densities with crisp OmiaTV artwork',
        'Added Lanczos-resampled 128x128 and 256x256 in-app logo assets with density-matched cacheWidth/cacheHeight, FilterQuality.medium, and smooth anti-aliased clipping for splash and headers',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.5',
      title: 'Wave 31 Home Banners, Posters, OTT Platforms & D-Pad Performance',
      changes: [
        'Added stale-while-revalidate hero banner cache, parallel TMDB/Sports hero fetching with 6s per-request timeouts, w1280 backdrop sizing, and exact HTTP/network error logging',
        'Fixed static hero carousel (was paused whenever default Play button had focus) and set smooth 8-second auto-rotation with AnimatedSwitcher transitions',
        'Optimized Home poster memory & scrolling with CustomScrollView lazy rows, w342/w500 bounded memCacheWidth/memCacheHeight, retry-on-remount, and preserved Home scroll/focus state across Back navigation',
        'Fixed OTT platform blank screens and missing posters by removing US-only certification traps on TV/regional catalogs, adding multi-tier US/broad/relaxed fallbacks, and restoring cross-visit OTT caching',
        'Added D-pad Search button on all OTT platform screens (scoped to active platform with one-click widen to global search) and unified 3-column TV-safe Genre/Rating/Year/Language filters with Discovery PIN/admin parity',
        'Removed full-card darkening overlays from Browse By Genre cards so w500 backdrops stay crisp and vibrant behind a subtle bottom label scrim',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.4',
      title: 'Wave 30 IPTV Audio, Preview Sound & Live Buffering Fix',
      changes: [
        'Restored Media3 ExoPlayer volume on stream open after safeStopAndRelease() muted the singleton, and added a D-pad-accessible Mute/Unmute button in the IPTV preview bar',
        'Added audio track codec/MIME logging and automatic fallback selection of the first supported playable audio track when track 0 is silent or unsupported',
        'Tuned live HLS/MPEG-TS buffering (12s-28s, 32 MB cap) for smooth live sports audio on Fire TV, bypassed 1.0x audio resampling, and added Audio Compatibility Mode (Auto / Stereo PCM Compatibility / Software Decode) in Playback > Audio',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.3',
      title: 'Android Native Splash OmiaTV Logo',
      changes: [
        'Replaced Android native launch_logo.png splash asset with the OmiaTV icon',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.2',
      title: 'About Download Code & Direct APK Link',
      changes: [
        'Added D-pad friendly Download / Update App block in Settings > About with short code, short URL, direct APK link, and Copy buttons',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.1',
      title: 'OmiaTV Release & Web Hosting Alignment',
      changes: [
        'Moved raw brand sheet out of app assets while retaining assets/images/omiatv_icon.png',
        'Updated GitHub Release titles to OmiaTV and added Cloudflare Worker assets configuration',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.6.0',
      title: 'OmiaTV Brand Identity & New Logo',
      changes: [
        'Replaced Android launcher/adaptive icons, Fire TV banner, and Web icons/favicon with the new OmiaTV icon',
        'Updated splash screen, Who\'s watching? profile screen, navigation headers, and About screen with the new OmiaTV logo and coral-purple wordmark',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.5.0',
      title: 'OmiaTV Rebrand',
      changes: [
        'Rebranded user-facing display name, splash wordmark, profile header, About page, settings, release notes, and web metadata to OmiaTV',
        'Updated user-facing web URL references to https://tv.omiahub.com while preserving existing profiles, Cloud Vault sync, and Firebase Auth',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.4.2',
      title: 'Wave 29.1 Entry Anti-Resale Notice & APK SHA-256 Checksum',
      changes: [
        'Added non-intrusive private-testing not-for-sale notice to the profile entry screen footer',
        'Added automatic app-release.apk.sha256 checksum generation and attachment in the GitHub Release workflow',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.4.1',
      title: 'Private-Testing Build & Anti-Scam Notice',
      changes: [
        'Removed payment/paywall scaffolding and subscription plan UI entries',
        'Added private-testing not-for-sale notice inside Settings > About alongside TMDB API attribution',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.4.0',
      title: 'Wave 29 (Reverted in v1.4.1)',
      changes: [
        'Reverted and removed in v1.4.1; OmiaTV remains free for private testing only',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.3.0',
      title: 'Wave 28 Release Hardening, Cross-Repo Publishing & TMDB Attribution',
      changes: [
        'Enabled Dart code obfuscation and split debug symbol archiving in the Android release workflow for crash symbolication without exposing symbols publicly',
        'Prepared GitHub Actions release publishing on softprops/action-gh-release@v3 with optional cross-repo public release target support',
        'Added compliant TMDB attribution and link to https://www.themoviedb.org inside Settings > About',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.72',
      title: 'Wave 27.9 Unified Browser Footer Cleanup',
      changes: [
        'Removed the temporary D-pad focus debug readout pill and unused key-label debug state from the unified 3-tab Live TV / Movies / Series browser footer after soak testing',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.71',
      title: 'Wave 27.8 Shared 2-Screen Multiview (OmiaTV LIVE & SportsHub)',
      changes: [
        'Added FloxMultiviewScreen side-by-side 16:9 dual-stream player launched from Multiview top-bar buttons in OmiaTV LIVE and SportsHub',
        'Implemented single active audio focus switching (instant mute/unmute without reloading streams), Swap, Fullscreen handoff, and virtualized inline channel picker',
        'Added non-blocking amber warning when both panes share a single-connection (max_connections <= 1) Xtream account, plus HD/FHD variant preference and staggered dual-decoder startup',
        'Added deterministic D-pad navigation with top-left Back pill, PopScope back handling, and bounded dual-decoder teardown on exit or fullscreen transition',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.70',
      title: 'Wave 27.7 OmiaTV LIVE, Player Back, SportsHub & Exit Cache Polish',
      changes: [
        'Fixed IPTV fullscreen single-step Back navigation via PopScope and added a D-pad-reachable top-left Back pill with deterministic focus links to bottom player controls',
        'Added lightweight focused-row and preview-bar marquee scrolling in OmiaTV LIVE, unified Country/Region filter state, switched filtered-empty state to Clear Filters, and expanded Cricket channel matching',
        'Fixed SportsHub top-bar overlap/clipping on 1280x720 and 1920x1080 Fire TV and Web viewports with explicit clipping, flexible sizing, and D-pad-reachable refresh control',
        'Added confirmed 3x Back temp-cache cleanup on Android (image cache, cacheDir/externalCacheDir contents, and stale APK cache files) without touching user data or settings',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.69',
      title: 'Wave 27.6 Home Hero Backdrops, Trailer Overlay, api.tmdb.org Failover & Watchlist Fixes',
      changes: [
        'Routed Home Hero backdrops through FloxPosterArtwork backdrop mode with IMDb Metahub background fallback and clean cinematic gradient + title fallback when artwork fails',
        'Kept card and hero backdrops visible under trailer previews by mounting/fading the muted trailer layer only after first-frame readiness and hiding it on error or timeout',
        'Enabled session-sticky api.tmdb.org mirror failover for Home TMDB hero and rail requests',
        'Routed Watchlist posters through FloxPosterArtwork with IMDb Metahub fallbacks, separated rating/year/type/title into non-overlapping slots, and consolidated each card to single-click D-pad OK activation',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.68',
      title: 'Wave 27.5 Discover Header, TMDB Default Sentinel, Catalog-Matched Genres & Artwork Fallbacks',
      changes: [
        'Fixed Discover Row 1 layout so the Welcome greeting overlay never overlaps Score or clips right-side filter pills on 1280x720 / 1920x1080 Fire TV and Web viewports',
        'Replaced null dropdown sentinel in Source (plus OTT and Maturity) with explicit non-null sentinel keys so switching back to TMDB (Default) works reliably without dropdown errors',
        'Matched Cinemeta Genre options strictly per (type, catalog.id), kept All as the first Genre option (sending no genre= parameter), added synthetic Type: All merge/dedupe, and enforced strict adult-gate filtering across sources, catalogs, genres, and results',
        'Added automatic api.tmdb.org mirror fallback for Discover requests, removed aspect-distorting cacheHeight in FloxPosterArtwork, and wired IMDb Metahub poster/small/backdrop fallbacks',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.67',
      title: 'Wave 27.4 Cloud Vault Safety, Profile Delete Tombstones & Debrid Key Fix',
      changes: [
        'Hardened Cloud Vault pull and push with non-destructive field-level merging and empty-payload omission so saved IPTV playlists, Stremio addons, API keys, and TMDB credentials are never wiped',
        'Added TV-safe Delete Profile on the Profile Edit screen with PIN verification, last-profile/sole-Admin lockout protection, and Firestore deletion tombstones so deleted profiles stay deleted across Fire TV and Web',
        'Fixed Connect Real-Debrid API Key -> Save & Continue D-pad OK focus handling, added masked token entry with visibility toggle, live API verification, and clear inline error messages',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.66',
      title: 'Wave 27.3 Unified 3-Tab Browser D-Pad State Machine',
      changes: [
        'Replaced geometric focus traversal in FloxVodScreen with a single persistent root Focus Zone + Index state machine (tabs, sidebar, grid) so focus never drops across Live TV / Movies / Series tab switches',
        'Isolated all tabs, sidebar rows, grid cards, and A–Z rail buttons with ExcludeFocus so only the root FocusNode (and Search input when editing) participates in keyboard routing',
        'Added deterministic Back unwind via PopScope, analytical ScrollController offset math for 254,965+ titles, 200ms debounced async tab switching, and high-contrast cyan cursor vs muted teal active styling',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.65',
      title: 'Wave 27.2 IPTV Sync, Stop Update & Connection Diagnostics',
      changes: [
        'Fixed stuck IPTV sync state and unresponsive Update button with cold-start stale state cleanup, live elapsed/item progress, and explicit already-running feedback',
        'Wired real HTTP AbortableRequest + per-sync client cancellation for Stop update, plus HTTP status and HTML challenge validation before JSON parsing',
        'Moved TEST CONNECTION directly below Update in Playlists & Updates with lightweight player_api.php diagnostics (Server, Auth, Latency, Active/Max Connections)',
        'Added per-provider TTL/in-flight locks, streaming XMLTV EPG parsing, and non-blocking inline sync progress on Live TV',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.64',
      title: 'Wave 27.1 Web Cache Busting, Cloud Vault Profile Merge & Discover Stremio Sources',
      changes: [
        'Fixed Firebase Hosting Cache-Control ordering so index.html, version.json, flutter_bootstrap.js, main.dart.js, and canvaskit/** are always revalidated while hashed assets stay immutable',
        'Hardened Cloud Vault profile sync with updatedAt timestamps, non-destructive remote merge before push, and automatic startup pull for persisted Web sessions',
        'Added dynamic Source selector (TMDB + installed Stremio addon catalogs), searchable Filter... modals, stray Row 2 All label cleanup, isolated poster focus repaints, and static loading placeholders',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.63',
      title: 'Wave 26 Home Browse By Genre 16:9 Backdrops & Discover Deep-Link',
      changes: [
        'Added deduplicated TMDB w780 genre backdrop fetcher in FloxIptvIngestionService with SharedPreferences 7-day TTL caching and graceful dark gradient fallback',
        'Upgraded Home Browse By Genre row to 16:9 landscape FloxBannerArtwork cards with dark scrims, crisp white genre titles, and soft cyan outer focus glow',
        'Wired direct OK/tap navigation from Home genre cards into Discover pre-filtered to that exact genre',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.62',
      title: 'Wave 25 Fresh Global & 90-Day Coming Soon on Home and Discover',
      changes: [
        'Added dynamic TMDB Discover endpoints in FloxIptvIngestionService for Fresh Global Movies/Series (180-day global newest-first) and Coming Soon Movies/Series (90-day rolling future window sorted chronologically) with null-poster filtering, canonical deduplication, and zero-rating suppression',
        'Added Fresh Global Movies, Fresh Global Series, Coming Soon Movies, and Coming Soon Series horizontal rows on Home with non-overlapping countdown badges (Tomorrow / In Xd / Mon DD) and Releases dates',
        'Added a compact Fresh Global toggle pill to Discover Row 2 respecting Type and Genre filters while bypassing restrictive language/vote-count defaults',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.61',
      title: 'Wave 24 Discover Slim 2-Row Header, Menu Clearance & Card Badge Separation',
      changes: [
        'Collapsed the 4-row Discover header into 2 slim non-overlapping rows: Row 1 (118px Menu clearance + Discover + single-line horizontal boxed dropdowns) and Row 2 (result count + All / Playable / Refresh / Reset)',
        'Separated card availability badge and circular overflow button into a single top Row and removed redundant top-right fallback year badge so 2026 never overlaps the overflow icon',
        'Added FocusNodes for Row 2 pills and guarded FocusNode.requestFocus() calls with mounted && context != null && canRequestFocus',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.60',
      title: 'Wave 23 SportsHub Filter Bar, 4-Tier Live/EPG/Rights Ranking & Unstarted Cricket Score',
      changes: [
        'Rebuilt the SportsHub Today / Tomorrow / This Week / Live Now / Region / League filter row into a single Clip.none scrollable Row with divider spacing and explicit D-pad traversal so Live Now never clips or overlaps',
        'Added defensive ESPN geoBroadcasts parsing and bilateral tour-aware cricket broadcaster priorities (e.g. Fox Cricket, Seven, Kayo, Sky Sport NZ, Willow, TNT Sports ahead of generic Sky Sports Cricket / Star Sports for Australia vs New Zealand)',
        'Implemented deterministic 4-tier channel ranking (Tier 1 EPG Match -> Tier 2 Primary/API Broadcaster -> Tier 3 Generic Fallback -> Tier 4 Unverified) with subtle EPG MATCH / BROADCASTER badges and #1 auto-preview',
        'Replaced misleading 0 with - (and Yet to bat in Scores card) for unstarted cricket innings when the opponent has already batted',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.59',
      title: 'Wave 22 OmiaTV LIVE Filter Bar Cleanup, Resolution Badge Nudge & Preview D-Pad Lock',
      changes: [
        'Removed Recents and trailing playlist-group shortcut pills from the OmiaTV LIVE top filter row while keeping Provider, Country, Group, All, Favorites, Sports, Search, and Sync intact',
        'Nudged the bottom-left live resolution badge cleanly above active subtitle cues so captions are never covered',
        'Wired FocusNodes and 4-way D-pad traversal between channel rows (FloxChannelActionRow), preview CC / Favorite / Fullscreen buttons, and the top bar with mounted/context FocusNode guards',
        'Kept the preview CC button visible and focusable with an auto-hiding toast when no subtitle tracks are available',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.58',
      title: 'Wave 20.1 Player/IPTV Privacy Curtain Completion, Clock Isolation & VOD Stall Diagnostics',
      changes: [
        'Isolated FloxPlayerScreen clock updates into a leaf ValueListenableBuilder so periodic clock ticks never rebuild the video surface tree',
        'Guarded FocusNode.requestFocus() calls in FloxIptvScreen with mounted && context != null && canRequestFocus checks',
        'Added in-memory VOD stall counter in FloxPlayerService tracking >= 400ms buffering pauses and watchdog_triggered events per VOD session',
        'Added compact read-only Last VOD Stalls diagnostic line alongside Last Exit Reason and Artwork Health in Settings -> About',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.57',
      title: 'Wave 21 Cross-Screen Artwork Reliability, TMDB Mirror & Bounded Image Cache',
      changes: [
        'Hardened FloxPosterArtwork, FloxProfileArtwork, and new FloxBannerArtwork with URL normalization (rejecting null/N/A/undefined, upgrading http->https, resolving relative TMDB paths) and sequential poster/banner/Metahub fallback chains',
        'Added automatic api.themoviedb.org -> api.tmdb.org session fallback in FloxIptvIngestionService.getTmdb()',
        'Capped PaintingBinding.instance.imageCache to 150 items / 50 MB in main.dart for low-RAM Fire TV stability',
        'Routed bypassed Hero banners, backdrops, and posters in Home, Discover, Details, Movies, Series, and VOD screens through the shared artwork helpers',
        'Added FloxArtworkDiagnostics ring buffer with compact Artwork Health status and Clear Image Cache button in Settings -> About',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.56',
      title: 'Wave 20 Player Hard-Reset, Fail-Closed Privacy Curtain & Single-Decoder Back Exit',
      changes: [
        'Added strict single-active-session generation tokens, firstFrameRendered gating, and bounded safeStopAndRelease() in FloxPlayerService to prevent stalled native flushes from freezing Fire TV on Back',
        'Added synchronous opaque black privacy curtains and generation-keyed video surfaces across FloxPlayerScreen, FloxIptvScreen, and SportsMatchDetailScreen so previous Movie/Channel frames never bleed through on Back, Stop, buffering, errors, or backgrounding',
        'Enforced single-decoder Fullscreen handoffs (stopping preview before push, 300ms cooldown on return) and resolved Back/PopScope collisions in SportsMatchDetailScreen',
        'Added lightweight playback exit breadcrumbs and Android API 30+ ActivityManager exit-reason diagnostics in Settings -> About',
        'Separated the OmiaTV LIVE preview pane top-center live clock pill and bottom-left live resolution badge into non-overlapping layouts',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.55',
      title: 'Wave 19 Home Screen Single-Row Top Bar Standardization',
      changes: [
        'Collapsed the 2-row Home header into a single standardized horizontal top bar (Menu, Settings, Reorder Rows, and Category dropdown pill) flush at the top safe edge',
        'Wired the Category dropdown pill (<Selected Category> ▾) to the shared FloxFilterBoxDialog modal (All, Movies, Series, Soap, Shows) with D-pad Up/Down/OK/Back navigation and focus restoration',
        'Reclaimed vertical space previously used by the second pill row for the Hero banner and update banner, and guarded all top-bar FocusNode requests',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.54',
      title: 'Wave 18 Shared Compact 3-Button Action Row (Favorite, Play/Live Waveform, Fullscreen)',
      changes: [
        'Added shared FloxChannelActionRow compact 3-button translucent capsule (Favorite, Play/Live Waveform, Fullscreen) with crisp D-pad focus rings and crash-safe FocusNode guards',
        'Added lightweight FloxLiveWaveformIndicator that animates only while a channel is actively previewing and pauses when idle to conserve Fire TV resources',
        'Updated IPTV / OmiaTV LIVE rows to use the compact action capsule, freeing horizontal space for long channel names',
        'Updated SportsHub Match Detail verified channel rows to use the same 3-button action row and synced Favorite toggles directly with IPTV Favorites',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.53',
      title: 'Wave 17 SportsHub Crash Fix, Header Overlap, Global League Emblems & Empty-Count Diagnostics',
      changes: [
        'Fixed ESPN scoreboard HTTP 400 Bad Request failures by removing unsupported ?dates= range query parameters, restoring live and upcoming fixtures for NFL, NBA, MLB, NHL, MLS, and global leagues',
        'Added cross-timezone US evening slate matching for Today and clear empty-state diagnostics distinguishing feed fetch failures (with Retry) from off-season/no-games-today',
        'Replaced broken 404 league logo fallback URLs with verified ESPN CDN emblems and replaced the harsh white UFC tile with a subtle dark translucent badge with bounded image memory caching',
        'Moved the SportsHub Back button and SPORTS HUB title into a full-width top header row with reserved Menu pill clearance so top-left controls never overlap',
        'Hardened SportsHub Fire TV stability with ScrollController content-dimension guards, lazy-list cacheExtent and ValueKeys, mounted/async guards, and null-safe ESPN JSON parsing',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.52',
      title: 'Wave 16 Settings Cleanup, About/Nav Crash Fix & Auto-Hide Hint Bar',
      changes: [
        'Removed the duplicate Addons category and embedded pane from Settings so Addons lives solely in the main Menu',
        'Hardened Settings category index clamping, lazy-list focus caching (cacheExtent), mounted/context focus guards, and About Row overflow protection',
        'Removed the duplicate local footer bar from Settings and updated FloxBottomHintBar to auto-hide after 4s of inactivity and collapse cleanly when hidden',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.51',
      title: 'Wave 15 Rename Sources & Addons Setting to Stream Filters',
      changes: [
        'Renamed the Sources & Addons Settings menu entry and sub-screen header to Stream Filters (subtitle: Stream sorting & quality filters) to avoid confusion with the dedicated Addons menu entry',
        'Preserved all Settings routes, FocusNode traversal, and persisted preference keys unchanged',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.50',
      title: 'Wave 14 Series / Episode Stream Resolution & Upcoming Release Dates',
      changes: [
        'Added episode-level TMDB external_ids IMDb fallback when show-level imdb_id is missing, and preserved clean {imdb_id}:{season}:{episode} queries for Stremio and Debrid addons',
        'Fixed Xtream Codes series episode resolution so harvested series entries always resolve exact episode URLs via get_series_info (supporting both map and list episode payloads) with normalized title matching',
        'Parsed TMDB next_episode_to_air and episode air_date values to display Releases <Mon DD, YYYY> badges on upcoming episodes and informative pre-broadcast status messages instead of false empty-stream errors',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.49',
      title: 'Wave 13 OTT Poster Fallbacks, Clean Fallback Cards & Non-Overlapping Badges',
      changes: [
        'Added multi-language TMDB/Cinemeta poster fallback resolution (include_image_language=en,te,hi,ta,ml,kn,bn,mr,null), bounded in-memory poster cache, URL normalization, and debug error logging for regional OTT catalogs such as ETV Win',
        'Eliminated double-rendered title/metadata text on fallback OTT cards by adding showTitleInFallback: false on FloxPosterArtwork in FloxServiceCatalogScreen',
        'Separated top-left rating and top-right maturity certification badges with Flexible + gap spacing so badges never overlap at any card width',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.48',
      title: 'Wave 12 SportsHub Real League Logos & 4-Frame Match Detail',
      changes: [
        'Replaced generic white Material icons in the SportsHub left LEAGUES rail with real global league emblem logos (dynamically resolved from ESPN scoreboards with verified fallbacks, Web CORS proxy retry, and styled monogram fallback pills)',
        'Rebuilt Match Detail into a balanced 2x2 4-frame TV layout: Top-Left Match Banner with team crests & broadcasters, Bottom-Left Verified Live IPTV Channels with Re-check, Top-Right Click-to-Preview Live Video Player (Mute, Stop, Fullscreen, live resolution pill, and hard stop on exit), and Bottom-Right Standings | Scores frame',
        'Wired deterministic 2D D-pad focus navigation landing on the first verified live IPTV channel and traversing cleanly between channels, preview controls, and standings/scores tabs',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.47',
      title: 'Wave 11B IPTV Subtitles, Media3 ExoPlayer Stability & Fullscreen Live Clock',
      changes: [
        'Fixed IPTV embedded subtitle detection and rendering across Android Media3 ExoPlayer and Web HLS.js: emitted tracks on STATE_READY and HLS level/fragment loads, avoided Web textTracks index mismatch, cleared stale cues immediately on channel switch/Off/stop, and added a preview CC toggle + cue overlay',
        'Moved the fullscreen Live TV clock pill to Top-Center so top-right broadcaster watermarks (e.g. WILLOW) remain unobstructed',
        'Hardened Android Media3 ExoPlayer stability for 1.5–2 GB RAM Fire TV devices with bounded DefaultLoadControl thresholds (24 MB live / 48 MB VOD), session/detach guards on MethodChannel and EventChannel, and defensive PlaybackException recovery',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.46',
      title: 'Wave 11A IPTV UI, Sub-Menu Navigation, Logos, Actions & Resolution',
      changes: [
        'Fixed IPTV left drawer Live TV / Movies / Series D-pad navigation trap by isolating drawer FocusScope, excluding obscured background focus, pinning All channels & Favourites above the scrollable group list, and deferring focus restoration via post-frame callbacks',
        'Removed the duplicate Menu pill in the IPTV header when embedded inside FloxHomeScreen so only one clean Menu button appears',
        'Fixed wrong Sports 18 artwork on non-sports channels by requiring word-boundary Sports 18 title matching, suppressing repeated placeholder stream_icon URLs across unrelated channels, keying logo images uniquely with gaplessPlayback: false, and falling back to styled channel-initials badges',
        'Added D-pad-focusable Favorite (★) and Fullscreen (⛶) action buttons beside Play (▶) on every channel row and in the top-right preview header',
        'Added live stream resolution badge (4K, 1080p, 720p, 576p, 480p, SD with WxH when decoded, or title-inferred tag while loading) and moved the live clock pill to Top-Center over the IPTV preview',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.45',
      title: 'Wave 10 Player Stability, Resume Prompt & Sticky Option Popups',
      changes: [
        'Replaced the washed-out Resume/Dismiss glow overlay with a crisp dark translucent card (#0E1A26 at 0.92 opacity), sharp white typography, and single-button cyan focus outline without heavy boxShadow washout',
        'Fixed Resume/Dismiss D-pad focus isolation and activation (Select/Enter/A, D-Pad Left/Right, and pointer clicks), prevented OSD auto-hide collisions, and marked the prompt resolved for the session after Dismiss or Resume',
        'Made Audio, Subtitles, and Stream Source option popups sticky with barrierDismissible: false, PopScope guards, 380ms post-open key-event cooldown, cancelled OSD hide timers while open, and clean D-Pad Up/Down/OK/Back navigation',
        'Hardened Player stream open/stop serialization with a generation token and added defensive try/catch guards around seek, track selection, completion, and error callbacks',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.44',
      title: 'Wave 9 Discover Performance & Filter Modal Clipping Fix',
      changes: [
        'Eliminated multi-second D-pad Left/Right lag across Discover filter pills by isolating pill focus state with RepaintBoundary, disabling per-pill Scrollable.ensureVisible scrolling when already at top, and removing expensive shadow blur animations',
        'Decoupled background stream probe updates from full-screen setState() rebuilds via ValueNotifier so only individual availability badges and the playable counter refresh',
        'Optimized Discover catalog loading and Fire TV RAM stability: bounded lazy SliverGrid (addAutomaticKeepAlives: false, cacheExtent: 360px), offloaded TMDB JSON decoding with compute(), loaded Pages 1-2 first with single-page scroll pagination, and passed display-sized cacheWidth (capped at 520px) to FloxPosterArtwork',
        'Fixed FloxFilterBoxDialog right-edge clipping on TV screens using dynamic MediaQuery constraints (maxWidth <= 560px / 68% width, maxHeight <= 78% height), insetPadding (32x24), and clean Flexible header text wrapping',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.43',
      title: 'Wave 8 Home Top Header Alignment & Hero Space Reclaim',
      changes: [
        'Anchored Home top action pills (Menu, Settings, Reorder Rows, Web Changelog) and category pills (All, Movies, Series, Soap, Shows) flush to MediaQuery.viewPaddingOf(context).top + 10px with an 8px row gap, removing redundant SafeArea double-padding',
        'Re-aligned _HomeUpdateBanner, _WelcomeGreeting, and hero content top padding to match the compact header height without overlap or clipping',
        'Preserved smooth D-Pad Up/Down focus traversal across the action row, Web changelog pill, category pills, update banner, hero, and poster rails',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.42',
      title: 'Wave 7 Shared Core, Auto-Hide Hint Bar & Sticky Exit Dialog',
      changes: [
        'Converted the global bottom remote-hint footer bar to an overlay that appears for ~3.8s on screen entry or D-pad/remote key press and smoothly slides/fades out, staying hidden during full-screen video and modal dialogs',
        'Guarded the 3x Back exit trigger with a 400ms post-open debounce timestamp and _isExitDialogOpen singleton flag so trailing KeyUpEvent and PopScope callbacks cannot dismiss the popup',
        'Rendered Exit OmiaTV? with barrierDismissible: false and PopScope(canPop: false) with no auto-dismiss timer so the dialog stays visible until user action',
        'Autofocused Exit (Exit | Stay) to stop FloxPlayerService, call SystemNavigator.pop(), and invoke exit(0) cleanly on Fire TV / Android TV; Stay or Back after 400ms resets the Back counter to 0',
        'Capped Flutter in-memory ImageCache to 50 MB (maximumSizeBytes) and 250 decoded images (maximumSize) before runApp to prevent OOM crashes on 1.5–2 GB RAM Fire TV devices',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.41',
      title: 'Wave 6 Universal Modal Filters, FanCode Sports & 4K Artwork',
      changes: [
        'Extracted shared centered cyan-bordered FloxFilterBoxDialog (UP/DOWN • SELECT, rounded active-check tiles, exclusive D-pad trap, Back dismissal) and standardized it across Discover, OTT Catalogs, IPTV, SportsHub, Watchlist, and Add-ons',
        'Unified canonical FloxGenres matching Discover across Discover, OTT / Provider Catalogs, and Watchlist',
        'Upgraded FanCode with a crisp vector sports crest emblem, original network logo resolution, and a sports-only live/upcoming/replay/IPTV channel feed',
        'Standardized the 5-pill All | Movies | Series | Soap | Shows category bar across all OTT & provider catalog screens alongside Home, Discover, Search, and Watchlist',
        'Removed aggressive cacheWidth thumbnail downsampling, upgraded posters to TMDB w500/w780 with FilterQuality.medium and BoxFit.cover, and replaced blank poster boxes across Cast & Crew and every media grid with chained fallbacks and styled gradient artwork cards',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.40',
      title: 'Wave 5 Playback Lifecycle, Clean Exit & TV Layout Alignment',
      changes: [
        'Enforced hard stop and blank video canvas in FloxPlayerScreen and FloxIptvScreen on PopScope, RouteAware.didPushNext, dispose, and tab/screen switches so no lingering audio or frozen frames remain',
        'Fixed 3x Back and Exit OmiaTV confirmation on Fire TV / Android TV to stop playback, bypass swallowing PopScopes, and invoke SystemNavigator.pop() + exit(0) for clean app termination',
        'Fixed Home top header vertical overlap by stacking Menu/Settings/Reorder Rows above All/Movies/Series/Soap/Shows in a properly spaced Column with clean D-Pad Up/Down traversal',
        'Moved Back and Menu into a dedicated top header bar on Details so scrolled sections never slide underneath, and added deterministic index-0 focus entry on Cast & Crew and horizontal carousels',
        'Replaced the three full-width source bars on Details with a single compact horizontal row of inline action pills beside Pinned Sources',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.39',
      title: 'Wave 4 Global Taxonomy, Deep Discover, Unified Search & Multi-User Vault',
      changes: [
        'Standardized global Movies | Series | Soap | Shows taxonomy across Home, Discover, Search, and Watchlist with unbounded classic + recent Soap serials, Reality/Talk Shows (Bigg Boss), and RouteAware auto-reset to All on exit',
        'Upgraded Discover to parallel multi-page queries (100+ titles immediately + infinite scroll + Playable Now auto-deepening), a Continent-grouped Country dropdown, and live cache-busted Refresh Streams',
        'Fixed Search compound reality queries (bigboss -> Bigg Boss), eliminated blank posters with strict w500 fallback cards, removed non-OmiaTV tabs, and connected cached IPTV VOD & Live TV directly into Search & Details',
        'Cleaned up the Add-ons screen header & inline inputs, restored multi-user Firebase Cloud Vault Sign Up (SMTP OTP) + Sign In, and upgraded Parents Guide with detailed scene-by-scene When & Where breakdowns',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.38',
      title: 'Wave 3 Live-Only IPTV, Multi-Provider VOD Harvester & SportsHub Pro',
      changes: [
        'Rebuilt the IPTV screen into a live-only 2-frame layout with top filters (Provider, Country, Category/Group, Favorites/Recents, FloxSearchBar) and 2 full-height side-by-side frames (Channel List + Live Preview), removing EPG rows',
        'Added background Multi-Provider Xtream VOD Harvester syncing PrimeHub, Flix Stream, and all saved providers in non-blocking chunks with persistent local caching, title normalization, TMDB ID extraction, and Movies/Series/Soap/Shows classification',
        'Upgraded SportsHub with TheSportsDB + regional/cricket-board team crests, crisp global broadcaster/EPG network badges (Willow, Star Sports, Sky Sports, Fox Cricket, ESPN, TNT), points-table standings, toss/venue/session status, and full team stats',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.37',
      title: 'Wave 2 Player Buffering, Zero-Prompt Subtitles & Focus Polish',
      changes: [
        'Separated Live IPTV (12s warm read-ahead buffer, 64 MiB cap, 18s stall watchdog with max 1 silent reconnect) and VOD (120s forward / 60s back buffer, 256 MiB cap, direct relative D-Pad seek) profiles across ExoPlayer and Web hls.js',
        'Removed the Gemini API key prompt from the player Subtitles dialog; auto-resolved free embedded and OpenSubtitles v3 VOD subtitles plus Live IPTV / US Sports embedded CEA-608/708, DVB, and WebVTT closed captions',
        'Isolated the Resume from MM:SS? (Resume / Dismiss) pill in its own autofocus FocusScope cleanly above the bottom player bar',
        'Shrink-wrapped and centered the curved bottom player control pill around its visible action buttons',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.36',
      title: 'Wave 1 TV Navigation, Menu Focus Memory & Snappy Trailers',
      changes: [
        'Added standardized 1x/2x/3x Back state machine (1x Back jumps to First Item or pops sub-screen, 2x Back opens Menu Drawer, 3x Back opens Exit OmiaTV? confirmation)',
        'Added anywhere-in-app Left Menu Drawer with focus memory so D-Pad Right or Back returns directly to the exact original screen and poster',
        'Added slim 26px translucent bottom remote-navigation hint footer bar underneath every screen (auto-hidden during full-screen video playback)',
        'Unified Search, Settings, IPTV, and VOD search inputs into standardized on-demand FloxSearchBar (no soft keyboard until OK/Enter or tap)',
        'Enforced deterministic initial D-pad cursor placement and explicit OrderedTraversalPolicy in SportsHub Match Details to land on the 1st verified channel',
        'Optimized Discover/Home/Settings focus with RepaintBoundary, 80ms GPU focus borders, KeyRepeatEvent throttling, 600ms poster expansion, and <=1.5s Fire TV inline trailers',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.35',
      title: 'CI Release Pipeline Fix & Fire TV APK Rollout',
      changes: [
        'Fixed .github/workflows/release.yml parse failure caused by referencing secrets.FIREBASE_SERVICE_ACCOUNT in step-level if conditions (which blocked v1.2.28+57 through v1.2.34+63 CI runs) by checking the env var inside bash',
        'Published unified v1.2.35+64 release for Fire TV OTA, GitHub Releases, GitHub Pages, and Firebase Hosting (OmiaTV-tv.web.app)',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.34',
      title: 'Flutter Web dart2js 64-bit PIN Hash Compatibility Fix',
      changes: [
        'Replaced 64-bit FNV-1a integer literals (0xcbf29ce484222325, 0x100000001b3, 0xFFFFFFFFFFFFFFFF) in FloxProfileStorage.computeSaltedPinHash with BigInt.parse(..., radix: 16) arithmetic so dart2js compiles cleanly without exceeding JavaScript 53-bit integer precision',
        'Preserved exact unsigned 64-bit XOR/multiply byte order and 16-char hex digest output for full Fire TV and Firestore Cloud Vault PIN compatibility',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.33',
      title: 'Fast TMDB w500 Search Posters, 350ms Debouncing & Shimmer Fallbacks',
      changes: [
        'Added session-cached _TmdbPosterResolver in FloxSearchScreen mapping Cinemeta IMDb IDs via /3/find/{imdb_id}?external_source=imdb_id (with /3/search/movie & /3/search/tv title + year fallback) to crisp TMDB w500 posters',
        'Preferred resolved TMDB w500 posters immediately on Flutter Web instead of images.metahub.space, and added automatic TMDB w500 retry on Android/Fire TV image errors',
        'Updated search input debouncing to 350ms and added immediate precacheImage preloading for the first 8 visible Movies and Series posters',
        'Replaced static clapperboard placeholders with animated dark shimmer skeletons during loading and styled typography fallback cards when no upstream poster exists',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.32',
      title: 'Discover Compact D-Pad Dropdowns, Cross-Media Rating Queries & Strict PIN Gating',
      changes: [
        'Replaced the 7 stacked filter chip rows in FloxDiscoverScreen with a single compact wrap of 40px dark-glass D-pad dropdown pills (Type, Genre, OTT, Language, Year, Score, Maturity, Sort) and added left clearance beside the floating Home button so Discover never overlaps',
        'Fixed cross-media certification queries: normalized US MPAA, US TV, India CBFC, and UK/Intl ratings into canonical maturity tiers; mapped Movie maturity queries across US/IN/GB (/3/discover/movie) and merged up to 3 pages of /3/discover/tv + Cinemeta series candidates resolved via /3/tv/{id}/content_ratings',
        'Enforced strict two-layer PIN lockdown via ParentalControlService: hides 17+/18+/21+/NR/Adult options when locked, auto-resets restricted filters on profile lock, forces include_adult=false, and strips mature/adult items post-fetch',
        'Added FocusScope-trapped dark-glass dropdown dialogs with auto-focus on the active selection, smooth D-pad Up/Down scrolling, and Back dismissal returning focus to the trigger pill',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.31',
      title: 'Actor Bio & Filmography Modal, Frosted Details Cards & Studio Logos',
      changes: [
        'Replaced the 2-line Cast & Crew popup with a dark-glass Actor Profile modal powered by TMDB /3/person/{person_id}?append_to_response=combined_credits (with name search fallback and session caching), showing w500 portrait, role badge, birth info, expandable Biography, and separate Movies & Series filmography rails that open each title directly',
        'Filtered adult credits out of actor filmography whenever !ParentalControlService.instance.isAdultUnlocked and added full 4-way Fire TV D-pad navigation across Close, More/Less, Movies, and Series rails',
        'Redesigned Sources, Cast & Crew, Studios & networks, and Where to watch with translucent frosted glass (#0D1322 at 58% opacity), full-bleed w500 Cast & Crew portrait cards with bottom gradient scrims, and a sleeker Sources pill strip',
        'Parsed TMDB networks and production_companies logo_path (w300) into compact frosted studio badges with contrast backing plates, fixed Where to watch • IN encoding, and compacted provider cards into 64px horizontal pills',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.30',
      title: 'Player Back Button, Cross-Stream Isolation & Curved Auto-Hiding Controls',
      changes: [
        'Added a high-contrast, D-pad- and pointer-focusable top-left Back button inside FloxPlayerScreen (visible whenever the overlay is awake or paused) that immediately stops playback, clears active media state, and exits cleanly',
        'Prevented stale video/audio bleed between Movie/VOD streams and the IPTV inline preview by calling stop() before opening any stream or on exit/dispose, keying video surfaces by stream URL, and rendering a clean dark placeholder when inactive',
        'Removed redundant -10s, +10s, Play/Pause, Mute, Vol -, and Vol + pills from the player overlay and wrapped the remaining utility controls in a single all-corners-curved glass container (BorderRadius 24) that wakes on D-Pad Up/Down and auto-hides after 4s',
        'Added direct remote shortcuts: OK/Select toggles Pause/Play when hidden with a centered Paused • Press OK to Play badge, D-Pad Left/Right seeks -10s/+10s on seekable VOD streams with an OSD badge, and Mute/M toggles mute while Volume Up/Down pass through to the system',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.29',
      title: 'Cloud Vault Profile & PIN Lock Sync (Fire TV ↔ Web)',
      changes: [
        'Added pull-before-push protection on Firebase Cloud Vault sign-in using server-first Firestore reads (GetOptions(source: Source.server) with offline cache fallback) so fresh Web sessions never overwrite Fire TV backups',
        'Serialized the full OmiaTV profiles list (ID, name, avatar/colors, isKids, and salted/hashed PIN lock fields) plus active parental control settings into apps/OmiaTV and merged remote profiles by ID/name during Pull Now',
        'Reloaded SharedPreferences from disk and notified activeProfileNotifier, profilesListNotifier, and ParentalControlService immediately after Pull Now so the Welcome badge and Settings → Profiles update without a browser refresh',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.28',
      title: 'Firebase Hosting Migration (OmiaTV-tv.web.app)',
      changes: [
        'Configured Firebase Hosting locked exclusively to site OmiaTV-tv (https://OmiaTV-tv.web.app) via .firebaserc and firebase.json in project my-streaming-apps-cloud',
        'Ported web/_headers cache-control rules to firebase.json (no-cache on index.html, version.json, flutter_service_worker.js, flutter_bootstrap.js, and manifest.json; immutable long-term caching on hashed JS/WASM/font/image assets)',
        'Added optional Firebase Hosting auto-deploy step in .github/workflows/release.yml guarded by secrets.FIREBASE_SERVICE_ACCOUNT',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.27',
      title: 'Live IPTV & Sports HUB Playback Buffering & Connection-Lock Fix',
      changes: [
        'Distinguished live IPTV streams (isLive == true or .m3u8/.ts live channels) from seekable VOD/Debrid streams in FloxPlayerScreen stall watchdog, increasing live jitter tolerance to 15 seconds with clean stream reload only past 15s and no backward seek recovery',
        'Configured live HTTP keep-alive and demuxer reconnect flags (reconnect=1, reconnect_streamed=1, reconnect_delay_max=5) for transient packet jitter resilience',
        'Eliminated parallel GET byte-range stream probes in Sports HUB verifyLiveChannelsForFixture to prevent 1-connection IPTV server throttling/cooldowns, ranking candidate channels from loaded playlist metadata & local EPG (preferring FHD/HD over 4K/RAW and exact broadcast network + country matches)',
        'Passed full IptvChannelEntry metadata, custom playback headers, and ordered backup candidates directly from Sports HUB match details to FloxPlayerScreen',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.26',
      title: 'Wave 6 UI Clarity: High-Res Artwork, Inline Poster Trailers, 16:9 Episode Stills & Watchlist Metadata',
      changes: [
        'Upgraded TMDB image resolution tiers across Home, Details, and Watchlist (w1280/original backdrops, w500 posters/stills, FilterQuality.high) and replaced full-image Hero haze with a targeted bottom-to-top #080A0F reading gradient',
        'Added primary genre tags to Home poster cards, removed static Trailer text labels, and added ~800ms D-pad dwell-triggered 16:9 horizontal expansion with inline trailer playback and mute/unmute toggle',
        'Upgraded Series Details episode cards to 16:9 widescreen episode stills (TMDB /tv/{id}/season/{n} still_path and Cinemeta thumbnails) with bottom watched-progress bars and S01 E01 metadata',
        'Added rating badges, primary genre tags, parental certification pills, and automatic metadata backfill to Watchlist cards and FloxWatchlistRepository',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.25',
      title: 'Addons Wave 5: Compact Layout, Guidance Banner & Live Community Catalog',
      changes: [
        'Tightened Addons top layout to remove wasted top whitespace and added an inline manifest.json URL quick-install input, debounced live search, and category filter chips',
        'Added a clear user guidance banner explaining that community Stremio and Torrent / Debrid addons can be browsed and installed directly without external URLs (with stremio-addons.net attribution)',
        'Integrated live stremio-addons.net/api/v0/addons (sort_by=stars&order=desc with cursor pagination) and /api/v0/categories with a 28-addon offline fallback catalog and 1-click Install / Installed / Remove actions',
        'Enforced strict ParentalControlService.isAdultUnlocked filtering (nsfw=false, omitting nsfw category, and filtering adult/18+/XXX addons)',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.24',
      title: 'Navigation Cleanup: Removed Cloud Screen & Destination',
      changes: [
        'Removed the Cloud screen (Emby, Jellyfin, Silo, WebDAV, IPTV VOD cloud browser views) and its navigation drawer destination and route mapping from FloxHomeScreen',
        'Re-indexed remaining navigation destinations (Search, Home, Discover, IPTV, Sports Hub, Addons, Watchlist, Settings) and verified 4-way Fire TV D-pad focus traversal',
        'Preserved all shared background services (Debrid stream resolution, Watchlist sync, Settings backup/restore, Xtream/M3U IPTV VOD repositories, and Parental Control state)',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.23',
      title: 'PIN-Gated Parental Control, Profile Sorting, 2.5s Hero Banner & Multi-Row OTT Grids',
      changes: [
        'Added centralized ParentalControlService with PIN-gated full access vs Parental Safe enforcement across TMDB, Home, Discover, Search, OTT, IPTV Live/VOD/EPG, Watchlist, and FloxPlayerScreen entry',
        'Added Move Up / Move Down profile sorting persisted in SharedPreferences, D-pad 4-digit PIN entry & setup modals, profile access badges, and removed unused StremioTV card',
        'Set Home Hero Banner auto-rotation to 2.5s and removed left/right overlay arrow buttons',
        'Upgraded Home Live TV channel cards with generously proportioned crisp original logos and Web wsrv.nl CORS proxy fallback',
        'Rendered full Wave 11.1 Indian & Rest of the World OTT directories across multi-row D-pad Wrap grids (without All Indian/World OTT summary cards) with a vibrant royal-blue to magenta-pink JioHotstar badge',
        'Updated OTT provider screens to query newest-first releases capped at today with Refresh, Sort, Country, and Genre D-pad/touch dropdowns',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.22',
      title: 'IPTV Groups Inset, 3-Tab Switcher D-Pad Fix & Recently Watched Removal',
      changes: [
        'Added safe inset to the IPTV top bar Groups button and slide-out Groups/App Rail drawers so the header, mode tabs, and top categories clear the outer Home button rail',
        'Unified the 3-tab mode switcher (Live TV | Movies | Series) across Live TV, Movies, and Series views with deterministic 4-way Fire TV D-pad Left/Right focus traversal',
        'Removed the Recently Watched filter and section from the IPTV screen sidebar and channel queries',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.21',
      title: 'Sports HUB 17% Rail, Real Team Logos, Verified IPTV Matching & Single-Row Player Bar',
      changes: [
        'Narrowed Sports HUB left rail to 17% (83% fixtures grid) and arranged the 6 country selector pills into a uniform 2x3 grid (Row 1: ALL, US, UK; Row 2: IN, AU, NL)',
        'Added multi-path ESPN logo extraction (team.logo, team.logos, athlete.headshot, and ESPN combiner fallback) with cross-platform TeamLogoWidget (automatic wsrv.nl CORS proxy retry on Web before crest fallback)',
        'Polished Matchup Hero Banner and fixture posters with dual team-colored radial/linear spotlights (color & alternateColor), glowing circular logo medallions (92x92 hero, 64x64 poster), W-L record pills, and high-contrast VS/score badges',
        'Normalized IPTV channel names & XMLTV EPG titles (stripping country prefixes & quality tags), expanded team/nickname/league/network alias matching, and replaced HEAD-only stream checks with GET byte-range / M3U8 playlist inspection',
        'Standardized FloxPlayerScreen bottom control bar onto a single uniform horizontal row with consistent chip height, FittedBox scaling on TV/desktop, and horizontal scroll fallback on narrow screens',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.20',
      title: '2-Frame Sports Hub, Live Countdown Posters, Team Rosters & Live Clock',
      changes: [
        'Rebuilt Sports Hub with a 2-frame layout: Country selector (US, UK, NL, AU, IN, ALL) + league list with active fixture counts on the left, and Today / Tomorrow / This Week / Live Now filters on the right with full 4-way Fire TV D-pad navigation',
        'Added glowing dynamic match posters powered by ESPN scoreboard APIs with official team logos, W-L records, live scores, and real-time 1-second ticking countdowns',
        'Added SportsMatchDetailScreen with ESPN game summary stats, team rosters, and a parallel Live IPTV Channel Verification Gate that probes stream reachability & EPG matches before displaying verified channels',
        'Added LiveClockWidget (1-second ticking HH:MM:SS + local date/timezone) to the Sports Hub header and the top-right HUD of FloxPlayerScreen for IPTV / Live TV channels',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.19',
      title: 'Playback Stability Hotfix: Mid-Stream Stall Watchdog & Buffer Tuning',
      changes: [
        'Added 3-second mid-stream stall watchdog in FloxPlayerScreen that detects 9-second frozen playback or unexpected mid-stream network errors/stops and automatically reopens the stream and seeks back to the last known position (up to 3 retries before surfacing the recovery / Open in VLC dialog)',
        'Tuned Media3 ExoPlayer read-ahead load control buffers (live 8s–30s, VOD 25s–90s) and added capped 5s HTTP reconnect retry policy (DefaultLoadErrorHandlingPolicy) with mid-stream buffering watchdog while preserving hardware MediaCodec decoding with automatic software fallback',
        'Ensured stall watchdog timers dispose cleanly on pause, completion, source/channel switch, and player exit',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.18',
      title: 'Wave 10 & Wave 4C: Multi-Filter Discover with Real-Time Stream Probing & Subtitles',
      changes: [
        'Implemented Wave 10 Multi-Filter Discover Screen with 7 cumulative horizontal filter pill rows (Media Type, Genre, OTT Provider/Network, Language, Release Year, Rating & Maturity, Sort), Playable Now toggle, and Reset Filters',
        'Added real-time parallel stream probing across IPTV/Xtream VOD, Jellyfin, Emby, Stremio addons, Real-Debrid, TorBox, and Easynews with live availability badges and unified detail modal with Watchlist toggle',
        'Fixed Subtitles modal showing only Off by merging embedded tracks and OpenSubtitles/Stremio addon tracks with Reload Subtitles, auto-selecting top English tracks, and rendering parsed SRT/VTT cues in a synced Flutter caption overlay across Mobile, Tablet, Fire TV, Android TV, Google TV, and Web',
        'Added Gemini API Key setting (persisted in SharedPreferences & synced with flox_connections_backup.json / Shared Cloud Vault) plus Translate to English with AI (gemini-2.5-flash) and Generate AI English Subtitles (gemini-transcribe-1 with gemini-2.5-flash fallback)',
        'Fixed Next Ep disabled on S1E1 by auto-fetching TMDB/Cinemeta season episodes in the background and wiring episode-to-episode stream resolution & playback transitions for Prev Ep / Next Ep',
        'Cleaned up remaining seeder arrow mojibake (â†’ -> →) in stream sources and player metadata',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.17',
      title: 'Wave 13: Cross-Platform Watchlist Fix, Sidebar Order & Universal Poster Actions',
      changes: [
        'Unified Watchlist persistence and reactive updates across Details screen, Player HUD Watchlist button, Poster action menu, and WatchlistScreen with SharedPreferences and Shared Cloud Vault sync',
        'Moved Watchlist immediately before Settings across all navigation layouts with unbroken D-pad traversal',
        'Added universal poster action modal (Open Details, Play, Add/Remove Watchlist) supporting D-pad long-press/Menu, touch long-press and corner menu button, mouse right-click, and keyboard ContextMenu/Shift+F10, plus responsive 2-6 column Watchlist grid breakpoints',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.16',
      title: 'Wave 4B: Tablet & Android Stream Playback Engine Fix',
      changes: [
        'Enhanced Media3/ExoPlayer native playback with explicit User-Agent & custom stream headers, cross-protocol HTTP/HTTPS redirects, MPEG-TS/CBR seeking extractors, and reliable decoder fallback for HEVC, MKV, .ts, and AC3/EAC3 streams without 00:00 stalls',
        'Updated Stream Playback Interrupted modal with primary auto-focused Open in VLC / External (Android ACTION_VIEW video/* preferring VLC with system chooser fallback) and Switch Source beside Retry Stream, replacing misleading Web CORS errors on native Android',
        'Added Android 11+ <queries> package visibility for VLC and MX Player in AndroidManifest.xml and sanitized double-encoded UTF-8 mojibake (•, –, \') across Details and Player screens',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.15',
      title: 'Wave 4A: Video Player Bottom Control Bar Enhancements',
      changes: [
        'Added series-only Prev Ep and Next Ep controls on the player bottom bar (automatically disabled on S1E1 and the final available episode)',
        'Added in-player Sources stream switcher modal (RD+, TB+, Addon, and IPTV links), quick + Watchlist / In Watchlist toggle synced with Wave 12 Watchlist, and Mute / Vol - / Vol + audio pills',
        'Added prominent Open in VLC pill launching external video players (ACTION_VIEW / vlc:// / intent:) while pausing internal playback, with responsive Wrap layout and full Fire TV D-pad traversal',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.14',
      title: 'Wave 12: Fire TV Watchlist Screen, 6-Column D-Pad Grid & Cloud Vault Sync',
      changes: [
        'Added Fire TV-optimized Watchlist screen with D-pad Filter/Sort bar (All, Movies, TV Shows with live counts + Recently Added, Title A–Z, and Release Year sort toggle) and focus-safe empty-state Back to Home guard',
        'Built 6-column 2:3 poster grid matching Home Screen style (1.08x focus scale, glowing border, cached ContentRatingService maturity badges, MOVIE/SERIES badge, and release year) with full 4-way D-pad traversal',
        'Added short-press Select to open Details, long-press Select / Menu / Delete removal with 5-second non-blocking Undo toast & automatic focus handoff, plus SharedPreferences, flox_connections_backup.json, and Shared Cloud Vault (Firebase) sync',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.13',
      title: 'Wave 11.1: Expanded Global OTT Directory, Persistent Connection Backup & Cloud Vault D-Pad Fix',
      changes: [
        'Expanded Global & Regional OTT directory across US/Global Majors (including MGM+ & Starz), FAST, UK & Europe, Asia-Pacific, North & Latin America, and Niche & Sports while excluding Middle East & Africa platforms',
        'Added atomic external JSON snapshot backup (Download/OmiaTV/flox_connections_backup.json) with app-external fallback, automatic startup restore when local storage is empty, defensive Android Keystore error handling, and consistent release signing',
        'Fixed Shared Cloud Vault (Firebase) modal Fire TV D-pad focus trap, 4-way Email <-> Password <-> Action Buttons traversal, and high-contrast focused button styling',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.12',
      title: 'Wave 11: JioHotstar Local Logo Asset & Dynamic Per-OTT Catalog Fetching',
      changes: [
        'Added local JioHotstar brand logo asset (assets/images/ott/jiohotstar.png) bound directly to the JioHotstar tile and mapped to TMDB provider IDs 122|220 under watch_region=IN',
        'Fixed per-OTT catalog isolation by keying OTT cache and provider queries strictly by (providerId, watchRegion, mediaType) with with_watch_providers + with_networks fallback for network-exclusive originals',
        'Added All OTT tiles for Indian OTT and Rest of the World OTT rows querying each categorys combined OR-separated TMDB provider IDs',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.11',
      title: 'Wave 3: English Audio & OpenSubtitles Auto-Injection + In-App Trailer Playback',
      changes: [
        'Player now auto-selects the English audio track when a stream has multiple audio tracks, prefers an embedded full-dialogue English subtitle (non-forced/SDH first), and otherwise fetches the top English subtitle from OpenSubtitles (by IMDb ID, season and episode) and attaches it, showing a brief "English subtitles loaded" toast',
        'Watch Trailer on the Hero Banner and Movie/Series Details now plays inside OmiaTV: resolves the best official YouTube trailer from TMDB, plays it directly in the Media3 player (Select = Play/Pause, Left/Right = -10s/+10s) and falls back to an embedded youtube-nocookie WebView, with a focused Close Trailer button and Back-button dismissal',
        'Shows "No trailer available" when TMDB has no trailer; external YouTube app redirects removed for trailers',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.10',
      title: 'Wave 2.2: Poster Maturity Rating Badges (TV-MA, 18+, PG, UA) & Full 4-Way Home D-Pad Navigation',
      changes: [
        'Added cached, rate-safe FloxContentRatingService (max 4 concurrent lookups, 14-day valid TTL / 3-day empty TTL in SharedPreferences) resolving TMDB movie release_dates and TV content_ratings with IN -> US -> first non-empty priority',
        'Added color-coded top-right maturity rating pills (Crimson for TV-MA/R/A/18+/21, Amber for TV-14/PG-13/UA 13+/16+, Royal Blue for PG/TV-PG/UA/12, Emerald for G/TV-G/U) on 2:3 poster cards across Home and OTT/Genre catalogs using ExcludeFocus + IgnorePointer',
        'Restored full 4-way (Up/Down/Left/Right) Home Screen D-pad traversal: scrolls target row into view and picks the nearest attached FocusNode before calling requestFocus(), moves Up cleanly from any column in row 0 to the Hero Banner primary CTA, and uses descendantsAreFocusable: false on poster cards',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.9',
      title: 'Wave 2.1: Unified TMDB v3/v4 Key Resolver, ZEE5 Logo Fix, Single JioHotstar & 21 Regional Indian OTTs',
      changes: [
        'Unified TMDB credential resolution across SharedPreferences (tmdb_api_key, tmdbApiKey, settings_tmdb_api_key) and Firestore Vault (metadata.tmdbApiKey) with automatic whitespace trimming and v3 api_key / v4 eyJ... Bearer token support',
        'Fixed OTT catalog error handling: distinguishes HTTP 401 ("TMDB API key rejected (401) — check key in Settings") with D-pad-focusable Open Settings & Retry buttons, and falls back to Cinemeta when no TMDB key is saved',
        'Fixed ZEE5 provider logo (removed wrong Microsoft Store clapperboard hash, refreshed dynamically from TMDB watch/providers IN by exact provider_id 232)',
        'Merged JioHotstar / JioCinema and Disney+ Hotstar into a single JioHotstar tile (provider IDs 122 | 220) with automatic saved-order deduplication migration and a dark #111827 logo surface',
        'Expanded Indian OTT row to 21 Pan-India & regional platforms (including Amazon MX Player, Lionsgate Play, Discovery+ India, ShemarooMe, Tentkotta, ManoramaMAX, Saina Play, Addatimes, NammaFlix, Planet Marathi, Chaupal) with branded typographic cards, language badges, and regional-language hybrid TMDB discovery',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.8',
      title: 'Wave 2: Dynamic Hero Slideshow, Indian & World OTT Rows, Overhauled Genres, Live TV Home Row & Launcher Reordering',
      changes: [
        'Upgraded the Home Hero Banner to a dynamic 6.5s auto-advancing slideshow (pauses while focused, with Left/Right slide controls and indicator dots) pulling New & Upcoming Movies, New & Upcoming Series, and Live/Upcoming Sports with prominent Category + Date/Time badges',
        'Split OTT Services into two dedicated Home rows: Indian OTT (JioHotstar, Disney+ Hotstar, SonyLIV, ZEE5, Sun NXT, Aha, Prime Video India, Netflix India, FanCode, Hoichoi, ETV Win) and Rest of the World OTT (Netflix, Apple TV+, Max, Hulu, Peacock, Paramount+, Disney+, BBC iPlayer, Rakuten Viki, Crunchyroll, Tubi, Pluto TV)',
        'Overhauled Genre tiles with curated TMDB backdrop artwork, multi-stop dark-glass gradients, custom icons, and glowing focus borders, adding Reality (10764), Romance (10749), and History (36)',
        'Added a Live TV Channels 16:9 widescreen row to the Home Screen fed by synced IPTV playlists with channel logos, current EPG titles, glowing LIVE focus badges, and 1-click playback',
        'Added Home Screen Row Sorting (Reorder Rows modal + section header long-press) and Launcher-style Hold, Select & Move reordering inside both OTT rows and Genres, persisted locally and synced to Firestore (users/{uid}/apps/OmiaTV)',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.7',
      title: 'Wave 1: Glowing 2:3 Expanding Posters, Smart Row D-Pad Nav & Context-Aware Back Rule',
      changes: [
        'Upgraded Home Screen Movie & Series cards to 2:3 portrait posters that expand smoothly (1.08x) on D-pad focus/hover with an elevated ambient glow, animated gradient border, and crisp on-focus rating/year/quality badges',
        'Wired explicit per-row FocusNodes and column memory across Popular Movies, Popular Series, Services, Genres, and New Releases so D-pad Up/Down navigation never drops focus',
        'Implemented context-aware Home Back button behavior: pressing Back on any poster or row past row 0 item 0 scrolls smoothly to the top and focuses the first poster; pressing Back while already on the first poster opens Settings',
        'Removed the redundant standalone Action & Adventure row from Home Screen (Action & Adventure remain under Genres)',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.6',
      title: 'Shared Firebase Cloud Vault, My Media 2:3 UI & Cache-First Sync, Modal Focus Trap & Update Banner Fix',
      changes: [
        'Added Shared Firebase Cloud Auth & Firestore Vault (users/{uid}/shared_connections/default & users/{uid}/apps/OmiaTV) for cross-app sync across OmiaTV with safe offline fallback, auto-pull on sign-in, debounced background push, and Link to TV QR pre-population',
        'Overhauled My Media with a compact 2-row TV-safe toolbar, standard 2:3 portrait poster cards, in-library keyword search, Media Type / Source / Genre / Year / Sort filters, and strict cache-first filesDir + SQLite sync for Emby, Jellyfin, Sillo & WebDAV',
        'Trapped D-pad focus inside all Settings modals via FocusScope(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop) with Back-key dismissal and focus restore, and fixed active cyan pill text/icon contrast (#0A111F) in Add IPTV Playlist (All 5 Modes)',
        'Made Startup Update Banner Later button always focusable/dismissible (including Back key) and hardened Fire TV / Android REQUEST_INSTALL_PACKAGES permission check & fallback toast so download never freezes at 100%',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.5',
      title: 'Persistent Connections Master Config Storage & WebDAV Cloud Sync',
      changes: [
        'Hardened Connections persistence to save a master JSON config in Android filesDir / persistent app support storage alongside SharedPreferences so Force Stop + Clear Cache retains all saved credentials and IPTV playlists',
        'Added WebDavSyncManager using HTTP Basic Auth supporting GET pull (with JSON structure validation and live UI refresh) and PUT push (formatted flox_config.json backup)',
        'Added a D-pad- and touch-friendly WebDAV Sync card & dialog inside Settings -> Connections with WebDAV File URL, Username, App Password, Sync Now (Pull), and Backup to Cloud (Push)',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.4',
      title: 'QR / Link to TV Active Profile Metadata Transfer',
      changes: [
        'Included active sender profile metadata (profile name, avatar/colors, and profile ID) in QR / Link to TV sync payloads',
        'Updated Link to TV payload receiver to switch & merge into an existing matching profile, rename default Admin when only default profiles exist, or create & activate the incoming profile so Home immediately displays Welcome, <ProfileName>',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.3',
      title: 'Universal Startup Update Banner, 1-Click APK/Web Installer & Automated Release Pipeline',
      changes: [
        'Added UpdateService checking GitHub Releases (and cache-busted version.json on Web) on app launch and resume against PackageInfo.fromPlatform()',
        'Added a high-contrast, D-pad/touch/keyboard-focusable Update Available notification banner on the Home screen and an update badge on Settings synced with Settings -> About',
        'Added 1-click Download & Install with live progress, REQUEST_INSTALL_PACKAGES permission check, and FileProvider APK installation on Android / Fire TV, plus Reload New Version & Download Android / Fire TV APK actions on Web',
        'Added .github/workflows/release.yml to analyze, build APK + GitHub Pages Web (/OmiaTV/), publish GitHub Releases with app-release.apk, and deploy to GitHub Pages',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.2',
      title: 'Live TV Provider Filter, Fire TV 1-6 Player Deck D-Pad & SportsHub NetworkTime Sync',
      changes: [
        'Added D-pad-focusable IPTV Provider dropdown next to Groups filtering channels, category counts, and Groups drawer per provider, plus subtle provider tags on channel rows and preview header',
        'Wired sequential 1..6 Fire TV D-pad traversal across the full-screen Player Deck (Play/Pause -> Prev Ch -> Next Ch -> Audio -> Subtitles -> Aspect) jumping cleanly across the Spacer, Up to Back, Down to Play/Pause, and resetting the auto-hide timer on every key',
        'Added HTTP Date header NetworkTime UTC offset synchronization in FloxSportsService so drifted device clocks never break Live Now / Today / Tomorrow / Upcoming buckets',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.1',
      title: 'SportsHub Cricket/EPG Bridge, Default Subtitles & Web Channel Zapping Fixes',
      changes: [
        'Added FloxSportsService integrating ESPN Cricket Header, ESPNcricinfo Current Matches, multi-day Test match inclusion in Live Now & Today, and local IPTV epg_programs sports merging with exact channelId tuning',
        'Fixed SportsHub Watch Live black-screen hang with a 6s-capped focusable Back overlay, View Channels label on completed matches, and FHD/HD channel preference over RAW on Web',
        'Auto-enabled saved default subtitle language (Settings -> Playback) on ExoPlayer and Web hls.js/HTML5 textTracks unless explicitly set Off in session',
        'Fixed Next Ch / Prev Ch videoElementNotMounted on Web by clearing errors, stopping old hls.js instances, deferring openStream post-frame, normalizing Xtream .ts to .m3u8, and falling back from failing RAW/50FPS streams to sibling FHD/HD channels',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.2.0',
      title: 'Discovery Top-Level Genre/Country Filters & Split-Pane Federated Multi-Source Search',
      changes: [
        'Added D-pad focusable top-level Genre & Country filter pill bars and active filter reset bar on Discovery, refreshing all global OTT, Indian regional OTT (JioHotstar, ZEE5, SonyLIV, aha, Sun NXT, Amazon MX Player), and installed Stremio catalog rows simultaneously with 250ms debounce and drill-down filter preservation',
        'Rebuilt Search into a split-pane Left TV Keyboard (6x6 focusable grid + physical keyboard typing) and Right Federated Results view across TMDB Pages 1-3, installed Stremio catalog addons, instant SQLite IPTV VOD, and SQLite + live Emby/Jellyfin/Silo/WebDAV media servers with deduplication, Load More pagination, Recent & Trending Searches',
        'Enabled full Flutter Web parity with sqflite_common_ffi_web IndexedDB persistence, hls.js + mpegts.js + HTML5 video routing, and CORS proxy relay',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.16',
      title: 'D-Pad Deck & Switcher Navigation, High-Contrast TV Pills, Full Media Server Sync & Live SportsHub',
      changes: [
        'Fixed D-pad navigation below full-screen Player Decks by isolating focus from the native video surface and ordering bottom OSD controls',
        'Fixed IPTV drawer D-pad focus across the Live | Movies | Series catalog switcher and replaced washed-out glass controls with crisp high-contrast TV pills',
        'Replaced the 250-item media server fetch with full multi-view StartIndex/Limit=500 pagination for Emby & Jellyfin and recursive BFS indexing for Silo & WebDAV backed by SQLite my_media_items',
        'Rebuilt OmiaTV SportsHub as a Live & Upcoming Match Center featuring Live Now / Today / Tomorrow / Upcoming tabs, multi-sport scoreboard score/clock sync, and Watch Live broadcast channel matching',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.15',
      title: 'Instant Live TV SQLite Auto-Sync, 66% Preview Stage & Clean Header Layout',
      changes: [
        'Fixed Live TV showing 0 channels / stuck Syncing by unifying Settings & Live TV playlist resolution (including Xtream URL credential extraction & default IPTV connection fallback), committing live_channels immediately before VOD/Series/EPG, and wrapping sync state in try/finally',
        'Auto-triggered SQLite playlist sync whenever Live TV opens with 0 channels or when saving/updating playlists in Settings',
        'Enlarged the top-right Live TV Preview box to 66% height with a crisp 34% EPG Schedule panel beneath it',
        'Removed the floating Welcome overlay on IPTV screens and aligned Search, Sync, and Clock/Date cleanly in the top header without overlap',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.14',
      title: 'Singleton Media3 ExoPlayer, SQLite IPTV/VOD Indexing & OmiaTV UI',
      changes: [
        'Replaced all external/legacy player layers with a single reusable Media3 ExoPlayer singleton (FloxPlayerService) featuring seamless preview-to-fullscreen texture reparenting, HDMI passthrough/PCM fallback, dual Live/VOD load profiles, >8s stall auto-reconnect, Audio/Subtitle/Aspect D-pad OSD, and 10s SQLite watch_history resume & auto-next episode',
        'Added sqflite indexed storage (flox_iptv.db) with isolate batch parsing for Live TV, Movies, Series, and XMLTV EPG feeds returning paginated queries in <15ms',
        'Built OmiaTV-first 3-zone Schedule-beside-list Live TV UI (plus Classic & Guide grid layouts), 2-step Left-Arrow slide-out Groups & Main App Rail drawers, and 3-tier cascading Sports filters (Region -> League)',
        'Added OmiaTV Provider VOD browser (Movies | Series toggle, left category rail, synopsis banner, 5-column poster grid, vertical # A-Z jump rail) and 2-column Series/Movie Details screen with Season pills and glowing cyan episode rows',
        'Added OmiaTV Settings covering Channel screen layout, Startup options, EPG time offset, and Remote control shortcuts',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.12',
      title: 'Live TV Multi-Level Sports Filters, Inline Preview & Crash-Free Lifecycle',
      changes: [
        'Added cascading 3-level Live TV Sports filters (Sports -> Region/Country: US/UK/India/CA/AU/Global -> Sport/League: NFL/NBA/Cricket/Tennis/Football/Motorsport) with smart group + channel name matching and live channel count badge',
        'Added strict single-decoder serialization and pre-dispose surface detachment across FloxPlayerService, FloxIptvScreen, and FloxPlayerScreen to eliminate Fire TV channel-switching crashes',
        'Wired channel row Play arrow directly to inline OmiaTV Media3 preview playback inside the preview frame',
        'Upgraded Live TV D-pad cursor highlights (2.5px glowing cyan/pink borders, subtle focus scale, bright fill) and smooth traversal across Category Drawer, filter rows, and channel rows',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.11',
      title: 'Internal Media3 Playback Fix, Redirect Handling & Clean 404 Handling',
      changes: [
        'Configured OmiaTV internal Media3 player to default to VLC/3.0.20 HTTP headers (User-Agent + Accept: */*), bypass the Dart DoH proxy on fast Debrid/CDN hosts, and mount native video surfaces before prepare()/open()',
        'Unified playback inside OmiaTV internal engine before reporting any Playback Error',
        'Treated HTTP 404 addon stream responses as neutral 0 streams (Not found) and collapsed the Diagnostics banner by default behind the Diagnostics button on Choose a source',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.10',
      title: 'Fix DoH HTTPS TLS Handshake (Resolved Global HTTP 400 on All Addons & Debrid)',
      changes: [
        'Fixed critical DoH connectionFactory bug in flox_platform_io_native.dart where Socket.startConnect bypassed TLS (SecureSocket.secure) on port 443, sending plaintext HTTP to HTTPS endpoints and causing HTTP 400 / Invalid request method across Torrentio, AIOStreams, Comet, Real-Debrid, TorBox, Emby, CloudStream, and Torrent indexers',
        'Applied SNI-preserving SecureSocket.secure upgrade to both createFloxHttpClient and the local DoH proxy server so DoH DNS resolution and HTTPS TLS handshakes succeed cleanly across Android TV, Fire TV, and Desktop',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.9',
      title: 'Live Cinemeta IMDb Fallback, Per-Addon Diagnostics & Zero Addon Skipping',
      changes: [
        'Fixed Cinemeta catalog search fallback (/catalog/{type}/top/search={query}.json without double URL encoding) with title + release-year scoring whenever TMDB /external_ids is missing, rate-limited, or returns non-200',
        'Fixed Stremio manifest parsing for types/idPrefixes nested inside resources[] and prevented stream addons from being skipped due to empty or differing idPrefixes once a valid tt... IMDb ID is resolved',
        'Added a live per-addon Diagnostics banner & toggle chip on Choose a source (TMDB | IMDb | Addons loaded + per-addon HTTP/timeout badges in the sidebar and banner)',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.8',
      title: 'Debrify Two-Pane Source Chooser, Strict IMDb tt Resolution & 15s Parallel Aggregator',
      changes: [
        'Enforced strict tt\\d+ IMDb validation and TMDB /external_ids resolution before querying Stremio addons, preventing HTTP 400 errors from numeric/tmdb IDs on Comet, TorBox, and AIOStreams',
        'Built Debrify-style two-pane Choose a source UI with a 260px SOURCES sidebar (live per-provider spinners, counts, search status footer) and Sort / Filter / full release metadata cards (size, seeders, leechers, tracker, age, color-coded quality/HDR/audio tags)',
        'Upgraded unified aggregator to 15s independent parallel per-provider timeouts, added per-server Personal Media reporting, and completely excluded Live IPTV channels from Movie/TV streams',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.7',
      title: 'Web IPTV Preview hls.js, Preview Hit-Testing & Settings Focus Navigation',
      changes: [
        'Added Web hls.js v1.7.4 playback to embedded IPTV Live Preview & Sports Hub match previews with deferred DOM attach, muted autoplay fallback, and pointer-transparent HTML5 <video> surface',
        'Upgraded preview frame click hit-testing and smooth fullscreen focus handoff',
        'Fixed Settings menu tab click/D-pad focus sync, prevented child panes from stealing category focus, isolated IPTV sync progress rebuilds, cleared top-left Home pill overlap, and wired ArrowLeft in IPTV Guide to open Categories',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.6',
      title: 'Unified Debrid/Addon Streams, Embedded IPTV Preview, Real OTT Logos & OTA Rollout',
      changes: [
        'Added persistent local TMDB-to-IMDb (tt...) caching shared across Home, Services, Genres, Search, Details, and the Stream Aggregator with 12s per-provider parallel timeouts and live per-source stream counts',
        'Fixed Android / Fire TV embedded IPTV Live Preview video surface attachment and automatic VLC/3.0.20 User-Agent + HTTP reconnect fallback',
        'Removed the unwanted Play Channel button from the preview box, restored the row Play Arrow (▶), fixed the Playback Error D-pad focus trap, and consolidated duplicate sync overlays into one compact header pill',
        'Upgraded the Home Services rail to clean logo-only dark rounded cards with verified official brand logos for all 23 OTT services (no monograms or region subtitles), automatic US watch_region fallback on 0 results, and full TV Show genre ID mapping (Action 10759, Sci-Fi 10765, War 10768)',
        'Updated cross-platform OTA updater endpoints to pksankeerth/OmiaTV with version.json + GitHub Releases detection, synchronized Android/Web/Windows icons, and verified Web hls.js v1.7.4 playback',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.5',
      title: 'Embedded IPTV Preview Surface & D-Pad Navigation Polish',
      changes: [
        'Restored smooth virtualized IPTV channel row D-pad navigation with row Play Arrow (▶) for inline preview and OK/Maximize (⛶) promotion to fullscreen playback',
        'Consolidated duplicate IPTV sync overlays into a single non-blocking header indicator and guaranteed sync state cleanup in finally blocks',
        'Resolved Fire TV D-pad Left/Right focus trap inside the Playback Error dialog across Retry, More Sources, and External Player controls',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.4',
      title: 'Services Rail Official Logos & Genres TV Filtering',
      changes: [
        'Replaced monogram placeholders and region text subtitles on Home Services cards with real official brand logos across all 23 streaming platforms',
        'Added automatic US watch_region fallback when regional TMDB provider discovery returns zero items and mapped movie genres to TV Show equivalents',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.3',
      title: 'Unified Parallel Stream Aggregator & Multi-Provider Resolution Fix',
      changes: [
        'Unified movie and episode stream discovery through one concurrent aggregator querying Debrid (Real-Debrid, TorBox, AllDebrid, Premiumize), Stremio addons, CloudStream repos, Torrent indexers (APIBay, Knaben, SolidTorrents, Nyaa, TheRARBG, Prowlarr/Jackett), and External addons (Umax, FlixStreams, EasyNews, AIOStreams, StremThru, Nuvio) in parallel with 8s per-provider timeouts',
        'Decoupled stream aggregation from slow IMDb/TMDB metadata scraping, added auto-query + manual Refresh/Retry in the Streams screen, and fixed progressive live UI emissions',
        'Fixed percent-encoded Stremio manifest config URLs, tv/series mediaType normalization, IMDb/TMDB ID prefix matching, Web CORS header handling, and stalled response-body timeouts',
        'Added structured per-provider debug logging ([StreamAggregator] <ProviderName>: <count> streams / <error>) for real-time testing visibility',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.2',
      title: 'Web IPTV hls.js, Standardized Icons & Universal Startup Updater',
      changes: [
        'Standardized full-bleed cyan/blue play-prism app icon, Android adaptive icon safe-zone foreground, 320x180 Android TV launcher banner, Web PWA icons, and Windows icon',
        'Promoted Addons directly onto the main navigation menu (opening FloxAddonsManagerPane) and removed YouTube and Downloads entries from main navigation',
        'Added automatic startup update check & banner/dialog across Android TV, Android, Web (service-worker purge + hard reload), and Windows/Desktop',
        'Integrated hls.js v1.7.4 in web/index.html (with Safari native fallback, worker recovery, abrEwmaDefaultEstimate tuning, and clean teardown) and CORS/mixed-content diagnostics',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.1',
      title: 'Main Navigation Cleanup & Top-Level Addons Manager',
      changes: [
        'Removed YouTube and Downloads tabs from the main sidebar navigation to streamline Fire TV and Web browsing',
        'Promoted the Debrify-style Addons Manager to a dedicated top-level navigation menu tab right above Settings',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.1.0',
      title: '23-Service Streaming Hub & TMDB Watch Provider Discovery',
      changes: [
        'Added horizontal Services rail placed directly above Genres on Home and Discover featuring 23 global, free/FAST, and Indian streaming services (Netflix, Prime Video, JioHotstar, Disney+, Apple TV+, Max, Hulu, Paramount+, MGM+, Tubi, MUBI, SonyLIV, ZEE5, Peacock, Pluto TV, The Roku Channel, Plex, Lionsgate Play, Amazon MX Player, Starz, Sun NXT, Aha, and Hoichoi)',
        'Wired dynamic TMDB Watch Provider logos with persistent local caching, dark rounded D-pad focus cards, and offline brand badges',
        'Added dedicated Service Catalog screen with Movies and TV Shows tabs, paginated TMDB discovery, and one-click Details stream resolution',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.0.9',
      title: 'IPTV Play Channel Confirmation, MediaCodec Buffering & List Virtualization',
      changes: [
        'Added dedicated Play Channel confirmation button for IPTV, decoupling D-pad/mouse row focus from immediate stream opens with _isStartingPlayback guard',
        'Tuned MediaCodec hardware decoding (mediacodec,mediacodec-copy), framedrop=vo, 64MiB live buffer, 8s readahead, auto-reconnect flags, and persistent Player reuse across channel switches',
        'Virtualized IPTV channel lists with fixed 64.0 itemExtent, 400.0 cacheExtent, RepaintBoundary, 50ms throttled focus updates scoped to rows, and 96x96 ResizeImage channel logos',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.0.8',
      title: 'Fire TV Feature Parity, Startup OTA Update Dialog & Cleartext HTTP',
      changes: [
        'Added automatic cold-launch OTA Update Available dialog with D-pad focus, changelog highlights, and one-click APK install on Fire TV',
        'Verified Android TV cleartext HTTP traffic, network permissions, and full header relay (User-Agent, X-Emby-Token, Authorization) across Media3',
        'Synced all v1.0.7 unified stream aggregator, Emby/Jellyfin/IPTV VOD resolution, and diagnostic fixes to Fire TV APK',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.0.7',
      title: 'Real Multi-Source Stream Aggregator & Zero-Dummy Diagnostics',
      changes: [
        'Removed dummy OmiaTV Direct CDN fallback stream in favor of live diagnostic stream status banner',
        'Unified SharedPreferences reload between Addons/Connections and stream resolver without requiring app restart',
        'Wired live RD/TB/AD Debrid scrapers with mandatory TMDB-to-IMDb resolution and skipped non-stream addons to eliminate HTTP 400',
        'Added title search for Emby/Jellyfin and cached IPTV VOD/Series matches under Emby / Media',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.0.6',
      title: 'Unified Web & Fire TV Version Sync, Changelog & Zero-Cache Delivery',
      changes: [
        'Dynamic runtime version sync across both Fire TV App and OmiaTV Web via PackageInfo.fromPlatform() and cache-busted /version.json',
        'Shared cumulative changelog dialog and Settings > About viewer rendered from one single registry',
        'Added Cloudflare Pages web/_headers with no-cache rules for /index.html, /flutter_bootstrap.js, and /version.json',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.0.3',
      title: 'Unified Multi-Source Streams Window & Full Connection Aggregator',
      changes: [
        'Unified Streams window pulling all Connections (RD, TB, AD, Emby, Jellyfin, Silo, WebDAV) and all active ON Addons (Stremio, CloudStream, Torrent, External) in parallel',
        'Automatic TMDB-to-IMDb (tt...) lookup with 8s per-provider timeouts and live progressive stream rendering',
        'Multi-Debrid infoHash & cloud library resolution across Real-Debrid, TorBox, and AllDebrid',
        'Source filter chips (All, RD, TB, AD, Emby / Media, Stremio, CloudStream, Torrent / External) with resolution, HDR/DV/Atmos badges & file sizes',
        'About section dynamically displaying OmiaTV v1.0.3 (Build 4) and prominent latest update notes',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.0.2',
      title: 'Debrify Addons Manager & Auto-Fetched Community Catalogs',
      changes: [
        'Debrify-style Addons Manager (Settings > Addons) with Stremio / CloudStream / Torrent / External dropdowns',
        'Auto-fetched & locally cached community catalogs with one-click Install, purple ON/OFF pills, and batch Install All (N)',
        'Automatic Real-Debrid & TorBox token attachment on compatible Debrid addons and parallel STREAMS querying',
        'Metadata provider selector card (Cinemeta Recommended, TMDB, MDBList) & JSON addon backup/restore',
        'Full cumulative release changelog inside Settings > About',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.0.1',
      title: 'Live Installed Version Binding & Debug-Key Preservation',
      changes: [
        'Dynamic package_info_plus version binding in Settings About & OTA updater placeholders',
        'Debug-key APK signing consistency preserving local sources and addons across sideloads',
      ],
    ),
    FloxChangelogRelease(
      version: 'v1.0.0',
      title: 'OmiaTV Sports Hub, Serialized Media Engine & OTA Updater',
      changes: [
        'OmiaTV Sports Hub with 2-Column Match Center and live stream verification',
        'Serialized OmiaTV playback with instant fullscreen & Up/Down channel zapping',
        'Auto-attached IPTV subtitles, AI Live Captions hook, and in-app OTA updater card',
      ],
    ),
    FloxChangelogRelease(
      version: 'v0.3.0',
      title: 'Control D DNS / DoH & Fire TV D-Pad Focus Architecture',
      changes: [
        'Custom Control D DNS / DNS-over-HTTPS (DoH) stream & playlist routing',
        'Configurable custom stream User-Agent & HTTP header forwarding',
        'Crisp Fire TV D-pad FocusTraversalGroup navigation and Seekr scrubbing controls',
      ],
    ),
    FloxChangelogRelease(
      version: 'v0.2.0',
      title: 'Multi-Source Media Hub & EPG Guide Grid',
      changes: [
        'Multi-source media hub integration (Real-Debrid, TorBox, Emby, Jellyfin, Silo, WebDAV)',
        'Full Live TV EPG guide grid with UP NEXT previews and category slide-over drawer',
      ],
    ),
    FloxChangelogRelease(
      version: 'v0.1.0',
      title: 'OmiaTV Foundation',
      changes: [
        'Initial OmiaTV foundation and dark glassmorphic Fire TV layout',
        'Core IPTV M3U playlist & Xtream Codes login ingestion',
      ],
    ),
  ];
}

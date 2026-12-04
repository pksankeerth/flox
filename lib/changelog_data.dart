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
      version: 'v1.0.3',
      title: 'Unified Multi-Source Streams Window & Full Connection Aggregator',
      changes: [
        'Unified Streams window pulling all Connections (RD, TB, AD, Emby, Jellyfin, Silo, WebDAV) and all active ON Addons (Stremio, CloudStream, Torrent, External) in parallel',
        'Automatic TMDB-to-IMDb (tt...) lookup with 8s per-provider timeouts and live progressive stream rendering',
        'Multi-Debrid infoHash & cloud library resolution across Real-Debrid, TorBox, and AllDebrid',
        'Source filter chips (All, RD, TB, AD, Emby / Media, Stremio, CloudStream, Torrent / External) with resolution, HDR/DV/Atmos badges & file sizes',
        'About section dynamically displaying FLOX v1.0.3 (Build 4) and prominent latest update notes',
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
      title: 'FLOX Sports Hub, Serialized Media Engine & OTA Updater',
      changes: [
        'FLOX Sports Hub with 2-Column Match Center and live stream verification',
        'Serialized media_kit playback with instant fullscreen & Up/Down channel zapping',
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
      title: 'FLOX TV Foundation',
      changes: [
        'Initial FLOX TV foundation and dark glassmorphic Fire TV layout',
        'Core IPTV M3U playlist & Xtream Codes login ingestion',
      ],
    ),
  ];
}

import 'package:flox/services/sports_channel_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SportsChannelMatcher.normalize', () {
    test('strips leading region prefixes, quality/codec/fps tags, and punctuation', () {
      expect(SportsChannelMatcher.normalize('US: WMAQ Chicago 4K HEVC 60fps'), 'wmaq chicago');
      expect(SportsChannelMatcher.normalize('NBC 5 (WMAQ)'), 'nbc 5 wmaq');
      expect(SportsChannelMatcher.normalize('US | NBC 5 (WMAQ) FHD RAW'), 'nbc 5 wmaq');
      expect(SportsChannelMatcher.normalize('US | NBC Sports FHD RAW VIP'), 'nbc sports');
      expect(SportsChannelMatcher.normalize('UK: Sky Sp Main Event H.265 50fps'), 'sky sp main event');
      expect(SportsChannelMatcher.normalize('[US] (EN) ESPN+ Backup UHD'), 'espn plus');
      expect(SportsChannelMatcher.normalize('IN: Star Sports 1 HD 1080p'), 'star sports 1');
      expect(SportsChannelMatcher.normalize('CA - TSN 4 H.264 SD'), 'tsn 4');
      expect(SportsChannelMatcher.normalize('(UK) TNT Sports 1 [RAW]'), 'tnt sports 1');
    });

    test('preserves USA Network without eating USA', () {
      expect(SportsChannelMatcher.normalize('USA Network HD'), 'usa network');
    });
  });

  group('SportsChannelMatcher.containsTokenPhrase', () {
    test('enforces exact word boundaries to avoid false positives', () {
      expect(SportsChannelMatcher.containsTokenPhrase('special news', 'sp'), isFalse);
      expect(SportsChannelMatcher.containsTokenPhrase('sausage tv', 'usa'), isFalse);
      expect(SportsChannelMatcher.containsTokenPhrase('foxy cinema', 'fox'), isFalse);
      expect(SportsChannelMatcher.containsTokenPhrase('whisky club', 'sky'), isFalse);
      expect(SportsChannelMatcher.containsTokenPhrase('sky sp 1', 'sky sp'), isTrue);
      expect(SportsChannelMatcher.containsTokenPhrase('fox sports 1', 'fox'), isTrue);
      expect(SportsChannelMatcher.containsTokenPhrase('wmaq chicago', 'wmaq'), isTrue);
    });
  });

  group('SportsChannelMatcher.expandBroadcasterAliases', () {
    test('expands US local call signs and global equivalents', () {
      final nbc = SportsChannelMatcher.expandBroadcasterAliases('NBC');
      expect(
        nbc,
        containsAll(['nbc', 'wmaq', 'kxas', 'wnbc', 'knbc', 'wbts', 'wrc', 'peacock']),
      );

      final cbs = SportsChannelMatcher.expandBroadcasterAliases('CBS');
      expect(
        cbs,
        containsAll(['cbs', 'wcbs', 'kcbs', 'wbbm', 'ktvt', 'wbz', 'wusa', 'paramount', 'paramount plus']),
      );

      final abc = SportsChannelMatcher.expandBroadcasterAliases('ABC');
      expect(
        abc,
        containsAll(['abc', 'wabc', 'kabc', 'wls', 'wfaa', 'wcvb', 'wjla', 'espn']),
      );

      final fox = SportsChannelMatcher.expandBroadcasterAliases('FOX');
      expect(
        fox,
        containsAll(['fox', 'wnyw', 'kttv', 'wfld', 'kdfw', 'wfxp', 'wttg', 'fs1', 'fs2']),
      );

      final espnTntPrime =
          SportsChannelMatcher.expandBroadcasterAliases('espn / tnt / prime');
      expect(
        espnTntPrime,
        containsAll(['espn', 'espn2', 'tnt', 'tbs', 'trutv', 'nfl network', 'nba tv', 'prime video', 'tnf']),
      );

      final ukGlobal =
          SportsChannelMatcher.expandBroadcasterAliases('uk / global sports');
      expect(
        ukGlobal,
        containsAll(['sky sports', 'sky sp', 'sspl', 'tnt sports', 'bt sport', 'supersport', 'willow', 'star sports', 'dazn', 'bein', 'tnt']),
      );

      final sky = SportsChannelMatcher.expandBroadcasterAliases('Sky Sports');
      expect(sky, containsAll(['sky sports', 'sky sp', 'sspl', 'sky sport']));

      final tnt = SportsChannelMatcher.expandBroadcasterAliases('TNT Sports');
      expect(tnt, containsAll(['tnt sports', 'bt sport', 'tnt sp']));
    });

    test('canonicalBroadcasterKey resolves call signs and network variants', () {
      expect(SportsChannelMatcher.canonicalBroadcasterKey('NBC 5 (WMAQ)'), 'nbc');
      expect(SportsChannelMatcher.canonicalBroadcasterKey('CBS Sports'), 'cbs');
      expect(SportsChannelMatcher.canonicalBroadcasterKey('FS1'), 'fox');
      expect(SportsChannelMatcher.canonicalBroadcasterKey('BT Sport 1'), 'tnt sports');
      expect(SportsChannelMatcher.canonicalBroadcasterKey('WABC'), 'abc');
    });
  });

  group('SportsChannelMatcher.isPrioritySportsGroup', () {
    test('includes US Local, USA, Entertainment, Sports, PPV, and Live Events', () {
      for (final grp in [
        'US Local',
        'USA',
        'Entertainment',
        'Sports',
        'PPV',
        'Live Events',
      ]) {
        expect(
          SportsChannelMatcher.isPrioritySportsGroup(
            SportsChannelMatcher.normalize(grp),
          ),
          isTrue,
          reason: 'Expected "$grp" to be treated as a priority live group',
        );
      }
    });
  });

  group('matchAndRankSportsChannels', () {
    test('ranks exact event/EPG -> priority broadcaster -> quality and deduplicates per provider', () {
      final ranked = matchAndRankSportsChannels({
        'homeTeam': 'New York Knicks',
        'awayTeam': 'San Antonio Spurs',
        'league': 'NBA',
        'directChannelId': '',
        'primaryNetworks': ['NBC', 'ESPN'],
        'fallbackNetworks': <String>[],
        'leagueAliases': ['nba'],
        'countryCodes': ['US'],
        'maxResults': 20,
        'candidates': [
          // Should be excluded (VOD)
          {
            'id': 'vod_1',
            'name': 'Spurs vs Knicks 4K',
            'group': 'VOD Movies',
            'sourceName': 'PrimeReserve',
            'streamUrl': 'http://example.com/vod1.mp4',
            'epgTitle': '',
            'epgDesc': '',
          },
          // Should be excluded (news false positive)
          {
            'id': 'news_1',
            'name': 'US: NBC News 4K',
            'group': 'US News',
            'sourceName': 'PrimeReserve',
            'streamUrl': 'http://example.com/news1.m3u8',
            'epgTitle': 'Evening News',
            'epgDesc': '',
          },
          // Tier 2 HD local call sign
          {
            'id': 'loc_hd',
            'name': 'US: WMAQ Chicago HD',
            'group': 'US Local',
            'sourceName': 'PrimeReserve',
            'streamUrl': 'http://example.com/loc_hd.m3u8',
            'epgTitle': 'No Information',
            'epgDesc': '',
          },
          // Tier 2 4K local call sign (same provider -> ranks above HD)
          {
            'id': 'loc_4k',
            'name': 'US: WMAQ Chicago 4K',
            'group': 'US Local',
            'sourceName': 'PrimeReserve',
            'streamUrl': 'http://example.com/loc_4k.m3u8',
            'epgTitle': 'No Information',
            'epgDesc': '',
          },
          // Duplicate Tier 2 4K local call sign from SAME provider (should dedupe)
          {
            'id': 'loc_4k_dup',
            'name': 'US | WMAQ Chicago UHD Backup',
            'group': 'US Local',
            'sourceName': 'PrimeReserve',
            'streamUrl': 'http://example.com/loc_4k_dup.m3u8',
            'epgTitle': 'No Information',
            'epgDesc': '',
          },
          // Separate provider feed (must remain visible)
          {
            'id': 'loc_4k_other',
            'name': 'US: WMAQ Chicago 4K',
            'group': 'US Local',
            'sourceName': 'BackupReserve',
            'streamUrl': 'http://example.com/loc_4k_other.m3u8',
            'epgTitle': 'No Information',
            'epgDesc': '',
          },
          // Tier 1 exact event in active EPG
          {
            'id': 'epg_exact',
            'name': 'US: Sports Feed 7 FHD',
            'group': 'Live Events',
            'sourceName': 'PrimeReserve',
            'streamUrl': 'http://example.com/epg_exact.m3u8',
            'epgTitle': 'San Antonio Spurs at New York Knicks',
            'epgDesc': 'Live NBA coverage',
          },
          // Tier 3 broadcaster outside priority group
          {
            'id': 'other_net',
            'name': 'US: Peacock FHD',
            'group': 'Streaming',
            'sourceName': 'PrimeReserve',
            'streamUrl': 'http://example.com/peacock.m3u8',
            'epgTitle': '',
            'epgDesc': '',
          },
        ],
      });

      final ids = ranked.map((m) => m['id']).toList();
      expect(ids, isNot(contains('vod_1')));
      expect(ids, isNot(contains('news_1')));
      expect(ids, isNot(contains('loc_4k_dup')));
      expect(ids.first, 'epg_exact');
      expect(ids.indexOf('loc_4k'), lessThan(ids.indexOf('loc_hd')));
      expect(ids, contains('loc_4k_other'));
      expect(ids.last, 'other_net');
    });

    test('pins saved Verified Match at #1 ahead of EPG and priority backups', () {
      final ranked = matchAndRankSportsChannels({
        'homeTeam': 'New York Knicks',
        'awayTeam': 'San Antonio Spurs',
        'league': 'NBA',
        'directChannelId': '',
        'primaryNetworks': ['NBC'],
        'fallbackNetworks': <String>[],
        'leagueAliases': ['nba'],
        'countryCodes': ['US'],
        'verifiedMatches': {
          'nbc': {
            'channelId': 'saved_nbc_5',
            'providerName': 'PrimeReserve',
            'channelTitle': 'NBC 5 (WMAQ)',
            'savedAt': 1735170000000,
          },
        },
        'maxResults': 20,
        'candidates': [
          {
            'id': 'epg_exact',
            'name': 'US: Sports Feed 7 4K',
            'group': 'Live Events',
            'sourceName': 'BackupReserve',
            'streamUrl': 'http://example.com/epg_exact.m3u8',
            'epgTitle': 'San Antonio Spurs at New York Knicks',
            'epgDesc': 'Live NBA coverage',
          },
          {
            'id': 'ent_backup',
            'name': 'US: WBTS Boston HD',
            'group': 'Entertainment',
            'sourceName': 'BackupReserve',
            'streamUrl': 'http://example.com/wbts.m3u8',
            'epgTitle': 'No Information',
            'epgDesc': '',
          },
          {
            'id': 'usa_backup',
            'name': 'US: WRC DC FHD',
            'group': 'USA',
            'sourceName': 'BackupReserve',
            'streamUrl': 'http://example.com/wrc.m3u8',
            'epgTitle': 'No Information',
            'epgDesc': '',
          },
          {
            'id': 'saved_nbc_5',
            'name': 'NBC 5 (WMAQ)',
            'group': 'US Local',
            'sourceName': 'PrimeReserve',
            'streamUrl': 'http://example.com/wmaq5.m3u8',
            'epgTitle': 'No Information',
            'epgDesc': '',
          },
        ],
      });

      expect(ranked.first['id'], 'saved_nbc_5');
      expect(ranked.first['isVerifiedMatch'], isTrue);
      expect(ranked.first['badgeTag'], 'Verified');
      expect(ranked.first['matchedBroadcasterKey'], 'nbc');
      // Backup feeds follow in order: EPG exact -> USA FHD -> Entertainment HD
      expect(ranked[1]['id'], 'epg_exact');
      expect(ranked[2]['id'], 'usa_backup');
      expect(ranked[3]['id'], 'ent_backup');
    });
  });
}

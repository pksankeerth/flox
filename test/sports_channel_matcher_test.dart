import 'package:flox/services/sports_channel_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SportsChannelMatcher.normalize', () {
    test('strips leading region prefixes, quality/codec/fps tags, and punctuation', () {
      expect(SportsChannelMatcher.normalize('US: WMAQ Chicago 4K HEVC 60fps'), 'wmaq chicago');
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
      expect(nbc, containsAll(['nbc', 'wmaq', 'kxas', 'wnbc', 'knbc', 'peacock']));

      final cbs = SportsChannelMatcher.expandBroadcasterAliases('CBS');
      expect(cbs, containsAll(['cbs', 'wcbs', 'kcbs', 'wbbm', 'paramount plus']));

      final abc = SportsChannelMatcher.expandBroadcasterAliases('ABC');
      expect(abc, containsAll(['abc', 'wabc', 'kabc', 'wls', 'espn plus']));

      final fox = SportsChannelMatcher.expandBroadcasterAliases('FOX');
      expect(fox, containsAll(['fox', 'wnyw', 'kttv', 'wfld', 'fs1', 'fs2']));

      final sky = SportsChannelMatcher.expandBroadcasterAliases('Sky Sports');
      expect(sky, containsAll(['sky sports', 'sky sp', 'sspl', 'sky sport']));

      final tnt = SportsChannelMatcher.expandBroadcasterAliases('TNT Sports');
      expect(tnt, containsAll(['tnt sports', 'bt sport', 'tnt sp']));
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
            'group': 'Entertainment',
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
  });
}

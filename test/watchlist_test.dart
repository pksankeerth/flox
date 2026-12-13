import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flox/profile_storage.dart';
import 'package:flox/services/watchlist_repository.dart';
import 'package:flox/watchlist_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Wave 12 Watchlist Repository', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await FloxWatchlistRepository.instance.clearAll(notify: false);
    });

    test('filters by All / Movies / TV Shows and sorts by Recent / Title / Year',
        () async {
      final repo = FloxWatchlistRepository.instance;
      await repo.addItem(
        FloxWatchlistItem(
          tmdbId: '550',
          mediaType: 'movie',
          title: 'Fight Club',
          posterPath: '/pB8BM7pdSp6B6Ih7QZ4DrQ3PmJK.jpg',
          releaseYear: '1999',
          addedAt: DateTime.utc(2026, 1, 1, 10),
        ),
        persistBackup: false,
        syncCloud: false,
      );
      await repo.addItem(
        FloxWatchlistItem(
          tmdbId: '1396',
          mediaType: 'series',
          title: 'Breaking Bad',
          posterPath: '/ggFHVNu6YYI5L9pCfOacjizRGt.jpg',
          releaseYear: '2008',
          addedAt: DateTime.utc(2026, 1, 3, 10),
        ),
        persistBackup: false,
        syncCloud: false,
      );
      await repo.addItem(
        FloxWatchlistItem(
          tmdbId: '27205',
          mediaType: 'movie',
          title: 'Inception',
          posterPath: '/9gk7adHYeDvHkCSEqAvQNLV5Uge.jpg',
          releaseYear: '2010',
          addedAt: DateTime.utc(2026, 1, 2, 10),
        ),
        persistBackup: false,
        syncCloud: false,
      );

      expect(repo.totalCount, 3);
      expect(repo.moviesCount, 2);
      expect(repo.tvShowsCount, 1);

      // Recently Added (default)
      final recent = repo.queryItems();
      expect(recent.map((e) => e.title).toList(),
          ['Breaking Bad', 'Inception', 'Fight Club']);

      // Title (A-Z)
      final alpha = repo.queryItems(sort: WatchlistSortMode.titleAsc);
      expect(alpha.map((e) => e.title).toList(),
          ['Breaking Bad', 'Fight Club', 'Inception']);

      // Release Year (descending)
      final byYear = repo.queryItems(sort: WatchlistSortMode.releaseYear);
      expect(byYear.map((e) => e.title).toList(),
          ['Inception', 'Breaking Bad', 'Fight Club']);

      // Filter Movies
      final movies = repo.queryItems(filter: WatchlistMediaFilter.movies);
      expect(movies.length, 2);
      expect(movies.every((e) => !e.isSeries), isTrue);

      // Filter TV Shows
      final tv = repo.queryItems(filter: WatchlistMediaFilter.tvShows);
      expect(tv.length, 1);
      expect(tv.first.title, 'Breaking Bad');
    });

    test('deduplicates by tmdbId + mediaType on merge and persists across load',
        () async {
      final repo = FloxWatchlistRepository.instance;
      await repo.addItem(
        FloxWatchlistItem(
          tmdbId: '100',
          mediaType: 'movie',
          title: 'Lock, Stock',
          posterPath: '',
          releaseYear: '1998',
          addedAt: DateTime.utc(2026, 2, 1),
        ),
        persistBackup: false,
        syncCloud: false,
      );

      await repo.mergeFromJsonList([
        {
          'tmdbId': '100',
          'mediaType': 'movie',
          'title': 'Lock, Stock',
          'posterPath': '/poster.jpg',
          'releaseYear': '1998',
          'addedAt': '2026-02-02T00:00:00.000Z',
        },
        {
          'tmdbId': '100',
          'mediaType': 'tv',
          'title': 'Same ID Series',
          'posterPath': '/tv.jpg',
          'releaseYear': '2020',
          'addedAt': '2026-02-03T00:00:00.000Z',
        },
      ]);

      expect(repo.totalCount, 2);
      final movie = repo.items.firstWhere((e) => !e.isSeries);
      expect(movie.posterPath, '/poster.jpg');

      // Reload from SharedPreferences
      await repo.load();
      expect(repo.totalCount, 2);

      // Backup snapshot round-trip
      final snapshot = FloxProfileStorage.buildConnectionsBackupSnapshot();
      expect(snapshot['_watchlist'], isA<List>());
      expect((snapshot['_watchlist'] as List).length, 2);
    });
  });

  group('Wave 12 Watchlist Screen Widget', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await FloxWatchlistRepository.instance.clearAll(notify: false);
    });

    testWidgets('supports filtering, sorting, remove + undo, and empty guard',
        (tester) async {
      final repo = FloxWatchlistRepository.instance;
      await repo.addItem(
        FloxWatchlistItem(
          tmdbId: '550',
          mediaType: 'movie',
          title: 'Fight Club',
          posterPath: '',
          releaseYear: '1999',
          addedAt: DateTime.utc(2026, 1, 1),
        ),
        persistBackup: false,
        syncCloud: false,
      );
      await repo.addItem(
        FloxWatchlistItem(
          tmdbId: '1396',
          mediaType: 'series',
          title: 'Breaking Bad',
          posterPath: '',
          releaseYear: '2008',
          addedAt: DateTime.utc(2026, 1, 2),
        ),
        persistBackup: false,
        syncCloud: false,
      );

      bool wentHome = false;
      await tester.pumpWidget(
        MaterialApp(
          home: FloxWatchlistScreen(
            onBackToHome: () => wentHome = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('All (2)'), findsOneWidget);
      expect(find.text('Movies (1)'), findsOneWidget);
      expect(find.text('TV Shows (1)'), findsOneWidget);
      expect(find.text('Sort: Recently Added'), findsOneWidget);

      // Cycle sort toggle
      await tester.tap(find.text('Sort: Recently Added'));
      await tester.pumpAndSettle();
      expect(find.text('Sort: Title (A–Z)'), findsOneWidget);

      // Filter to Movies (1)
      await tester.tap(find.text('Movies (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Fight Club'), findsOneWidget);
      expect(find.text('Breaking Bad'), findsNothing);

      // Long-press Fight Club poster to remove
      await tester.longPress(find.text('Fight Club'));
      await tester.pumpAndSettle();

      expect(repo.moviesCount, 0);
      expect(find.text('Removed "Fight Club" from Watchlist'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
      expect(find.text('Back to Home'), findsOneWidget);

      // Tap Undo to restore
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(repo.moviesCount, 1);
      expect(find.text('Fight Club'), findsOneWidget);

      // Remove again and test Back to Home button
      await tester.longPress(find.text('Fight Club'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(wentHome, isTrue);
    });
  });
}

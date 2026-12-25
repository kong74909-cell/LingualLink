import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/core/widgets/widgets.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/learn/speech.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:lingual_link/features/location/locator.dart';
import 'package:lingual_link/features/places/places.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'course_test.dart' show key;
import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'location_fakes.dart';
import 'match_test.dart' show TestMatch;
import 'places_fakes.dart';

void main() {
  late FakeLocator phone;
  late FakePlaces places;

  // The real font: the test one is far wider than any phone's.
  setUpAll(() {
    final font = File('assets/Inter.ttf').readAsBytesSync();
    return (FontLoader(
      'Inter',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  setUp(() {
    phone = FakeLocator();
    places = FakePlaces();
  });

  /// Opens the page from its card on Home.
  Future<void> open(WidgetTester t, {Size size = const Size(390, 870)}) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<LearnRepository>.value(
            value: FakeLearnRepository(),
          ),
          RepositoryProvider<MatchRepository>.value(value: TestMatch()),
          RepositoryProvider<Speech>.value(value: FakeSpeech()),
          RepositoryProvider<PlacesRepository>.value(value: places),
          RepositoryProvider<Locator>.value(value: phone),
          RepositoryProvider<TileProvider>.value(value: NoTiles()),
        ],
        child: LinguaLinkApp(
          auth: FakeAuthRepository(signedInAs: 'user-1'),
          profiles: FakeProfileRepository(profile: completedProfile()),
          theme: ThemeCubit(),
          language: LanguageCubit(),
        ),
      ),
    );
    await settle(t);
    await t.scrollUntilVisible(
      key('home-places'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tapAndSettle(t, key('home-places'));
  }

  List<String> listed(WidgetTester t) => [
    for (final tile in t.widgetList<ListTile>(find.byType(ListTile)))
      if (tile.key case ValueKey(value: final String id)) id,
  ];

  testWidgets(
    'nothing is asked before the member wants it, then the best kinds '
    'come first',
    (t) async {
      await open(t);
      expect(find.textContaining('stays on this phone'), findsOneWidget);
      expect(phone.asked, 0);
      expect(places.asked, isEmpty);

      await tapAndSettle(t, find.text('Use my location'));
      expect(phone.asked, 1);
      expect(listed(t), ['place-n1', 'place-n3', 'place-w2']);
      expect(find.text('100 m'), findsOneWidget);
      expect(find.text('11 km'), findsOneWidget);
      // The café is the nearest of all, even under the library.
      expect(
        find.descendant(of: key('place-w2'), matching: find.text('Nearest')),
        findsOneWidget,
      );
      expect(find.text('Nearest'), findsOneWidget);
      expect(find.text('Kuala Lumpur Library'), findsOneWidget);
      // Only the library is known to have Wi-Fi.
      expect(
        find.descendant(
          of: key('place-n1'),
          matching: find.byIcon(Icons.wifi_rounded),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.wifi_rounded), findsOneWidget);
      expect(find.bySemanticsLabel('You are here'), findsOneWidget);
      expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
      await tapAndSettle(t, find.text('© OpenStreetMap contributors'));
      expect(phone.pages.single.host, 'www.openstreetmap.org');

      // Only one kind, on the map too.
      expect(find.text('See all'), findsNothing);
      await tapAndSettle(t, find.widgetWithText(SelectChip, 'Libraries'));
      expect(listed(t), ['place-n1']);
      expect(key('pin-n1'), findsOneWidget);
      expect(key('pin-w2'), findsNothing);
      expect(find.text('Nearest'), findsOneWidget);
      await tapAndSettle(t, find.text('All'));
      expect(listed(t), hasLength(3));
    },
  );

  testWidgets('many cafés stand behind "See all"', (t) async {
    phone.granted = true;
    places.places = [
      for (var i = 0; i < 9; i++)
        Place(
          id: 'c$i',
          kind: PlaceKind.cafe,
          name: 'Cafe $i',
          at: LatLng(3.1412 + i / 1000, 101.6865),
        ),
      library,
    ];
    await open(t);
    expect(listed(t), ['place-n1', 'place-c0', 'place-c1', 'place-c2']);
    // The map shows more than the list.
    expect(key('pin-c5'), findsOneWidget);

    await t.scrollUntilVisible(
      key('all-cafe'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tapAndSettle(t, key('all-cafe'));
    expect(listed(t), hasLength(9));
    expect(key('pin-n1'), findsNothing);
    // From the top, where the member can go back to every kind.
    await tapAndSettle(t, find.widgetWithText(SelectChip, 'All').hitTestable());
    expect(listed(t), hasLength(4));
  });

  testWidgets('a place shows its details and opens in the map app', (t) async {
    phone.granted = true;
    await open(t);
    // Allowed before: no need to ask again.
    expect(find.text('Use my location'), findsNothing);
    await tapAndSettle(t, key('place-n1'));
    expect(find.text('Perpustakaan Kuala Lumpur'), findsOneWidget);
    expect(find.text('1 Jalan Raja, Kuala Lumpur'), findsOneWidget);
    expect(
      find.text('Mon-Sat 09:00-17:00\nSun,Public holidays closed'),
      findsOneWidget,
    );
    expect(find.text('Has Wi-Fi'), findsOneWidget);
    await tapAndSettle(t, find.text('Get directions'));
    expect(phone.opened, [(library.at, 'Kuala Lumpur Library')]);
    expect(find.byType(SnackBar), findsNothing);

    // Back goes to the list, not out of the page.
    await t.binding.handlePopRoute();
    await settle(t);
    expect(listed(t), hasLength(3));

    // A pin on the map does the same as its row.
    await tapAndSettle(t, key('pin-w2'));
    expect(find.text('Kopi (Lama)'), findsOneWidget);
    expect(find.text('Has Wi-Fi'), findsNothing);
    phone.hasMapApp = false;
    await tapAndSettle(t, find.text('Get directions'));
    expect(find.text('No app on this phone can open the map.'), findsOneWidget);
    await tapAndSettle(t, find.byTooltip('Close'));
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Ready to talk today?'), findsOneWidget);
  });

  testWidgets('without permission a town can be chosen', (t) async {
    phone.problem = LocationProblem.refused;
    await open(t);
    await tapAndSettle(t, find.text('Use my location'));
    expect(find.textContaining('may not use your location'), findsOneWidget);
    expect(find.text('Open settings'), findsNothing);
    expect(places.asked, isEmpty);

    // Said no for good: only the phone's settings help.
    phone.problem = LocationProblem.blocked;
    await tapAndSettle(t, find.text('Use my location'));
    await tapAndSettle(t, find.text('Open settings'));
    expect(phone.settings, [LocationProblem.blocked]);

    await tapAndSettle(t, find.text('Choose a town'));
    await t.scrollUntilVisible(
      key('town-Sibu'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tapAndSettle(t, key('town-Sibu'));
    expect(places.asked, [towns.last.at]);
    expect(find.textContaining('from the centre of Sibu'), findsOneWidget);
    expect(find.bySemanticsLabel('You are here'), findsNothing);
    expect(listed(t), ['place-n4']);

    // Trying again from here keeps the list and explains what is wrong.
    phone.problem = LocationProblem.off;
    await tapAndSettle(t, find.byTooltip('Use my location'));
    expect(find.textContaining('turned off on this phone'), findsOneWidget);
    expect(find.textContaining('from the centre of Sibu'), findsOneWidget);
    await tapAndSettle(t, find.text('Open settings'));
    expect(phone.settings.last, LocationProblem.off);
    phone.problem = null;
    await tapAndSettle(t, find.byTooltip('Use my location'));
    expect(places.asked.last, here);
    expect(find.textContaining('from you'), findsOneWidget);
    expect(listed(t), hasLength(3));
  });

  testWidgets('an area without places says so', (t) async {
    phone.granted = true;
    places.places = const [];
    await open(t);
    expect(find.textContaining('No places near here'), findsOneWidget);
    expect(find.text('Libraries'), findsNothing);
  });

  for (final (size, scale) in [
    (const Size(320, 568), 1.5),
    (const Size(844, 390), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('everything fits at $size with text × $scale', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      phone.problem = LocationProblem.blocked;
      await open(t, size: size);
      await tapAndSettle(t, find.text('Use my location'));
      phone.problem = null;
      await tapAndSettle(t, find.text('Use my location'));
      expect(find.widgetWithText(SelectChip, 'Libraries'), findsOneWidget);
      await tapAndSettle(t, key('pin-n1'));
      await tapAndSettle(t, find.text('Get directions'));
      expect(phone.opened, hasLength(1));
      expect(t.takeException(), isNull);
    });
  }

  group('PlacesCubit', () {
    test('an answer that comes too late is dropped', () async {
      final cubit = PlacesCubit(places, phone);
      phone.wait = Completer();
      final slow = cubit.useLocation();
      expect(cubit.state.locating, isTrue);
      await cubit.lookAround(towns.first);
      phone.wait!.complete();
      await slow;
      expect(cubit.state.town, towns.first);
      expect(cubit.state.busy, isFalse);
      expect(places.asked, [towns.first.at]);
      await cubit.close();
    });

    test('closing the page while it loads is safe', () async {
      final cubit = PlacesCubit(places, phone);
      phone.wait = Completer();
      final slow = cubit.useLocation();
      await cubit.close();
      phone.wait!.complete();
      await slow;
      expect(places.asked, isEmpty);
    });

    test('the location button waits, but the list can still be used', () async {
      final cubit = PlacesCubit(places, phone);
      await cubit.lookAround(
        towns.firstWhere((town) => town.name == 'Kuala Lumpur'),
      );
      phone.wait = Completer();
      final slow = cubit.useLocation();
      cubit.show(PlaceKind.cafe);
      expect(cubit.state.shown, [cafe]);
      expect(cubit.state.locating, isTrue);
      phone.wait!.complete();
      await slow;
      expect((cubit.state.me, cubit.state.kind), (here, PlaceKind.cafe));
      await cubit.close();
    });
  });

  group('the nearest places', () {
    Place at(String id, PlaceKind kind, double lat, double lon) =>
        Place(id: id, kind: kind, name: id, at: LatLng(lat, lon));

    test('are sorted by distance, up to 100 km away', () {
      final found = nearest([
        at('far cafe', PlaceKind.cafe, 3.9, 101.69),
        at('cafe', PlaceKind.cafe, 3.16, 101.69),
        at('Penang', PlaceKind.cafe, 5.41, 100.33),
        at('library', PlaceKind.library, 3.15, 101.69),
        // As far north, but in Borneo.
        at('Miri', PlaceKind.library, 3.14, 113.99),
      ], here);
      expect([for (final p in found) p.id], ['library', 'cafe', 'far cafe']);
    });

    test('stand by kind, and a kind that is far away comes last', () {
      List<PlaceKind> kinds(List<Place> all) => [
        for (final (kind, _) in PlacesState(me: here, all: all).groups) kind,
      ];
      final cafes = [
        at('cafe', PlaceKind.cafe, 3.15, 101.69),
        at('cafe 2', PlaceKind.cafe, 3.2, 101.69),
      ];
      final near = at('library', PlaceKind.library, 3.3, 101.69);
      final far = at('school', PlaceKind.school, 3.9, 101.69);
      expect(kinds([...cafes, near, far]), [
        PlaceKind.library,
        PlaceKind.cafe,
        PlaceKind.school,
      ]);
      final groups = PlacesState(me: here, all: [...cafes, near]).groups;
      expect(groups.last.$2, cafes);
      expect(kinds(const []), isEmpty);
    });

    test('keep a library behind many cafés', () {
      final found = nearest([
        for (var i = 0; i < 60; i++)
          at('cafe $i', PlaceKind.cafe, 3.1412 + i / 10000, 101.6865),
        at('library', PlaceKind.library, 3.25, 101.69),
      ], here);
      expect(found, hasLength(41));
      expect(found[39].id, 'cafe 39');
      expect(found.last.id, 'library');
    });
  });

  group('the list in the app', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final repository = PlacesRepository();

    test('is complete and names its source', () async {
      final file = jsonDecode(
        File(PlacesRepository.file).readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(file['license'], contains('OpenStreetMap contributors'));
      final all = await repository.all();
      expect(all, hasLength((file['places'] as List).length));
      expect(all.length, greaterThan(4000));
      expect({for (final p in all) p.id}, hasLength(all.length));
      expect({for (final p in all) p.kind}, PlaceKind.values.toSet());
      for (final p in all) {
        expect(p.name.trim(), isNotEmpty, reason: p.id);
        expect(p.at.latitude, inInclusiveRange(0.8, 7.5), reason: p.id);
        expect(p.at.longitude, inInclusiveRange(99.5, 119.5), reason: p.id);
      }
      final named = all.firstWhere((p) => p.names.containsKey('zh'));
      expect(named.nameIn(AppLanguage.zh), named.names['zh']);
      expect(named.nameIn(AppLanguage.zh), isNot(named.name));
    });

    test('has places that suit practising', () async {
      final all = await repository.all();
      // What OpenStreetMap files under the same kinds.
      for (final (kind, wrong) in [
        (PlaceKind.library, r'\bSMK\b|hospital|sekolah'),
        (PlaceKind.school, r'\bSMK\b|calligraphy|书法|sekolah'),
        (PlaceKind.community, r'dewan|balai|masjid|church|pejabat'),
        (PlaceKind.cafe, r'tealive|mixue|\bstall\b|food court|kantin'),
      ]) {
        final test = RegExp(wrong, caseSensitive: false);
        expect(
          [
            for (final p in all)
              if (p.kind == kind && test.hasMatch(p.name)) p.name,
          ],
          isEmpty,
          reason: kind.name,
        );
      }
    });

    test('finds the nearest facilities around every town', () async {
      for (final town in towns) {
        final found = await repository.near(town.at);
        final far = [for (final p in found) metresBetween(town.at, p.at)];
        expect(far, [...far]..sort(), reason: town.name);
        expect(far.first, lessThan(5000), reason: town.name);
        expect(
          {for (final p in found) p.kind},
          containsAll([PlaceKind.library, PlaceKind.cafe]),
          reason: town.name,
        );
      }
      // Outside Malaysia.
      expect(await repository.near(const LatLng(51.5, -0.12)), isEmpty);
    });
  });

  test('distances and opening hours are easy to read', () {
    expect(
      [
        for (final m in [
          4.0,
          347.0,
          994.0,
          996.0,
          1240.0,
          9940.0,
          9960.0,
          23400.0,
        ])
          distanceText(m),
      ],
      ['0 m', '350 m', '990 m', '1.0 km', '1.2 km', '9.9 km', '10 km', '23 km'],
    );
    expect(hoursText('24/7'), 'Open 24 hours');
    expect(
      hoursText('Mo-Fr 09:00-17:00;Sa 09:00-13:00; PH off'),
      'Mon-Fri 09:00-17:00\nSat 09:00-13:00\nPublic holidays closed',
    );
    expect(
      hoursText('Sa,Su 10:00-17:00; Sa[1] off'),
      'Sat,Sun 10:00-17:00\nFirst Sat of the month closed',
    );
    // Notes in the hours are left as they are.
    expect(
      hoursText('Fr-Su 10:00-22:00 "Moon festival"'),
      'Fri-Sun 10:00-22:00 "Moon festival"',
    );
  });
}

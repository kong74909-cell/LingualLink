import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/learn/speech.dart';
import 'package:lingual_link/features/location/lingua_map.dart';
import 'package:lingual_link/features/location/locator.dart';
import 'package:lingual_link/features/location/member_location.dart';
import 'package:lingual_link/features/match/match_controller.dart';
import 'package:lingual_link/features/onboarding/data/countries.dart';
import 'package:lingual_link/features/profile/data/profile_repository.dart';
import 'package:lingual_link/features/safety/safety_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'course_test.dart' show key;
import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'location_fakes.dart';
import 'match_test.dart' show TestMatch, offer;
import 'safety_fakes.dart';

void main() {
  late FakeLocator phone;
  late FakeProfileRepository profiles;
  late TestMatch match;

  // The real font: the test one is far wider than any phone's.
  setUpAll(() {
    final font = File('assets/Inter.ttf').readAsBytesSync();
    return (FontLoader(
      'Inter',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  Future<void> open(
    WidgetTester t, {
    MemberLocation? mine,
    Size size = const Size(390, 844),
  }) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    phone = FakeLocator();
    match = TestMatch();
    profiles = FakeProfileRepository(
      profile: completedProfile().withLocation(mine),
    );
    await t.pumpWidget(
      MultiRepositoryProvider(
        key: UniqueKey(),
        providers: [
          RepositoryProvider<LearnRepository>.value(
            value: FakeLearnRepository(),
          ),
          RepositoryProvider<MatchRepository>.value(value: match),
          RepositoryProvider<SafetyRepository>.value(
            value: FakeSafetyRepository(),
          ),
          RepositoryProvider<Speech>.value(value: FakeSpeech()),
          RepositoryProvider<Locator>.value(value: phone),
          RepositoryProvider<TileProvider>.value(value: NoTiles()),
        ],
        child: LinguaLinkApp(
          auth: FakeAuthRepository(signedInAs: 'user-1'),
          profiles: profiles,
          theme: ThemeCubit(),
          language: LanguageCubit(),
        ),
      ),
    );
    await settle(t);
  }

  /// A Quick Match that finds Nao from Japan, who shows [theirs].
  Future<void> findNao(WidgetTester t, {MemberLocation? theirs}) async {
    await tapAndSettle(t, find.text('Quick Match'));
    match.joined.complete(_offer(theirs));
    await settle(t);
  }

  group('Profile', () {
    testWidgets('shows the country, and the city only after the member asks', (
      t,
    ) async {
      await open(t);
      await tapAndSettle(t, key('tab-Profile'));
      expect(find.text('🇲🇾 Malaysia'), findsOneWidget);
      expect(find.textContaining('Partners see your country'), findsOneWidget);
      expect(phone.asked, 0);

      double scrolled(String text) =>
          Scrollable.of(t.element(find.text(text))).position.pixels;
      await t.ensureVisible(find.text('Show my city'));
      await settle(t);
      final before = scrolled('Show my city');
      expect(before, greaterThan(0));
      await tapAndSettle(t, find.text('Show my city'));
      expect(profiles.shown!.at, kualaLumpur.at);
      expect(find.text('🇲🇾 Kuala Lumpur, Malaysia'), findsOneWidget);
      expect(find.textContaining('Updated 23 Dec 2026'), findsOneWidget);
      expect(find.bySemanticsLabel('Map of your area'), findsOneWidget);
      // Profile has not started again from the top.
      expect(scrolled('Update'), before);

      // They moved to Tokyo.
      phone.area = tokyo;
      await tapAndSettle(t, find.text('Update'));
      expect(find.text('🇯🇵 Tokyo, Japan'), findsOneWidget);
      // Where they are from stays.
      expect(find.textContaining('🇲🇾 Malaysia'), findsOneWidget);

      await tapAndSettle(t, find.text('Stop showing my city'));
      expect(profiles.shown, isNull);
      expect(find.text('Show my city'), findsOneWidget);
      expect(find.byType(LinguaMap), findsNothing);
    });

    testWidgets('says what is wrong, and shows nothing until it works', (
      t,
    ) async {
      await open(t);
      await tapAndSettle(t, key('tab-Profile'));
      phone.problem = LocationProblem.blocked;
      await tapAndSettle(t, find.text('Show my city'));
      await tapAndSettle(t, find.text('Open settings'));
      expect(phone.settings, [LocationProblem.blocked]);

      phone
        ..problem = null
        ..area = null;
      await tapAndSettle(t, find.text('Show my city'));
      expect(find.textContaining('could not be looked up'), findsOneWidget);
      expect(find.text('Open settings'), findsNothing);

      phone.area = kualaLumpur;
      profiles.locationError = const ApiException(
        ApiErrorKind.server,
        'LinguaLink had a problem. Try again in a moment.',
      );
      await tapAndSettle(t, find.text('Show my city'));
      expect(find.textContaining('had a problem'), findsOneWidget);
      expect(find.byType(LinguaMap), findsNothing);

      profiles.locationError = null;
      await tapAndSettle(t, find.text('Show my city'));
      expect(find.text('🇲🇾 Kuala Lumpur, Malaysia'), findsOneWidget);
      // Failing to stop keeps it on screen, because partners still see it.
      profiles.locationError = const ApiException(
        ApiErrorKind.network,
        "Can't reach LinguaLink. Check your connection and try again.",
      );
      await tapAndSettle(t, find.text('Stop showing my city'));
      expect(find.text('🇲🇾 Kuala Lumpur, Malaysia'), findsOneWidget);
    });

    testWidgets('leaving while the phone looks is safe', (t) async {
      await open(t);
      await tapAndSettle(t, key('tab-Profile'));
      phone.wait = Completer();
      await tapAndSettle(t, find.text('Show my city'));
      await t.pumpWidget(const SizedBox());
      phone.wait!.complete();
      await settle(t);
      expect(t.takeException(), isNull);
    });
  });

  group('A match', () {
    testWidgets('shows both on a map with the distance', (t) async {
      await open(t, mine: kualaLumpur);
      await findNao(t, theirs: tokyo);
      expect(find.text('🇯🇵 Tokyo, Japan'), findsOneWidget);
      expect(find.text('About 5,300 km apart'), findsOneWidget);
      expect(find.byType(MyDot), findsWidgets);
      expect(find.byType(PolylineLayer), findsOneWidget);
      expect(find.textContaining('From '), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp("partner's area. About 5,300 km apart")),
        findsOneWidget,
      );

      // In the call, both see both places.
      await tapAndSettle(t, find.text('Accept'));
      match.confirmed.complete({
        ..._offer(tokyo),
        'state': 'confirmed',
        'remainingMs': null,
        'sessionId': 'session',
      });
      await settle(t);
      expect(find.text('🇯🇵 Tokyo, Japan'), findsOneWidget);
      expect(find.text('🇲🇾 Kuala Lumpur, Malaysia'), findsOneWidget);
      await tapAndSettle(t, find.byTooltip('End call'));
      expect(
        find.text('You practised with Nao · 🇯🇵 Tokyo, Japan'),
        findsOneWidget,
      );
    });

    testWidgets('shows only the country of someone who shows no city', (
      t,
    ) async {
      await open(t, mine: kualaLumpur);
      await findNao(t);
      expect(find.text('🇯🇵 Japan'), findsOneWidget);
      expect(find.byType(LinguaMap), findsNothing);
      expect(find.textContaining('apart'), findsNothing);
    });

    testWidgets('shows where someone is and where they are from', (t) async {
      await open(t);
      await findNao(t, theirs: kualaLumpur);
      expect(find.text('🇲🇾 Kuala Lumpur, Malaysia'), findsOneWidget);
      expect(find.text('From 🇯🇵 Japan'), findsOneWidget);
      // The member shows no city, so there is nothing to measure from.
      expect(find.byType(LinguaMap), findsOneWidget);
      expect(find.byType(MyDot), findsNothing);
      expect(find.textContaining('apart'), findsNothing);
    });

    for (final (size, scale) in [
      (const Size(320, 568), 1.3),
      (const Size(844, 390), 1.0),
    ]) {
      testWidgets('fits at $size with text × $scale', (t) async {
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await open(t, mine: kualaLumpur, size: size);
        await tapAndSettle(t, key('tab-Profile'));
        await t.ensureVisible(find.text('Stop showing my city'));
        await tapAndSettle(t, key('tab-Home'));
        await findNao(t, theirs: tokyo);
        await tapAndSettle(t, find.text('Accept'));
        match.confirmed.complete({
          ..._offer(tokyo),
          'state': 'confirmed',
          'remainingMs': null,
          'sessionId': 'session',
        });
        await settle(t);
        expect(find.text('🇯🇵 Tokyo, Japan'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  });

  group('The country in Edit profile', () {
    final field = key('about-country');
    final list = key('country-list');

    Future<void> edit(
      WidgetTester t, {
      Size size = const Size(390, 844),
    }) async {
      await open(t, size: size);
      await tapAndSettle(t, key('tab-Profile'));
      await tapAndSettle(t, find.text('Edit profile'));
      await t.ensureVisible(field);
      await settle(t);
    }

    testWidgets('comes from the phone, and only the country is saved', (
      t,
    ) async {
      await edit(t);
      expect(find.text('Malaysia'), findsOneWidget);
      expect(phone.asked, 0);
      phone
        ..area = tokyo
        ..wait = Completer();
      await t.tap(field);
      await t.pump();
      expect(find.text('Finding your country…'), findsOneWidget);
      // A second tap does not ask again.
      await t.tap(field);
      phone.wait!.complete();
      await settle(t);
      expect(phone.asked, 1);
      expect(find.text('Japan'), findsOneWidget);
      expect(list, findsNothing);

      await tapAndSettle(t, find.text('Save changes'));
      expect(profiles.savedJson!['country'], 'Japan');
      expect('${profiles.savedJson}', isNot(contains('Tokyo')));
      expect('${profiles.savedJson}', isNot(contains('139')));
      expect(profiles.profile!.location, isNull);
    });

    testWidgets('can be chosen from a list when the phone cannot tell', (
      t,
    ) async {
      await edit(t);
      for (final problem in LocationProblem.values) {
        phone.problem = problem;
        await tapAndSettle(t, field);
        // The country from before stays.
        expect(find.text('Malaysia'), findsOneWidget);
        expect(list, findsOneWidget, reason: '$problem');
      }
      phone.problem = LocationProblem.blocked;
      await tapAndSettle(t, field);
      await tapAndSettle(t, find.text('Open settings'));
      expect(phone.settings, [LocationProblem.blocked]);

      await t.ensureVisible(list);
      await tapAndSettle(t, list);
      await t.enterText(find.byType(TextField).last, 'indon');
      await settle(t);
      await tapAndSettle(t, find.text('Indonesia'));
      expect(list, findsNothing);
      await tapAndSettle(t, find.text('Save changes'));
      expect(profiles.savedJson!['country'], 'Indonesia');
    });

    testWidgets('an answer after closing the page changes nothing', (t) async {
      await edit(t);
      phone
        ..area = tokyo
        ..wait = Completer();
      await t.tap(field);
      await t.pump();
      await t.tap(find.byType(CloseButton));
      await settle(t);
      phone.wait!.complete();
      await settle(t);
      expect(t.takeException(), isNull);
      expect(profiles.savedJson, isNull);
    });

    testWidgets('fits a small phone with large text', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await edit(t, size: const Size(320, 568));
      phone.problem = LocationProblem.approximate;
      await tapAndSettle(t, field);
      await t.ensureVisible(list);
      expect(t.takeException(), isNull);
    });
  });

  test('every country has a code of its own', () {
    expect(countries, hasLength(countryCodes.values.toSet().length));
    expect(countryCodes.values, everyElement(matches(RegExp(r'^[A-Z]{2}$'))));
    expect(countryLabel('Japan'), '🇯🇵 Japan');
    // A place that is not in the list has no flag.
    expect(countryLabel('Puerto Rico', city: 'Ponce'), 'Ponce, Puerto Rico');
  });

  test('distances are as rough as the points', () {
    const kl = LatLng(3.1, 101.7);
    expect(apart(kl, kl), 'Less than 25 km apart');
    expect(apart(kl, const LatLng(1.5, 103.7)), 'About 280 km apart');
    expect(apart(kl, const LatLng(40.7, -74)), 'About 15,100 km apart');
  });

  test('the map shows both people the short way round the world', () {
    const size = Size(240, 150);
    // Where a point is on the picture, in Web Mercator.
    Offset on(LatLng p, ({LatLng center, double zoom}) view) {
      final world = 256 * pow(2, view.zoom);
      double y(LatLng p) => log(tan(pi / 4 + p.latitude * pi / 360)) / (2 * pi);
      final wide = (p.longitude - view.center.longitude + 540) % 360 - 180;
      return Offset(
        size.width / 2 + wide / 360 * world,
        size.height / 2 - (y(p) - y(view.center)) * world,
      );
    }

    const places = {
      'Tokyo': LatLng(35.7, 139.7),
      'Los Angeles': LatLng(34.1, -118.2),
      'Kuala Lumpur': LatLng(3.1, 101.7),
      'Sydney': LatLng(-33.9, 151.2),
      'Reykjavik': LatLng(64.1, -21.9),
      'Suva': LatLng(-18.1, 178.4),
      'Apia': LatLng(-13.8, -171.8),
    };
    for (final a in places.entries) {
      for (final b in places.entries) {
        final view = mapView(a.value, b.value, size);
        for (final p in [a.value, b.value]) {
          final spot = on(p, view);
          expect(
            // A pin is 34 wide, and the credit must not cover it.
            const Rect.fromLTRB(
              17,
              17,
              223,
              150 - mapCredit - 17,
            ).contains(spot),
            isTrue,
            reason: '${a.key}, ${b.key}: $spot at zoom ${view.zoom}',
          );
        }
      }
    }
    // Never closer than a city.
    expect(mapView(tokyo.at, tokyo.at, size).zoom, 9);
    expect(
      mapView(
        places['Tokyo']!,
        places['Los Angeles']!,
        size,
      ).center.longitude.abs(),
      greaterThan(160),
    );
  });

  group('PhoneLocator', () {
    const geocoder = MethodChannel('lingual_link/geocoder');
    const plugin = MethodChannel('flutter.baseflow.com/geolocator');
    final asked = <Object?>[];
    Object? answer;
    // Whether a position comes, and 0 for approximate or 1 for precise.
    var found = true, accuracy = 1;

    setUp(() {
      asked.clear();
      found = true;
      accuracy = 1;
      TestWidgetsFlutterBinding.ensureInitialized();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(geocoder, (call) async {
        asked.add(call.arguments);
        if (answer is Exception) throw answer! as Exception;
        return answer;
      });
      messenger.setMockMethodCallHandler(
        plugin,
        (call) async => switch (call.method) {
          'checkPermission' => 2,
          'isLocationServiceEnabled' => true,
          'getLocationAccuracy' => accuracy,
          'getLastKnownPosition' when !found => null,
          'getCurrentPosition' when !found => await Completer<Object?>().future,
          _ => {
            'latitude': here.latitude,
            'longitude': here.longitude,
            'timestamp': 0,
          },
        },
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(geocoder, null);
        messenger.setMockMethodCallHandler(plugin, null);
      });
    });

    test('only an area leaves the phone', () async {
      answer = {'code': 'MY', 'country': 'Malaysia', 'city': 'Kuala Lumpur'};
      final area = await const PhoneLocator().locateArea();
      expect(asked, [
        {'lat': 3.14, 'lon': 101.69},
      ]);
      expect(area, kualaLumpur);
      expect(area.toJson(), {
        'city': 'Kuala Lumpur',
        'country': 'Malaysia',
        'lat': 3.1,
        'lon': 101.7,
      });
    });

    testWidgets('says when only the precise location can help', (t) async {
      found = false;
      for (final (given, problem) in [
        (0, LocationProblem.approximate),
        (1, LocationProblem.notFound),
      ]) {
        accuracy = given;
        final result = expectLater(
          const PhoneLocator().locateArea(),
          throwsA(
            isA<LocationException>().having(
              (e) => e.problem,
              'problem',
              problem,
            ),
          ),
        );
        await t.pump(const Duration(seconds: 1));
        await t.pump(const Duration(seconds: 15));
        await result;
      }
      expect(asked, isEmpty);
    });

    test(
      'countries are named as in the app, and no answer is a problem',
      () async {
        answer = {'code': 'CI', 'country': "Côte d'Ivoire", 'city': 'Abidjan'};
        expect(
          (await const PhoneLocator().locateArea()).country,
          'Ivory Coast',
        );
        for (final nothing in [null, PlatformException(code: 'x')]) {
          answer = nothing;
          await expectLater(
            const PhoneLocator().locateArea(),
            throwsA(
              isA<LocationException>().having(
                (e) => e.problem,
                'problem',
                LocationProblem.unknownArea,
              ),
            ),
          );
        }
      },
    );
  });

  test('the API is told only the area, and can take it back', () async {
    final sent = <Object?>[];
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            sent.add((options.method, options.path, options.data));
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: options.method == 'PUT' ? 200 : 204,
                data: options.method == 'PUT'
                    ? {
                        'location': {
                          ...kualaLumpur.toJson(),
                          'updatedAt': '2026-12-23T00:00:00Z',
                        },
                      }
                    : null,
              ),
            );
          },
        ),
      );
    final api = ApiProfileRepository(
      ApiClient(baseUrl: 'http://api', tokens: _NoToken(), dio: dio),
    );
    final saved = await api.saveLocation(kualaLumpur);
    expect((saved!.city, saved.at), (kualaLumpur.city, kualaLumpur.at));
    await api.removeLocation();
    expect(sent.length, 2);
    expect(sent.last, ('DELETE', 'users/me/location', null));
  });
}

Map<String, dynamic> _offer(MemberLocation? theirs) => {
  ...offer,
  'partner': {
    ...offer['partner'] as Map<String, dynamic>,
    'location': ?theirs?.toJson(),
  },
};

class _NoToken implements AccessTokenSource {
  @override
  String? get accessToken => null;
  @override
  Future<String?> refreshAccessToken() async => null;
}

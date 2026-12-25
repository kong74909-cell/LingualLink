import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../location/locator.dart';

/// The best kinds to practise at first.
enum PlaceKind {
  library('Library', 'Libraries', Icons.local_library_outlined),
  school('Language school', 'Language schools', Icons.school_outlined),
  community('Community centre', 'Community centres', Icons.groups_outlined),
  cafe('Café', 'Cafés', Icons.local_cafe_outlined);

  const PlaceKind(this.one, this.many, this.icon);
  final String one, many;
  final IconData icon;
}

/// A public place to practise at, from OpenStreetMap.
class Place {
  const Place({
    required this.id,
    required this.kind,
    required this.name,
    required this.at,
    this.names = const {},
    this.address,
    this.hours,
    this.wifi,
  });

  factory Place.fromJson(Map<String, dynamic> j) {
    return Place(
      id: j['id'] as String,
      kind: PlaceKind.values.byName(j['kind'] as String),
      name: j['name'] as String,
      names: {
        for (final (code, field) in const [
          ('en', 'name_en'),
          ('zh', 'name_zh'),
          ('ms', 'name_ms'),
        ])
          if (j[field] case final String name) code: name,
      },
      at: LatLng((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble()),
      address: j['address'] as String?,
      hours: j['hours'] as String?,
      wifi: j['wifi'] as bool?,
    );
  }

  final String id;
  final PlaceKind kind;

  /// As on the sign, and in other languages where they are known.
  final String name;
  final Map<String, String> names;
  final LatLng at;
  final String? address, hours;
  final bool? wifi;

  /// The name in [language], or the one on the sign.
  String nameIn(AppLanguage language) => names[language.name] ?? name;
}

/// Towns to look around in without sharing a location.
class Town {
  const Town(this.name, this.at);
  final String name;
  final LatLng at;
}

const towns = [
  Town('Alor Setar', LatLng(6.1210, 100.3676)),
  Town('Bintulu', LatLng(3.1713, 113.0419)),
  Town('George Town', LatLng(5.4149, 100.3298)),
  Town('Ipoh', LatLng(4.5975, 101.0901)),
  Town('Johor Bahru', LatLng(1.4636, 103.7619)),
  Town('Kota Bharu', LatLng(6.1256, 102.2386)),
  Town('Kota Kinabalu', LatLng(5.9804, 116.0735)),
  Town('Kuala Lumpur', LatLng(3.1478, 101.6953)),
  Town('Kuala Terengganu', LatLng(5.3302, 103.1408)),
  Town('Kuantan', LatLng(3.8077, 103.3260)),
  Town('Kuching', LatLng(1.5575, 110.3440)),
  Town('Melaka', LatLng(2.1944, 102.2491)),
  Town('Miri', LatLng(4.3995, 113.9914)),
  Town('Petaling Jaya', LatLng(3.1073, 101.6067)),
  Town('Putrajaya', LatLng(2.9264, 101.6964)),
  Town('Sandakan', LatLng(5.8402, 118.1179)),
  Town('Seremban', LatLng(2.7258, 101.9381)),
  Town('Shah Alam', LatLng(3.0738, 101.5183)),
  Town('Sibu', LatLng(2.2873, 111.8305)),
];

const _distance = Distance(calculator: Haversine());

/// Metres in a straight line.
double metresBetween(LatLng a, LatLng b) =>
    _distance.as(LengthUnit.Meter, a, b);

/// "350 m", "1.2 km" or "14 km".
String distanceText(double metres) => switch (metres) {
  < 995 => '${(metres / 10).round() * 10} m',
  < 9950 => '${(metres / 1000).toStringAsFixed(1)} km',
  _ => '${(metres / 1000).round()} km',
};

/// OpenStreetMap's opening hours in the app's language, a line for each part:
/// "Mo-Fr 09:00-17:00; Su off" → "Mon-Fri 09:00-17:00", "Sun closed".
String hoursText(String hours) {
  const words = {
    'Mo': 'Mon',
    'Tu': 'Tue',
    'We': 'Wed',
    'Th': 'Thu',
    'Fr': 'Fri',
    'Sa': 'Sat',
    'Su': 'Sun',
    'PH': 'Public holidays',
    'off': 'closed',
    'closed': 'closed',
  };
  if (hours == '24/7') return tr('Open 24 hours');
  return hours
      .split(RegExp(r'\s*;\s*'))
      .where((part) => part.isNotEmpty)
      .map(
        (part) => part.replaceAllMapped(
          // "Sa[1]" is the first Saturday of the month.
          RegExp('\\b(${words.keys.join('|')})\\b(\\[1\\])?'),
          (m) {
            final word = tr(words[m[1]]!);
            return m[2] == null
                ? word
                : tr('First {day} of the month', {'day': word});
          },
        ),
      )
      .join('\n');
}

/// The places in [all] within [metres] of [at], the nearest first, but no more
/// than [each] of a kind: many cafés must not push the only library off the
/// list.
List<Place> nearest(
  Iterable<Place> all,
  LatLng at, {
  double metres = 100000,
  int each = 40,
}) {
  // Most are far away. A degree to the north is at least 110 km.
  final band = metres / 110000;
  final found = [
    for (final place in all)
      if ((place.at.latitude - at.latitude).abs() <= band)
        if (metresBetween(at, place.at) case final far when far <= metres)
          (place, far),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  final count = <PlaceKind, int>{};
  return [
    for (final (place, _) in found)
      if (count.update(place.kind, (n) => n + 1, ifAbsent: () => 1) <= each)
        place,
  ];
}

/// The public places in Malaysia, from a list inside the app: a member's
/// location stays on the phone, and it works without a connection.
class PlacesRepository {
  static const file = 'assets/places-my.json';
  Future<List<Place>>? _all;

  Future<List<Place>> all() => _all ??= _read();

  static Future<List<Place>> _read() async {
    final list = jsonDecode(await rootBundle.loadString(file, cache: false));
    return [
      for (final j in (list as Map<String, dynamic>)['places'] as List)
        Place.fromJson(j as Map<String, dynamic>),
    ];
  }

  /// The nearest places of every kind around [at].
  Future<List<Place>> near(LatLng at) async => nearest(await all(), at);
}

class PlacesState {
  const PlacesState({
    this.me,
    this.town,
    this.all,
    this.kind,
    this.selected,
    this.locating = false,
    this.loading = false,
    this.problem,
  });

  /// Where the member is. It stays on this phone.
  final LatLng? me;

  /// The town they look around in instead.
  final Town? town;

  /// Everything around [center], the nearest first. Null until it has loaded.
  final List<Place>? all;

  /// Null shows every kind.
  final PlaceKind? kind;
  final Place? selected;
  final bool locating, loading;

  /// Why the phone's location could not be used.
  final LocationProblem? problem;

  LatLng? get center => town?.at ?? me;
  bool get busy => locating || loading;
  List<Place> get shown => [
    for (final p in all ?? const <Place>[])
      if (kind == null || p.kind == kind) p,
  ];

  /// [shown] by kind in the order of [PlaceKind], so the many cafés do not hide
  /// the libraries. A kind that is only found far away comes last.
  List<(PlaceKind, List<Place>)> get groups {
    final found = [
      for (final kind in PlaceKind.values)
        if (shown.where((p) => p.kind == kind).toList() case final places
            when places.isNotEmpty)
          (kind, places),
    ];
    bool isFar((PlaceKind, List<Place>) group) =>
        distanceTo(group.$2.first) > 25000;
    return [...found.where((group) => !isFar(group)), ...found.where(isFar)];
  }

  /// The same area and places, seen differently.
  PlacesState _seen({
    required PlaceKind? kind,
    Place? selected,
    bool? locating,
    LocationProblem? problem,
  }) => PlacesState(
    me: me,
    town: town,
    all: all,
    loading: loading,
    kind: kind,
    selected: selected,
    locating: locating ?? this.locating,
    problem: problem,
  );

  double distanceTo(Place place) => metresBetween(center!, place.at);
}

class PlacesCubit extends Cubit<PlacesState> {
  PlacesCubit(this._places, this._locator) : super(const PlacesState());
  final PlacesRepository _places;
  final Locator _locator;

  /// Counts what was asked for last: an answer to anything older is dropped.
  int _asked = 0;

  /// Starts at once for a member who has allowed it before, and never asks.
  Future<void> open() async {
    if (await _locator.allowed &&
        !isClosed &&
        !state.busy &&
        state.center == null) {
      await useLocation();
    }
  }

  /// Asks for the permission if needed, then looks around the member.
  Future<void> useLocation() async {
    final ask = ++_asked;
    emit(state._seen(kind: state.kind, locating: true));
    try {
      final me = await _locator.locate();
      if (ask != _asked || isClosed) return;
      await _load(PlacesState(me: me, kind: state.kind));
    } on LocationException catch (e) {
      if (ask != _asked || isClosed) return;
      emit(state._seen(kind: state.kind, locating: false, problem: e.problem));
    }
  }

  Future<void> lookAround(Town town) =>
      _load(PlacesState(town: town, kind: state.kind));

  /// Loads the places around the center of [at].
  Future<void> _load(PlacesState at) async {
    final ask = ++_asked;
    emit(PlacesState(me: at.me, town: at.town, kind: at.kind, loading: true));
    final all = await _places.near(at.center!);
    if (ask != _asked || isClosed) return;
    emit(PlacesState(me: at.me, town: at.town, all: all, kind: at.kind));
  }

  void show(PlaceKind? kind) => emit(state._seen(kind: kind));

  /// Shows one place, or the list again for null.
  void select(Place? place) {
    if (place == state.selected) return;
    emit(state._seen(kind: state.kind, selected: place));
  }
}

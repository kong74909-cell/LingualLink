import 'dart:async';

import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:lingual_link/features/location/locator.dart';
import 'package:lingual_link/features/location/member_location.dart';

/// In the middle of Kuala Lumpur.
const here = LatLng(3.14123, 101.68654);

const kualaLumpur = MemberLocation(
  city: 'Kuala Lumpur',
  country: 'Malaysia',
  at: LatLng(3.1, 101.7),
);
const tokyo = MemberLocation(
  city: 'Tokyo',
  country: 'Japan',
  at: LatLng(35.7, 139.7),
);

class FakeLocator implements Locator {
  /// What happens when the location is asked for.
  LocationProblem? problem;

  /// Holds the answer back until it completes.
  Completer<void>? wait;
  int asked = 0;
  bool granted = false;
  bool hasMapApp = true;
  final opened = <(LatLng, String)>[];
  final settings = <LocationProblem>[];
  final pages = <Uri>[];

  /// What the phone calls the place it is in. Null when it cannot tell.
  MemberLocation? area = kualaLumpur;

  @override
  Future<bool> get allowed async => granted;

  @override
  Future<LatLng> locate() async {
    asked++;
    await wait?.future;
    if (problem case final problem?) throw LocationException(problem);
    granted = true;
    return here;
  }

  @override
  Future<MemberLocation> locateArea() async {
    await locate();
    return area ?? (throw const LocationException(LocationProblem.unknownArea));
  }

  @override
  Future<void> openSettings(LocationProblem problem) async =>
      settings.add(problem);

  @override
  Future<bool> openMap(LatLng at, String name) async {
    opened.add((at, name));
    return hasMapApp;
  }

  @override
  Future<void> openPage(Uri page) async => pages.add(page);
}

/// Map pictures without the network.
class NoTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../onboarding/data/countries.dart';
import 'member_location.dart';

enum LocationProblem {
  /// The member said no. They can be asked again.
  refused,

  /// Android no longer asks; only its settings can change it.
  blocked,

  /// Location is switched off for the whole phone.
  off,

  /// Allowed and on, but no position came, for example indoors.
  notFound,

  /// Only the approximate location is allowed, and none came. Android never
  /// switches GPS on for it: it needs known Wi-Fi or mobile masts around.
  approximate,

  /// The phone could not tell which country the position is in.
  unknownArea,
}

class LocationException implements Exception {
  const LocationException(this.problem);
  final LocationProblem problem;
}

/// What the app needs from the phone to know where the member is.
abstract interface class Locator {
  /// The city the phone is in, with a point about 11 km wide. Asks for the
  /// permission if needed, and throws a [LocationException] when it cannot
  /// tell.
  Future<MemberLocation> locateArea();

  /// Opens the settings that solve [problem].
  Future<void> openSettings(LocationProblem problem);

  /// Opens a web page.
  Future<void> openPage(Uri page);
}

class PhoneLocator implements Locator {
  const PhoneLocator();

  static bool _ok(LocationPermission p) =>
      p == LocationPermission.whileInUse || p == LocationPermission.always;

  Future<LatLng> _locate() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        throw const LocationException(LocationProblem.blocked);
      }
      if (!_ok(permission)) {
        throw const LocationException(LocationProblem.refused);
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const LocationException(LocationProblem.off);
      }
      Position? at;
      try {
        at = await Geolocator.getCurrentPosition(
          // Android's own location: Google's asks members to share more with
          // Google first, and counts a "no" as location switched off.
          locationSettings: AndroidSettings(
            forceLocationManager: true,
            timeLimit: const Duration(seconds: 15),
          ),
        );
      } on TimeoutException {
        // Better an older position than none.
        at = await Geolocator.getLastKnownPosition();
      }
      if (at == null) {
        final accuracy = await Geolocator.getLocationAccuracy();
        throw LocationException(
          accuracy == LocationAccuracyStatus.reduced
              ? LocationProblem.approximate
              : LocationProblem.notFound,
        );
      }
      return LatLng(at.latitude, at.longitude);
    } on LocationServiceDisabledException {
      throw const LocationException(LocationProblem.off);
    } on PermissionDeniedException {
      throw const LocationException(LocationProblem.refused);
    } on PlatformException {
      throw const LocationException(LocationProblem.notFound);
    }
  }

  static const _geocoder = MethodChannel('lingual_link/geocoder');

  @override
  Future<MemberLocation> locateArea() async {
    final at = await _locate();
    double rounded(double degrees, int places) =>
        double.parse(degrees.toStringAsFixed(places));
    Map<String, Object?>? area;
    try {
      // Android asks Google for the name of a place, so it gets no more than
      // the area either: about 1 km.
      area = await _geocoder
          .invokeMapMethod<String, Object?>('areaAt', {
            'lat': rounded(at.latitude, 2),
            'lon': rounded(at.longitude, 2),
          })
          .timeout(const Duration(seconds: 15));
    } on PlatformException {
      area = null;
    } on TimeoutException {
      area = null;
    }
    final code = area?['code'];
    final country = countryCodes.entries
        .where((c) => c.value == code)
        .firstOrNull
        ?.key;
    final name = country ?? area?['country'] as String?;
    if (name == null) {
      throw const LocationException(LocationProblem.unknownArea);
    }
    return MemberLocation(
      city: area?['city'] as String?,
      country: name,
      at: LatLng(rounded(at.latitude, 1), rounded(at.longitude, 1)),
    );
  }

  @override
  Future<void> openSettings(LocationProblem problem) async {
    if (problem == LocationProblem.off) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }

  @override
  Future<void> openPage(Uri page) async {
    try {
      await launchUrl(page, mode: LaunchMode.externalApplication);
    } on PlatformException {
      // Without a browser there is nothing to show.
    }
  }
}

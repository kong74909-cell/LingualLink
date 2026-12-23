import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';

import '../../core/language/language.dart';
import '../onboarding/data/countries.dart';

/// Where a member is, as far as they chose to show it: a city and a point
/// that is about 11 km wide. Never an exact position.
class MemberLocation extends Equatable {
  const MemberLocation({
    required this.country,
    required this.at,
    this.city,
    this.updatedAt,
  });

  static MemberLocation? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return MemberLocation(
      city: json['city'] as String?,
      country: json['country'] as String,
      at: LatLng(
        (json['lat'] as num).toDouble(),
        (json['lon'] as num).toDouble(),
      ),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    );
  }

  Map<String, Object?> toJson() => {
    'city': city,
    'country': country,
    'lat': at.latitude,
    'lon': at.longitude,
  };

  final String? city;

  /// In English, as in [countries].
  final String country;
  final LatLng at;

  /// Only known for the member's own.
  final DateTime? updatedAt;

  /// "🇲🇾 Kuala Lumpur, Malaysia"
  String get label => countryLabel(country, city: city);

  @override
  List<Object?> get props => [city, country, at, updatedAt];
}

/// [country] in the app's language with its flag, after [city] if known.
String countryLabel(String country, {String? city}) {
  final code = countryCodes[country];
  return [
    // A flag is its two letters, written in regional indicators.
    if (code != null)
      String.fromCharCodes(code.codeUnits.map((unit) => unit + 0x1F1A5)),
    [?city, tr(country)].join(', '),
  ].join(' ');
}

const _distance = Distance();

/// How far apart two members are, as rough as their points are.
String apart(LatLng a, LatLng b) {
  final km = _distance.as(LengthUnit.Kilometer, a, b);
  if (km < 25) return tr('Less than 25 km apart');
  final rough = km < 1000 ? (km / 10).round() * 10 : (km / 100).round() * 100;
  final text = '$rough'.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => ',',
  );
  return tr('About {km} km apart', {'km': text});
}

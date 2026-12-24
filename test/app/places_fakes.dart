import 'package:latlong2/latlong.dart';
import 'package:lingual_link/features/places/places.dart';

const library = Place(
  id: 'n1',
  kind: PlaceKind.library,
  name: 'Perpustakaan Kuala Lumpur',
  names: {'en': 'Kuala Lumpur Library', 'zh': '吉隆坡图书馆'},
  at: LatLng(3.1435, 101.6935),
  address: '1 Jalan Raja, Kuala Lumpur',
  hours: 'Mo-Sa 09:00-17:00; Su,PH off',
  wifi: true,
);
const cafe = Place(
  id: 'w2',
  kind: PlaceKind.cafe,
  name: 'Kopi (Lama)',
  at: LatLng(3.1420, 101.6870),
);
const farSchool = Place(
  id: 'n3',
  kind: PlaceKind.school,
  name: 'Pusat Bahasa',
  at: LatLng(3.2400, 101.7000),
  hours: '24/7',
  wifi: false,
);

const sibuLibrary = Place(
  id: 'n4',
  kind: PlaceKind.library,
  name: 'Perpustakaan Sibu',
  at: LatLng(2.2900, 111.8300),
);

/// A short list instead of the one in the app.
class FakePlaces extends PlacesRepository {
  List<Place> places = const [farSchool, sibuLibrary, library, cafe];
  final asked = <LatLng>[];

  @override
  Future<List<Place>> all() async => places;

  @override
  Future<List<Place>> near(LatLng at) {
    asked.add(at);
    return super.near(at);
  }
}

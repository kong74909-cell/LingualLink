import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/lingua_theme.dart';
import 'locator.dart';
import 'member_location.dart';

/// An OpenStreetMap map in the app's theme, with the credit it asks for.
class LinguaMap extends StatefulWidget {
  const LinguaMap({
    super.key,
    required this.options,
    required this.layers,
    this.controller,
  });

  final MapOptions options;
  final List<Widget> layers;
  final MapController? controller;

  @override
  State<LinguaMap> createState() => _LinguaMapState();
}

class _LinguaMapState extends State<LinguaMap> {
  late final _tiles = context.read<TileProvider?>() ?? NetworkTileProvider();

  static const _day = ColorFilter.mode(Colors.transparent, BlendMode.dst);

  /// Light and dark swapped, with softer colours: water stays blue.
  static const _night = ColorFilter.matrix([
    // dart format off
    .100, -.736, -.074, 0, 205,
    -.219, -.416, -.074, 0, 205,
    -.219, -.736, .245, 0, 205,
    0, 0, 0, 1, 0,
    // dart format on
  ]);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      children: [
        FlutterMap(
          mapController: widget.controller,
          options: widget.options,
          children: [
            ColorFiltered(
              colorFilter: theme.brightness == Brightness.dark ? _night : _day,
              child: TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                // OpenStreetMap asks apps to say who they are.
                userAgentPackageName: 'com.example.lingual_link',
                tileProvider: _tiles,
              ),
            ),
            ...widget.layers,
          ],
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Material(
            color: theme.colorScheme.surface.withValues(alpha: .85),
            borderRadius: const BorderRadius.only(topLeft: Radius.circular(8)),
            child: InkWell(
              onTap: () => context.read<Locator?>()?.openPage(
                Uri.parse('https://www.openstreetmap.org/copyright'),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  '© OpenStreetMap contributors',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The member's own position.
class MyDot extends StatelessWidget {
  const MyDot({super.key});

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      color: Color(0xFF2F7DF6),
      shape: BoxShape.circle,
      border: Border.fromBorderSide(BorderSide(color: Colors.white, width: 4)),
      boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 6)],
    ),
  );
}

/// A small, still map of where a member is, and their partner with a line
/// between them. It stays far enough out to show only the area.
class MembersMap extends StatelessWidget {
  const MembersMap({
    super.key,
    this.me,
    this.partner,
    required this.label,
    this.height = 160,
  }) : assert(me != null || partner != null);

  final MemberLocation? me, partner;

  /// What a screen reader says instead of the picture.
  final String label;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: label,
      image: true,
      // A node of its own, not read together with the text around it.
      container: true,
      // Apart from the credit, which is a button of its own.
      explicitChildNodes: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, box) {
              final view = mapView(
                me?.at ?? partner!.at,
                partner?.at ?? me!.at,
                box.biggest,
              );
              return LinguaMap(
                // The view is only read when the map is made.
                key: ValueKey((me?.at, partner?.at, box.biggest)),
                options: MapOptions(
                  initialCenter: view.center,
                  initialZoom: view.zoom,
                  backgroundColor: scheme.surfaceContainerHigh,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.none,
                  ),
                ),
                layers: [
                  if ((me, partner) case (final me?, final partner?))
                    PolylineLayer(
                      polylines: [
                        Polyline(
                          points: [me.at, partner.at],
                          color: scheme.primary,
                          strokeWidth: 2,
                          pattern: StrokePattern.dashed(segments: const [6, 6]),
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: [
                      if (me case final me?)
                        Marker(
                          point: me.at,
                          width: 22,
                          height: 22,
                          child: const MyDot(),
                        ),
                      if (partner case final partner?)
                        Marker(
                          point: partner.at,
                          width: 34,
                          height: 34,
                          child: const _PartnerPin(),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PartnerPin extends StatelessWidget {
  const _PartnerPin();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      color: Palette.lime,
      shape: BoxShape.circle,
      border: Border.fromBorderSide(BorderSide(color: Palette.ink, width: 2)),
      boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 6)],
    ),
    child: Icon(Icons.person_rounded, size: 20, color: Palette.ink),
  );
}

/// The height of the credit in the corner of a [LinguaMap].
const mapCredit = 26.0;

/// The middle and zoom that show both points in [size], above the credit and
/// the short way round the world: Tokyo and Los Angeles across the Pacific.
/// flutter_map's own fit cannot cross the date line.
({LatLng center, double zoom}) mapView(LatLng a, LatLng b, Size size) {
  // Web Mercator, with the world 1 wide.
  double north(LatLng p) {
    final s = sin(p.latitude.clamp(-85, 85) * pi / 180);
    return log((1 + s) / (1 - s)) / (4 * pi);
  }

  double around(double lon) => (lon + 540) % 360 - 180;
  final wide = around(b.longitude - a.longitude);
  final high = north(b) - north(a);
  double zoomFor(double part, double pixels) => part.abs() < 1e-6
      ? double.infinity
      : log(max(pixels, 24) / (256 * part.abs())) / ln2;
  final zoom = [
    // Room for the pins at the edges.
    zoomFor(wide / 360, size.width - 60),
    zoomFor(high, size.height - mapCredit - 44),
    // About 50 km across: a city, not a street.
    9.0,
  ].reduce(min).clamp(0.0, 9.0);
  final middle =
      (north(a) + north(b)) / 2 - mapCredit / 2 / (256 * pow(2, zoom));
  return (
    center: LatLng(
      (2 * atan(exp(2 * pi * middle)) - pi / 2) * 180 / pi,
      around(a.longitude + wide / 2),
    ),
    zoom: zoom,
  );
}

import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import 'lingua_map.dart';
import 'member_location.dart';

/// Where a partner is, from what the match API sent about them.
class PartnerPlace {
  PartnerPlace(Map<String, dynamic> partner)
    : country = partner['country'] as String?,
      location = MemberLocation.fromJson(partner['location']);

  final String? country;

  /// Null unless they chose to show their city.
  final MemberLocation? location;

  /// "🇯🇵 Tokyo, Japan", or only the country of their profile.
  String? get label => location?.label ?? home;

  String? get home => switch (country) {
    null || '' => null,
    final country => countryLabel(country),
  };

  /// Someone from one country who is in another.
  bool get away =>
      location != null && home != null && location!.country != country;
}

/// The partner's place on the page that offers a match, with both members on
/// a map if the partner shows their city.
class PartnerPlaceView extends StatelessWidget {
  const PartnerPlaceView(this.place, {super.key, this.me});
  final PartnerPlace place;

  /// The member's own, if they show it.
  final MemberLocation? me;

  @override
  Widget build(BuildContext context) {
    final label = place.label;
    if (label == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 13, color: scheme.onSurfaceVariant);
    final location = place.location;
    final far = location == null || me == null
        ? null
        : apart(me!.at, location.at);
    return Column(
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        if (place.away)
          Text(
            tr('From {country}', {'country': place.home!}),
            textAlign: TextAlign.center,
            style: muted,
          ),
        if (location != null) ...[
          const SizedBox(height: 10),
          MembersMap(
            me: me,
            partner: location,
            height: 150,
            label: [tr("Map of your partner's area"), ?far].join('. '),
          ),
          if (far != null) ...[
            const SizedBox(height: 6),
            Text(far, textAlign: TextAlign.center, style: muted),
          ],
        ],
      ],
    );
  }
}

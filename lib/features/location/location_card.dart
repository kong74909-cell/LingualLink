import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/network/api_client.dart';
import '../../core/validation/validators.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session/session_cubit.dart';
import '../profile/data/models.dart';
import '../profile/data/profile_repository.dart';
import 'lingua_map.dart';
import 'location_problem.dart';
import 'locator.dart';
import 'member_location.dart';

/// Profile → Your location: what partners see, and the switch for the city.
/// The phone's location is only used when a button here is pressed.
class LocationCard extends StatefulWidget {
  const LocationCard(this.profile, {super.key});
  final Profile profile;

  @override
  State<LocationCard> createState() => _LocationCardState();
}

class _LocationCardState extends State<LocationCard> {
  bool _busy = false;
  LocationProblem? _problem;
  String? _error;

  Future<void> _run(Future<MemberLocation?> Function() change) async {
    if (_busy) return;
    final session = context.read<SessionCubit>();
    final id = widget.profile.id;
    setState(() {
      _busy = true;
      _problem = null;
      _error = null;
    });
    try {
      final location = await change();
      if (session.isClosed) return;
      final now = session.state.profile;
      // Not after logging out or changing to another account meanwhile.
      if (now?.id == id) session.profileUpdated(now!.withLocation(location));
    } on LocationException catch (e) {
      _problem = e.problem;
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _show() {
    final (locator, profiles) = (
      context.read<Locator>(),
      context.read<ProfileRepository>(),
    );
    return _run(() async => profiles.saveLocation(await locator.locateArea()));
  }

  Future<void> _hide() {
    final profiles = context.read<ProfileRepository>();
    return _run(() async {
      await profiles.removeLocation();
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: scheme.onSurfaceVariant,
    );
    final location = widget.profile.location;
    final day = location?.updatedAt?.toLocal();
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (location != null) ...[
            MembersMap(me: location, label: tr('Map of your area')),
            const SizedBox(height: 14),
            Text(
              location.label,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            location == null
                ? tr(
                    'Partners see your country when you match. Show your city '
                    'too, and they can see on a map how far apart you are.',
                  )
                : [
                    tr('Partners see this when you match and in calls.'),
                    if (day != null)
                      tr('Updated {date}.', {'date': displayDate(day)}),
                  ].join(' '),
            style: muted,
          ),
          if (_problem case final problem?) ...[
            const SizedBox(height: 12),
            LocationProblemBanner(problem),
          ],
          if (_error case final error?) ...[
            const SizedBox(height: 12),
            ErrorBanner(error),
          ],
          const SizedBox(height: 14),
          if (location == null)
            PrimaryButton(
              label: tr('Show my city'),
              loading: _busy,
              onPressed: _show,
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: _busy ? null : _show,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location_rounded, size: 18),
                  label: Text(tr('Update')),
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: _busy ? null : _hide,
                  child: Text(tr('Stop showing my city')),
                ),
              ],
            ),
          const SizedBox(height: 10),
          Text(
            tr(
              'Only your city and an area about 11 km wide are saved, never '
              'your exact position.',
            ),
            style: muted,
          ),
        ],
      ),
    );
  }
}

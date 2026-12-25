import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/language/language.dart';
import '../../core/theme/lingua_theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/widgets.dart';
import '../location/lingua_map.dart';
import '../location/location_problem.dart';
import '../location/locator.dart';
import 'places.dart';

/// Libraries, cafés and other public places near the member, on a map and in
/// a list. The location is only used once the member asks for it.
class PlacesPage extends StatelessWidget {
  const PlacesPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        PlacesCubit(context.read<PlacesRepository>(), context.read<Locator>())
          ..open(),
    child: const _PlacesView(),
  );
}

class _PlacesView extends StatelessWidget {
  const _PlacesView();

  Future<void> _chooseTown(BuildContext context) async {
    final cubit = context.read<PlacesCubit>();
    final town = await showModalBottomSheet<Town>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .6,
        maxChildSize: .9,
        builder: (context, scroll) => ListView(
          controller: scroll,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Semantics(
                header: true,
                child: Text(
                  tr('Choose a town'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            for (final town in towns)
              ListTile(
                key: ValueKey('town-${town.name}'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                title: Text(town.name),
                onTap: () => Navigator.pop(context, town),
              ),
          ],
        ),
      ),
    );
    if (town != null && !cubit.isClosed) await cubit.lookAround(town);
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<PlacesCubit>();
    final state = context.watch<PlacesCubit>().state;
    void town() => _chooseTown(context);
    return PopScope(
      // Back from a place goes to the list first.
      canPop: state.selected == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) cubit.select(null);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                child: Row(
                  children: [
                    RoundBackButton(onPressed: () => context.pop()),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          tr('Nearby facilities'),
                          style: const TextStyle(
                            fontSize: 20,
                            letterSpacing: -.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (state.center != null) ...[
                      IconButton(
                        tooltip: tr('Choose a town'),
                        onPressed: town,
                        icon: const Icon(Icons.location_city_outlined),
                      ),
                      IconButton(
                        tooltip: tr('Use my location'),
                        onPressed: state.busy ? null : cubit.useLocation,
                        icon: const Icon(Icons.my_location_rounded),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: state.center == null
                    ? _Intro(onTown: town)
                    : const _Around(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Says what the location is for before Android asks for it.
class _Intro extends StatelessWidget {
  const _Intro({required this.onTown});
  final VoidCallback onTown;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<PlacesCubit>();
    final state = context.watch<PlacesCubit>().state;
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, height: 1.4);
    return Center(
      child: SingleChildScrollView(
        child: PageBody(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.map_outlined, size: 56, color: scheme.primary),
              const SizedBox(height: 18),
              Text(
                tr('Find the nearest place to practise'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 10),
              Text(
                tr(
                  'See libraries, cafés, language schools and community '
                  'centres near you.',
                ),
                textAlign: TextAlign.center,
                style: muted,
              ),
              const SizedBox(height: 22),
              Panel(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Glyph('Shield2266', color: scheme.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        tr(
                          'Your location stays on this phone and is not saved. '
                          'The map pictures come from OpenStreetMap, which can '
                          'tell what part of the map is open.',
                        ),
                        style: muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              if (state.problem != null) ...[
                const _Problem(),
                const SizedBox(height: 16),
              ],
              PrimaryButton(
                label: tr('Use my location'),
                loading: state.locating,
                onPressed: cubit.useLocation,
              ),
              const SizedBox(height: 10),
              TextButton(onPressed: onTown, child: Text(tr('Choose a town'))),
            ],
          ),
        ),
      ),
    );
  }
}

/// Why the location could not be used, and what to do instead.
class _Problem extends StatelessWidget {
  const _Problem();

  @override
  Widget build(BuildContext context) => LocationProblemBanner(
    context.watch<PlacesCubit>().state.problem!,
    instead: tr('You can also choose a town.'),
  );
}

/// The map, and under it the list or the place that was chosen.
class _Around extends StatelessWidget {
  const _Around();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PlacesCubit>().state;
    return LayoutBuilder(
      builder: (context, box) => Column(
        children: [
          SizedBox(
            height: (box.maxHeight * .42).clamp(140, 420),
            child: _PlacesMap(state),
          ),
          SizedBox(
            height: 4,
            child: state.busy ? const LinearProgressIndicator() : null,
          ),
          Expanded(
            child: switch (state) {
              PlacesState(:final selected?) => _PlaceDetails(
                selected,
                state.distanceTo(selected),
              ),
              PlacesState(all: _?) => _PlacesList(state),
              _ => const SizedBox.shrink(),
            },
          ),
        ],
      ),
    );
  }
}

class _PlacesMap extends StatefulWidget {
  const _PlacesMap(this.state);
  final PlacesState state;

  @override
  State<_PlacesMap> createState() => _PlacesMapState();
}

class _PlacesMapState extends State<_PlacesMap> {
  final _map = MapController();
  bool _ready = false;

  @override
  void didUpdateWidget(_PlacesMap old) {
    super.didUpdateWidget(old);
    final (before, now) = (old.state, widget.state);
    final selected = now.selected;
    if (selected != null && selected != before.selected) {
      _after(() => _map.move(selected.at, _map.camera.zoom.clamp(15, 18)));
    } else if (now.center != before.center ||
        now.kind != before.kind ||
        (now.all != null && before.all == null)) {
      _after(() => _map.fitCamera(_nearest()));
    }
  }

  void _after(VoidCallback move) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _ready) move();
      });

  /// The member and the few places closest to them.
  CameraFit _nearest() => CameraFit.coordinates(
    coordinates: [
      widget.state.center!,
      for (final p in widget.state.shown.take(6)) p.at,
    ],
    padding: const EdgeInsets.all(44),
    maxZoom: 16,
  );

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final cubit = context.read<PlacesCubit>();
    final language = context.watch<LanguageCubit>().state;
    final scheme = Theme.of(context).colorScheme;
    final selected = state.selected;
    return LinguaMap(
      controller: _map,
      options: MapOptions(
        initialCameraFit: _nearest(),
        // Until a map picture has loaded.
        backgroundColor: scheme.surfaceContainerHigh,
        minZoom: 4,
        maxZoom: 18,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        onMapReady: () => _ready = true,
        onTap: (_, _) => cubit.select(null),
      ),
      layers: [
        MarkerLayer(
          markers: [
            if (state.me case final me? when state.town == null)
              Marker(
                point: me,
                width: 22,
                height: 22,
                child: Semantics(
                  label: tr('You are here'),
                  child: const MyDot(),
                ),
              ),
            // The best kinds, the nearest and the chosen one are drawn on top.
            for (final (_, places) in state.groups.reversed)
              for (final p in places.reversed)
                if (p != selected) _pin(p, cubit, language, scheme),
            if (selected != null)
              _pin(selected, cubit, language, scheme, chosen: true),
          ],
        ),
      ],
    );
  }

  Marker _pin(
    Place place,
    PlacesCubit cubit,
    AppLanguage language,
    ColorScheme scheme, {
    bool chosen = false,
  }) {
    final size = chosen ? 44.0 : 32.0;
    return Marker(
      key: ValueKey('pin-${place.id}'),
      point: place.at,
      width: size,
      height: size,
      child: Semantics(
        button: true,
        selected: chosen,
        label: place.nameIn(language),
        child: GestureDetector(
          onTap: () => cubit.select(place),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: chosen ? Palette.lime : scheme.surfaceContainer,
              shape: BoxShape.circle,
              border: Border.all(
                color: chosen ? Palette.ink : scheme.primary,
                width: 2,
              ),
              boxShadow: const [
                BoxShadow(color: Color(0x40000000), blurRadius: 4),
              ],
            ),
            child: Icon(
              place.kind.icon,
              size: size * .54,
              color: chosen ? Palette.ink : scheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}

/// One kind in full, or the nearest few of every kind.
class _PlacesList extends StatelessWidget {
  const _PlacesList(this.state);
  final PlacesState state;

  /// How many of each kind stand under [PlacesState.groups].
  static const _few = 3;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<PlacesCubit>();
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, height: 1.4);
    final shown = state.shown;
    final kinds = {for (final p in state.all!) p.kind};
    return ListView(
      // Another kind or area starts at the top.
      key: PageStorageKey((state.kind, state.center)),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: [
        if (state.problem != null) ...[
          const _Problem(),
          const SizedBox(height: 12),
        ],
        if (kinds.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SelectChip(
                label: tr('All'),
                selected: state.kind == null,
                onTap: () => cubit.show(null),
              ),
              for (final kind in PlaceKind.values)
                if (kinds.contains(kind) || state.kind == kind)
                  SelectChip(
                    label: tr(kind.many),
                    selected: state.kind == kind,
                    onTap: () => cubit.show(kind),
                  ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
              state.kind == null
                  ? tr(
                      'No places near here. The list covers Malaysia: choose '
                      'a town to look around.',
                    )
                  : tr('None of these near here.'),
              textAlign: TextAlign.center,
              style: muted,
            ),
          )
        else ...[
          Text(
            state.town == null
                ? tr('The nearest first, in a straight line from you.')
                : tr('The nearest first, from the centre of {town}.', {
                    'town': state.town!.name,
                  }),
            style: muted.copyWith(fontSize: 13),
          ),
          const SizedBox(height: 8),
          if (state.kind != null || kinds.length == 1)
            _rows(context, shown)
          else
            for (final (i, (kind, places)) in state.groups.indexed) ...[
              if (i > 0) const SizedBox(height: 18),
              SectionHeading(
                tr(kind.many),
                action: places.length > _few
                    ? TextButton(
                        key: ValueKey('all-${kind.name}'),
                        onPressed: () => cubit.show(kind),
                        child: Text(tr('See all')),
                      )
                    : null,
              ),
              _rows(context, places.take(_few)),
            ],
          const SizedBox(height: 14),
          Text(
            tr(
              'Meeting someone from LinguaLink? Choose a busy public place and '
              'tell a friend where you are going.',
            ),
            style: muted.copyWith(fontSize: 13),
          ),
        ],
      ],
    );
  }

  Widget _rows(BuildContext context, Iterable<Place> places) {
    final cubit = context.read<PlacesCubit>();
    final language = context.watch<LanguageCubit>().state;
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (final (i, p) in places.indexed) ...[
            if (i > 0) Divider(height: 1, color: scheme.outline),
            ListTile(
              key: ValueKey('place-${p.id}'),
              leading: Icon(p.kind.icon, color: scheme.primary),
              title: Text(p.nameIn(language)),
              subtitle: Row(
                children: [
                  if (p.wifi ?? false) ...[
                    Icon(
                      Icons.wifi_rounded,
                      size: 16,
                      color: scheme.primary,
                      semanticLabel: tr('Has Wi-Fi'),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      p.address ?? tr(p.kind.one),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              trailing: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    distanceText(state.distanceTo(p)),
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  if (p == state.shown.first)
                    Text(
                      tr('Nearest'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.primary,
                      ),
                    ),
                ],
              ),
              onTap: () => cubit.select(p),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlaceDetails extends StatelessWidget {
  const _PlaceDetails(this.place, this.metres);
  final Place place;
  final double metres;

  Future<void> _directions(BuildContext context, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await context.read<Locator>().openMap(place.at, name)) return;
    messenger.showSnackBar(
      SnackBar(content: Text(tr('No app on this phone can open the map.'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageCubit>().state;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = place.nameIn(language);
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
        ],
      ),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(name, style: theme.textTheme.titleLarge),
                      ),
                      // The sign says something else: show that too.
                      if (name != place.name)
                        Text(
                          place.name,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('Close'),
                  onPressed: () => context.read<PlacesCubit>().select(null),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            line(
              place.kind.icon,
              '${tr(place.kind.one)} · ${distanceText(metres)}',
            ),
            if (place.address case final address?)
              line(Icons.place_outlined, address),
            if (place.hours case final hours?)
              line(Icons.schedule_rounded, hoursText(hours)),
            if (place.wifi case final wifi?)
              line(
                wifi ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                wifi ? tr('Has Wi-Fi') : tr('No Wi-Fi'),
              ),
            const SizedBox(height: 18),
            PrimaryButton(
              label: tr('Get directions'),
              onPressed: () => _directions(context, name),
            ),
            const SizedBox(height: 10),
            Text(
              tr(
                'Details come from OpenStreetMap and may be out of date. '
                'Check before you go.',
              ),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

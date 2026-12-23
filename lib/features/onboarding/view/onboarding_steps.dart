import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/language/language.dart';
import '../../../core/validation/validators.dart';
import '../../../core/widgets/brand.dart';
import '../../../core/widgets/widgets.dart';
import '../../../widgets/avatar_camera.dart';
import '../../learn/course.dart';
import '../../profile/data/models.dart';
import '../bloc/onboarding_bloc.dart';
import '../bloc/onboarding_draft.dart';
import '../data/countries.dart';

class OnboardingStepView extends StatelessWidget {
  const OnboardingStepView({
    super.key,
    required this.step,
    required this.state,
    required this.editing,
  });

  final OnboardingStep step;
  final OnboardingState state;
  final bool editing;

  @override
  Widget build(BuildContext context) {
    void change(OnboardingDraft d) =>
        context.read<OnboardingBloc>().add(OnboardingDraftChanged(d));
    late final reference = state.reference!;
    return switch (step) {
      OnboardingStep.aboutYou => _AboutYou(
        draft: state.draft,
        onChanged: change,
      ),
      OnboardingStep.speak => _Languages(
        draft: state.draft,
        reference: reference,
        learning: false,
        onChanged: change,
      ),
      OnboardingStep.learn => _Languages(
        draft: state.draft,
        reference: reference,
        learning: true,
        onChanged: change,
      ),
      OnboardingStep.goals => _Goals(
        draft: state.draft,
        reference: reference,
        onChanged: change,
      ),
      OnboardingStep.interests => _Interests(
        draft: state.draft,
        reference: reference,
        onChanged: change,
      ),
      OnboardingStep.photo => _Photo(state: state, editing: editing),
    };
  }
}

// About you ------------------------------------------------------------------

class _AboutYou extends StatefulWidget {
  const _AboutYou({required this.draft, required this.onChanged});
  final OnboardingDraft draft;
  final ValueChanged<OnboardingDraft> onChanged;

  @override
  State<_AboutYou> createState() => _AboutYouState();
}

class _AboutYouState extends State<_AboutYou> {
  late final _nickname = TextEditingController(text: widget.draft.nickname);
  late final _name = TextEditingController(text: widget.draft.displayName);
  late final _bio = TextEditingController(text: widget.draft.bio);
  late final _birth = TextEditingController(
    text: widget.draft.dateOfBirth == null
        ? ''
        : displayDate(widget.draft.dateOfBirth!),
  );
  late final _country = TextEditingController(text: tr(widget.draft.country));

  @override
  void initState() {
    super.initState();
    _nickname.addListener(
      () => widget.onChanged(widget.draft.copyWith(nickname: _nickname.text)),
    );
    _name.addListener(
      () => widget.onChanged(widget.draft.copyWith(displayName: _name.text)),
    );
    _bio.addListener(
      () => widget.onChanged(widget.draft.copyWith(bio: _bio.text)),
    );
  }

  @override
  void dispose() {
    for (final c in [_nickname, _name, _bio, _birth, _country]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate:
          widget.draft.dateOfBirth ??
          DateTime(now.year - 20, now.month, now.day),
      firstDate: DateTime(now.year - 100),
      lastDate: now,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      helpText: tr('Date of birth'),
    );
    if (picked == null) return;
    _birth.text = displayDate(picked);
    widget.onChanged(widget.draft.copyWith(dateOfBirth: picked));
  }

  Future<void> _pickCountry() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _CountrySheet(),
    );
    if (picked == null) return;
    _country.text = tr(picked);
    widget.onChanged(widget.draft.copyWith(country: picked));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LabeledField(
        label: tr('Name'),
        fieldKey: const ValueKey('about-name'),
        controller: _name,
        hint: tr('Your private name'),
        textCapitalization: TextCapitalization.words,
        maxLength: 40,
        validator: Validators.displayName,
      ),
      const SizedBox(height: 18),
      LabeledField(
        label: tr('Nickname'),
        fieldKey: const ValueKey('about-nickname'),
        controller: _nickname,
        hint: tr('Shown to people you haven’t added'),
        maxLength: 24,
        validator: Validators.nickname,
        textInputAction: TextInputAction.next,
      ),
      const SizedBox(height: 18),
      LabeledField(
        label: tr('Date of birth'),
        fieldKey: const ValueKey('about-birth'),
        controller: _birth,
        hint: tr('Choose a date'),
        readOnly: true,
        onTap: _pickBirthDate,
        helper: tr('Never shown to other users.'),
        suffix: const Icon(Icons.calendar_today_outlined),
        validator: (_) => Validators.dateOfBirth(widget.draft.dateOfBirth),
      ),
      const SizedBox(height: 18),
      LabeledField(
        label: tr('Country'),
        fieldKey: const ValueKey('about-country'),
        controller: _country,
        hint: tr('Choose your country'),
        readOnly: true,
        onTap: _pickCountry,
        helper: tr('Partners see this when you match.'),
        suffix: const Icon(Icons.expand_more_rounded),
      ),
      const SizedBox(height: 18),
      LabeledField(
        label: tr('Short bio (optional)'),
        fieldKey: const ValueKey('about-bio'),
        controller: _bio,
        hint: tr(
          'For example: Nurse in KL, learning Japanese for a trip to Osaka.',
        ),
        maxLines: 3,
        maxLength: 160,
        textCapitalization: TextCapitalization.sentences,
        validator: Validators.bio,
      ),
    ],
  );
}

class _CountrySheet extends StatefulWidget {
  const _CountrySheet();
  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final matches = countries
        .where(
          (c) => '$c ${tr(c)}'.toLowerCase().contains(_query.toLowerCase()),
        )
        .toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              autofocus: true,
              decoration: InputDecoration(
                hintText: tr('Search countries'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: matches.isEmpty
                ? Center(child: Text(tr('No country matches that search.')))
                : ListView.builder(
                    itemCount: matches.length,
                    itemBuilder: (context, i) => ListTile(
                      title: Text(tr(matches[i])),
                      onTap: () => Navigator.pop(context, matches[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

// Languages -------------------------------------------------------------------

class _Languages extends StatelessWidget {
  const _Languages({
    required this.draft,
    required this.reference,
    required this.learning,
    required this.onChanged,
  });

  final OnboardingDraft draft;
  final ReferenceData reference;
  final bool learning;
  final ValueChanged<OnboardingDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final levels = learning
        ? reference.learningLevels
        : reference.speakingLevels;
    final chosen = learning ? draft.learning : draft.speaks;
    final max = learning
        ? OnboardingDraft.maxLearning
        : OnboardingDraft.maxSpoken;
    // Only languages with practice in Learn are offered for learning, and not
    // the ones the user speaks. One chosen before this rule stays until the
    // user removes it.
    bool practised(Language l) => Course.languages.containsKey(l.code);
    final languages = [
      for (final l in reference.languages)
        if (!learning ||
            !draft.speaks.containsKey(l.id) &&
                (practised(l) || chosen.containsKey(l.id)))
          l,
    ];

    void toggle(Language language) => onChanged(
      learning
          ? draft.toggleLearning(language.id, levels.first.code)
          : draft.toggleSpoken(language.id, levels.first.code),
    );

    void setLevel(Language language, String level) {
      final next = Map.of(chosen)..[language.id] = level;
      onChanged(
        learning
            ? draft.copyWith(learning: next)
            : draft.copyWith(speaks: next),
      );
    }

    final full = chosen.length >= max;
    final chosenLanguages = [
      for (final l in reference.languages)
        if (chosen.containsKey(l.id)) l,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                learning ? tr('I want to learn') : tr('I speak fluently'),
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              Text(
                tr('{n} of {max} chosen', {'n': chosen.length, 'max': max}),
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 7,
                runSpacing: 8,
                children: [
                  for (final language in languages)
                    SelectChip(
                      key: ValueKey('language-${language.code}'),
                      label: tr(language.name),
                      selected: chosen.containsKey(language.id),
                      enabled: !full,
                      onTap: () => toggle(language),
                    ),
                ],
              ),
              for (final note in [
                if (!learning && draft.learning.isNotEmpty)
                  tr(
                    'Picking a language from your learning list moves it here.',
                  ),
                if (learning && languages.isEmpty)
                  tr(
                    'You speak every language that has practice in Learn. To learn one of them, remove it from the languages you speak.',
                  ),
                if (learning)
                  for (final l in languages)
                    if (!practised(l))
                      tr(
                        '{language} has no practice in Learn. Once you remove it, you cannot choose it again.',
                        {'language': tr(l.name)},
                      ),
              ]) ...[
                const SizedBox(height: 12),
                Text(
                  note,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        for (final language in chosenLanguages) ...[
          const SizedBox(height: 18),
          SectionTitle(
            tr('My {language} level', {'language': tr(language.name)}),
          ),
          Wrap(
            spacing: 7,
            runSpacing: 8,
            children: [
              for (final l in levels)
                SelectChip(
                  key: ValueKey('level-${language.code}-${l.code}'),
                  label: tr(l.label),
                  violet: true,
                  selected: chosen[language.id] == l.code,
                  onTap: () => setLevel(language, l.code),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// Goals -----------------------------------------------------------------------

class _Goals extends StatelessWidget {
  const _Goals({
    required this.draft,
    required this.reference,
    required this.onChanged,
  });

  final OnboardingDraft draft;
  final ReferenceData reference;
  final ValueChanged<OnboardingDraft> onChanged;

  static String minutesLabel(int m) =>
      m < 60 ? tr('{n} min', {'n': m}) : tr('{n} hr', {'n': m ~/ 60});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle(tr('Why are you learning?')),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final goal in reference.goals)
            SelectChip(
              label: tr(goal.label),
              selected: draft.goals.contains(goal.slug),
              onTap: () => onChanged(draft.toggleGoal(goal.slug)),
            ),
        ],
      ),
      const SizedBox(height: 24),
      SectionTitle(tr('Weekly practice goal')),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final minutes in OnboardingDraft.weeklyGoalOptions)
            SelectChip(
              label: minutesLabel(minutes),
              selected: draft.weeklyGoalMinutes == minutes,
              onTap: () =>
                  onChanged(draft.copyWith(weeklyGoalMinutes: minutes)),
            ),
        ],
      ),
      const SizedBox(height: 24),
      SectionTitle(tr('Who do you want to practise with?')),
      for (final type in ExchangeType.values) ...[
        OptionCard(
          title: type.label,
          subtitle: type.description,
          selected: draft.exchangeType == type,
          onTap: () => onChanged(draft.copyWith(exchangeType: type)),
        ),
        const SizedBox(height: 10),
      ],
      Text(
        tr('You can change these any time from your Profile.'),
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );
}

// Interests -------------------------------------------------------------------

class _Interests extends StatelessWidget {
  const _Interests({
    required this.draft,
    required this.reference,
    required this.onChanged,
  });

  final OnboardingDraft draft;
  final ReferenceData reference;
  final ValueChanged<OnboardingDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    final count = draft.interestIds.length;
    final full = count >= OnboardingDraft.maxInterests;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('{n} chosen · pick {min} to {max}', {
            'n': count,
            'min': OnboardingDraft.minInterests,
            'max': OnboardingDraft.maxInterests,
          }),
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 10,
          children: [
            for (final interest in reference.interests)
              SelectChip(
                key: ValueKey('interest-${interest.slug}'),
                label: tr(interest.label),
                selected: draft.interestIds.contains(interest.id),
                enabled: !full,
                onTap: () => onChanged(draft.toggleInterest(interest.id)),
              ),
          ],
        ),
      ],
    );
  }
}

// Photo -----------------------------------------------------------------------

/// Holds the camera screen's result in memory instead of on the device.
class _PhotoHolder extends AvatarStore {
  @override
  Future<void> save(Uint8List? photo) async => value = photo;
}

class _Photo extends StatelessWidget {
  const _Photo({required this.state, required this.editing});
  final OnboardingState state;
  final bool editing;

  Future<void> _takePhoto(BuildContext context) async {
    final bloc = context.read<OnboardingBloc>();
    final holder = _PhotoHolder();
    try {
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => AvatarCamera(store: holder)),
      );
      if (saved == true && holder.value != null) {
        bloc.add(OnboardingPhotoChanged(holder.value));
      }
    } finally {
      holder.dispose();
    }
  }

  Future<void> _choosePhoto(BuildContext context) async {
    final bloc = context.read<OnboardingBloc>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        requestFullMetadata: false,
      );
      if (file == null) return;
      // Crop to a square and re-encode, which also drops location metadata.
      final png = await squareAvatar(await file.readAsBytes());
      bloc.add(OnboardingPhotoChanged(png));
    } on PlatformException {
      messenger.showSnackBar(
        SnackBar(content: Text(tr("Couldn't open your photos. Try again."))),
      );
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            tr("That file isn't a photo we can use. Choose a JPEG or PNG."),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final draft = state.draft;
    late final reference = state.reference!;
    final hasPhoto = state.photo != null || state.avatarUrl != null;
    String names(Map<int, String> skills) => [
      for (final e in skills.entries)
        '${tr(reference.languages.firstWhere(
              (l) => l.id == e.key,
              orElse: () => const Language(id: 0, code: '', name: '?', nativeName: '?'),
            ).name)} '
            '(${tr(reference.levelLabel(e.value))})',
    ].join(', ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: UserAvatar(
            name: draft.displayName,
            bytes: state.photo,
            url: state.avatarUrl,
            size: 132,
          ),
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () => _takePhoto(context),
          icon: const Icon(Icons.photo_camera_outlined),
          label: Text(tr('Take a photo')),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => _choosePhoto(context),
          icon: const Icon(Icons.photo_library_outlined),
          label: Text(tr('Choose from gallery')),
        ),
        if (hasPhoto)
          TextButton(
            onPressed: () => context.read<OnboardingBloc>().add(
              const OnboardingPhotoChanged(null),
            ),
            child: Text(
              tr('Remove photo'),
              style: TextStyle(color: scheme.error),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          tr('Optional. You can change it at any time.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
        if (!editing) const SizedBox(height: 24),
        if (!editing)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Ready when you are'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 10),
                _SummaryLine(tr('Speaks'), names(draft.speaks)),
                _SummaryLine(tr('Learning'), names(draft.learning)),
                _SummaryLine(
                  tr('Weekly goal'),
                  '${_Goals.minutesLabel(draft.weeklyGoalMinutes)} · '
                  '${draft.exchangeType.label}',
                ),
                _SummaryLine(
                  tr('Interests'),
                  tr('{n} chosen', {'n': draft.interestIds.length}),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      size: 18,
                      color: scheme.tertiary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr(
                          'You can leave, block or report anyone at any time.',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );
}

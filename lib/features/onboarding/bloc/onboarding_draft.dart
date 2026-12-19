import 'package:equatable/equatable.dart';

import '../../../core/language/language.dart';
import '../../../core/validation/validators.dart';
import '../../profile/data/models.dart';

/// Everything the onboarding steps collect, before it is saved.
class OnboardingDraft extends Equatable {
  const OnboardingDraft({
    this.nickname = '',
    this.displayName = '',
    this.dateOfBirth,
    this.country = '',
    this.bio = '',
    this.speaks = const {},
    this.learning = const {},
    this.goals = const {},
    this.weeklyGoalMinutes = 60,
    this.exchangeType = ExchangeType.mutual,
    this.interestIds = const {},
  });

  factory OnboardingDraft.fromProfile(Profile p) => OnboardingDraft(
    nickname: p.nickname,
    displayName: p.displayName,
    dateOfBirth: p.dateOfBirth,
    country: p.country ?? '',
    bio: p.bio,
    speaks: {for (final s in p.speaks) s.languageId: s.level},
    learning: {for (final s in p.learning) s.languageId: s.level},
    goals: p.goals.toSet(),
    weeklyGoalMinutes: p.weeklyGoalMinutes ?? 60,
    exchangeType: p.exchangeType ?? ExchangeType.mutual,
    interestIds: {for (final i in p.interests) i.id},
  );

  static const maxSpoken = 5;
  static const maxLearning = 3;
  static const minInterests = 3;
  static const maxInterests = 10;
  static const weeklyGoalOptions = [15, 30, 60, 120, 180];

  final String nickname;
  final String displayName;
  final DateTime? dateOfBirth;
  final String country;
  final String bio;

  /// Language id → level code ('native' or 'fluent').
  final Map<int, String> speaks;

  /// Language id → level code ('beginner', 'intermediate' or 'advanced').
  final Map<int, String> learning;
  final Set<String> goals;
  final int weeklyGoalMinutes;
  final ExchangeType exchangeType;
  final Set<int> interestIds;

  OnboardingDraft copyWith({
    String? nickname,
    String? displayName,
    DateTime? dateOfBirth,
    String? country,
    String? bio,
    Map<int, String>? speaks,
    Map<int, String>? learning,
    Set<String>? goals,
    int? weeklyGoalMinutes,
    ExchangeType? exchangeType,
    Set<int>? interestIds,
  }) => OnboardingDraft(
    nickname: nickname ?? this.nickname,
    displayName: displayName ?? this.displayName,
    dateOfBirth: dateOfBirth ?? this.dateOfBirth,
    country: country ?? this.country,
    bio: bio ?? this.bio,
    speaks: speaks ?? this.speaks,
    learning: learning ?? this.learning,
    goals: goals ?? this.goals,
    weeklyGoalMinutes: weeklyGoalMinutes ?? this.weeklyGoalMinutes,
    exchangeType: exchangeType ?? this.exchangeType,
    interestIds: interestIds ?? this.interestIds,
  );

  /// Speaking a language removes it from the learning list, and the reverse.
  OnboardingDraft toggleSpoken(int languageId, String defaultLevel) {
    final next = Map.of(speaks);
    if (next.remove(languageId) == null) {
      if (next.length >= maxSpoken) return this;
      next[languageId] = defaultLevel;
    }
    return copyWith(
      speaks: next,
      learning: Map.of(learning)..remove(languageId),
    );
  }

  OnboardingDraft toggleLearning(int languageId, String defaultLevel) {
    final next = Map.of(learning);
    if (next.remove(languageId) == null) {
      if (next.length >= maxLearning) return this;
      next[languageId] = defaultLevel;
    }
    return copyWith(learning: next, speaks: Map.of(speaks)..remove(languageId));
  }

  OnboardingDraft toggleInterest(int id) {
    final next = Set.of(interestIds);
    if (!next.remove(id)) {
      if (next.length >= maxInterests) return this;
      next.add(id);
    }
    return copyWith(interestIds: next);
  }

  OnboardingDraft toggleGoal(String slug) {
    final next = Set.of(goals);
    if (!next.remove(slug)) next.add(slug);
    return copyWith(goals: next);
  }

  /// What still blocks [step], or null when it is complete.
  String? problemFor(OnboardingStep step) => switch (step) {
    OnboardingStep.aboutYou =>
      Validators.displayName(displayName) ??
          Validators.nickname(nickname) ??
          Validators.dateOfBirth(dateOfBirth) ??
          (country.trim().isEmpty ? tr('Choose your country.') : null) ??
          Validators.bio(bio),
    OnboardingStep.speak =>
      speaks.isEmpty ? tr('Pick at least one language you speak.') : null,
    OnboardingStep.learn =>
      learning.isEmpty ? tr('Pick a language you want to learn.') : null,
    OnboardingStep.goals =>
      goals.isEmpty ? tr('Pick at least one goal.') : null,
    OnboardingStep.interests =>
      interestIds.length < minInterests
          ? tr('Pick at least {n} interests.', {'n': minInterests})
          : null,
    OnboardingStep.photo => null,
  };

  Map<String, dynamic> toJson() => {
    'nickname': nickname.trim(),
    'displayName': displayName.trim(),
    'dateOfBirth': dateOfBirth == null ? null : isoDate(dateOfBirth!),
    'country': country.trim(),
    'bio': bio.trim(),
    'speaks': [
      for (final e in speaks.entries) {'languageId': e.key, 'level': e.value},
    ],
    'learning': [
      for (final e in learning.entries) {'languageId': e.key, 'level': e.value},
    ],
    'goals': goals.toList(),
    'weeklyGoalMinutes': weeklyGoalMinutes,
    'exchangeType': exchangeType.code,
    'interestIds': interestIds.toList(),
  };

  @override
  List<Object?> get props => [
    nickname,
    displayName,
    dateOfBirth,
    country,
    bio,
    speaks,
    learning,
    goals,
    weeklyGoalMinutes,
    exchangeType,
    interestIds,
  ];
}

enum OnboardingStep {
  aboutYou('About you', 'Partners see your nickname instead of your name.'),
  speak(
    'Languages you speak',
    'Partners learning these can practise with you.',
  ),
  learn('Languages you want to learn', 'Pick up to 3 and set your level.'),
  goals('Your goals', 'We use these to suggest partners and missions.'),
  interests('Your interests', 'Shared topics make conversations easier.'),
  photo('Add a profile photo', 'A friendly face helps partners trust you.');

  const OnboardingStep(this._title, this._subtitle);
  final String _title, _subtitle;
  String get title => tr(_title);
  String get subtitle => tr(_subtitle);
}

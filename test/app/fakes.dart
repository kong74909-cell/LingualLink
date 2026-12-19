import 'package:flutter/foundation.dart';

import 'dart:async';

import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/features/auth/data/auth_repository.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/onboarding/bloc/onboarding_draft.dart';
import 'package:lingual_link/features/profile/data/models.dart';
import 'package:lingual_link/features/profile/data/profile_repository.dart';

const reference = ReferenceData(
  languages: [
    Language(id: 1, code: 'en', name: 'English', nativeName: 'English'),
    Language(id: 2, code: 'ms', name: 'Malay', nativeName: 'Bahasa Melayu'),
    Language(id: 5, code: 'ja', name: 'Japanese', nativeName: '日本語'),
  ],
  levels: [
    Level(code: 'beginner', label: 'Beginner', rank: 1, forSpeaking: false),
    Level(
      code: 'intermediate',
      label: 'Intermediate',
      rank: 2,
      forSpeaking: false,
    ),
    Level(code: 'advanced', label: 'Advanced', rank: 3, forSpeaking: false),
    Level(code: 'fluent', label: 'Fluent', rank: 4, forSpeaking: true),
    Level(code: 'native', label: 'Native', rank: 5, forSpeaking: true),
  ],
  interests: [
    Interest(id: 1, slug: 'travel', label: 'Travel'),
    Interest(id: 2, slug: 'food', label: 'Food'),
    Interest(id: 3, slug: 'music', label: 'Music'),
    Interest(id: 4, slug: 'anime', label: 'Anime'),
  ],
  goals: [
    Goal(slug: 'travel', label: 'Travel'),
    Goal(slug: 'career', label: 'Career'),
  ],
);

/// Sign-up and sign-in against an in-memory list of accounts.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this.confirmEmail = false, String? signedInAs})
    : _userId = signedInAs;

  @override
  final recovering = ValueNotifier(false);
  @override
  final linkFailure = ValueNotifier<AuthFailure?>(null);
  String? resetEmail, updatedPassword;
  @override
  Future<void> sendReset(String email) async {
    resetEmail = email;
  }

  @override
  Future<void> verifyReset(String email, String proof) async {
    recovering.value = true;
  }

  @override
  Future<void> changePassword(String password, {String? current}) async {
    updatedPassword = password;
    recovering.value = false;
  }

  final bool confirmEmail;
  final _changes = StreamController<String?>.broadcast();
  final accounts = <String, String>{};
  String? _userId;
  int signOuts = 0;
  Map<String, String>? lastSignUp;

  @override
  Stream<String?> get userChanges => _changes.stream;

  @override
  String? get currentUserId => _userId;

  @override
  String? get accessToken => _userId == null ? null : 'token-$_userId';

  @override
  Future<String?> refreshAccessToken() async => accessToken;

  @override
  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    required String displayName,
    required String nickname,
    required DateTime dateOfBirth,
  }) async {
    if (accounts.containsKey(email)) {
      throw const AuthFailure(AuthFailureKind.emailTaken, 'Email taken.');
    }
    accounts[email] = password;
    lastSignUp = {
      'email': email,
      'nickname': nickname,
      'displayName': displayName,
    };
    if (confirmEmail) return SignUpOutcome.confirmEmail;
    _setUser('user-1');
    return SignUpOutcome.signedIn;
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    if (accounts[email] != password) {
      throw const AuthFailure(
        AuthFailureKind.invalidCredentials,
        'Email or password is incorrect.',
      );
    }
    _setUser('user-1');
  }

  @override
  Future<void> resendConfirmation(String email) async {}

  @override
  Future<void> signOut() async {
    signOuts++;
    _setUser(null);
  }

  void _setUser(String? id) {
    _userId = id;
    _changes.add(id);
  }
}

/// Stores the profile in memory, the way the API would.
class FakeProfileRepository implements ProfileRepository {
  FakeProfileRepository({this.profile, this.fetchError, this.saveError});

  Profile? profile;
  ApiException? fetchError;
  ApiException? saveError;
  ApiException? uploadError;
  Map<String, dynamic>? savedJson;
  Uint8List? uploaded;
  int removed = 0;

  @override
  Future<ReferenceData> loadReference() async => reference;

  @override
  Future<Profile> fetchMe() async {
    if (fetchError != null) throw fetchError!;
    return profile ??
        const Profile(
          id: 'user-1',
          email: 'aina@example.com',
          nickname: 'Mochi',
          displayName: 'Aina',
          onboardingCompleted: false,
        );
  }

  @override
  Future<Profile> saveOnboarding(OnboardingDraft draft) async {
    if (saveError != null) throw saveError!;
    savedJson = draft.toJson();
    Language language(int id) =>
        reference.languages.firstWhere((l) => l.id == id);
    LanguageSkill skill(MapEntry<int, String> e) => LanguageSkill(
      languageId: e.key,
      code: language(e.key).code,
      name: language(e.key).name,
      level: e.value,
    );
    return profile = Profile(
      id: 'user-1',
      email: 'aina@example.com',
      nickname: draft.nickname.trim(),
      displayName: draft.displayName.trim(),
      dateOfBirth: draft.dateOfBirth,
      country: draft.country,
      onboardingCompleted: true,
      weeklyGoalMinutes: draft.weeklyGoalMinutes,
      exchangeType: draft.exchangeType,
      speaks: [for (final e in draft.speaks.entries) skill(e)],
      learning: [for (final e in draft.learning.entries) skill(e)],
      joinedAt: DateTime(2026, 12, 16),
      interests: reference.interests
          .where((i) => draft.interestIds.contains(i.id))
          .toList(),
      goals: draft.goals.toList(),
    );
  }

  @override
  Future<String> uploadAvatar(Uint8List png) async {
    if (uploadError != null) throw uploadError!;
    uploaded = png;
    return 'https://cdn.test/avatar.png';
  }

  @override
  Future<void> removeAvatar() async => removed++;
}

Profile completedProfile({String status = 'active'}) => Profile(
  id: 'user-1',
  email: 'aina@example.com',
  nickname: 'Mochi',
  displayName: 'Aina',
  onboardingCompleted: true,
  status: status,
  dateOfBirth: DateTime(2000, 5, 17),
  country: 'Malaysia',
  weeklyGoalMinutes: 60,
  exchangeType: ExchangeType.mutual,
  speaks: const [
    LanguageSkill(languageId: 1, code: 'en', name: 'English', level: 'native'),
  ],
  learning: const [
    LanguageSkill(
      languageId: 5,
      code: 'ja',
      name: 'Japanese',
      level: 'beginner',
    ),
  ],
  interests: reference.interests.take(3).toList(),
  goals: const ['travel'],
);

Map<String, Object> _mission(
  String id,
  String title,
  List<String> objectives,
  Map<String, Object> vocabulary, {
  String level = 'beginner',
}) => {
  'id': id,
  'kind': 'mission',
  'title': title,
  'level': level,
  'minutes': 10,
  'objectives': objectives,
  'questions': ['What would you like to talk about?'],
  'vocabulary': vocabulary,
};

Map<String, String> _word(String term, String meaning, [String reading = '']) =>
    {'term': term, 'reading': reading, 'meaning': meaning};

/// What GET /learn/missions returns, shortened from 0005_missions.sql.
LibraryData testCatalog() => {
  'missions': [
    _mission(
      'food',
      'Ordering Food at a Restaurant',
      [
        'Ask for a recommendation',
        'Order one dish and one drink',
        'Ask for the bill',
      ],
      {
        'ja': [_word('注文', 'order', 'chūmon')],
        'en': [_word('order', 'order')],
        'ms': [_word('pesanan', 'order')],
      },
    ),
    _mission(
      'directions',
      'Asking for Directions',
      [
        'Ask where the station is',
        'Give directions using two turns',
        'Confirm the route',
      ],
      {
        'ja': [_word('駅', 'station', 'eki')],
      },
    ),
    _mission('weekend', 'Weekend Plans', [
      'Describe your weekend',
      'Invite your partner to an activity',
      'Agree on a meeting time',
    ], {}),
    _mission(
      'travel',
      'Planning a Trip',
      [
        'Suggest a destination',
        'Compare two transport options',
        'Agree on a budget',
      ],
      {},
      level: 'intermediate',
    ),
    _mission(
      'opinion',
      'Debating Remote Work',
      [
        'State your view with an example',
        'Challenge an assumption politely',
        'Propose a compromise',
      ],
      {},
      level: 'advanced',
    ),
  ],
  'decks': [
    {
      'id': 'restaurant-essentials',
      'kind': 'deck',
      'title': 'Restaurant essentials',
      'level': 'beginner',
      'minutes': 5,
      'objectives': <String>[],
      'questions': <String>[],
      'vocabulary': {
        'ja': [_word('お会計', 'bill', 'okaikei')],
      },
    },
  ],
};

/// The Learn API in memory: the library plus [testCatalog].
class FakeLearnRepository implements LearnRepository {
  bool fail = false;
  final data = <String, dynamic>{
    'words': <LibraryData>[],
    'done': <String>[],
    'notes': <String, String>{},
  };

  @override
  ApiClient get api => throw UnimplementedError();

  @override
  Future<LibraryData> load() async => data;

  @override
  Future<LibraryData> missions() async => testCatalog();

  @override
  Future<LibraryData> update(LibraryData event) async {
    if (fail) throw const ApiException(ApiErrorKind.network, 'Offline');
    switch (event['type']) {
      case 'save':
        data['words'].add(event);
      case 'note':
        data['notes'][event['mission']] = event['text'];
      case 'objective':
        data['done'].add("${event['mission']}:${event['index']}");
    }
    return data;
  }
}

import 'package:flutter/foundation.dart';

import 'dart:async';

import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/features/auth/data/auth_repository.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/learn/speech.dart';
import 'package:lingual_link/features/location/member_location.dart';
import 'package:lingual_link/features/onboarding/bloc/onboarding_draft.dart';
import 'package:lingual_link/features/profile/data/models.dart';
import 'package:lingual_link/features/profile/data/profile_repository.dart';

const reference = ReferenceData(
  languages: [
    Language(id: 1, code: 'en', name: 'English', nativeName: 'English'),
    Language(id: 2, code: 'ms', name: 'Malay', nativeName: 'Bahasa Melayu'),
    Language(id: 5, code: 'ja', name: 'Japanese', nativeName: '日本語'),
    // Can be spoken, but has no practice lessons.
    Language(id: 6, code: 'ko', name: 'Korean', nativeName: '한국어'),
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

  @override
  Future<void> confirmPassword(String password) async {
    if (!accounts.containsValue(password)) {
      throw const AuthFailure(
        AuthFailureKind.invalidCredentials,
        'Email or password is incorrect.',
      );
    }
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

  /// What was sent to show to partners. Null after it was taken back.
  MemberLocation? shown;
  ApiException? locationError;

  /// How often the account was deleted, and what the API says instead.
  int deletions = 0;
  ApiException? deleteError;

  @override
  Future<void> deleteAccount() async {
    if (deleteError != null) throw deleteError!;
    deletions++;
  }

  @override
  Future<MemberLocation?> saveLocation(MemberLocation location) async {
    if (locationError != null) throw locationError!;
    return shown = MemberLocation(
      city: location.city,
      country: location.country,
      at: location.at,
      updatedAt: DateTime(2026, 12, 23),
    );
  }

  @override
  Future<void> removeLocation() async {
    if (locationError != null) throw locationError!;
    shown = null;
  }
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

/// Two small units, one in each of the first two levels.
LibraryData testCourse() {
  LibraryData unit(String id, String level, List<List<String>> words) => {
    'id': id,
    'level': level,
    'title': id == 'food' ? 'Food' : 'Travel',
    'emoji': '🍜',
    'words': [
      for (final [en, zh, pinyin, ms, ja, romaji] in words)
        {
          'emoji': '🍵',
          'en': en,
          'zh': zh,
          'zh_reading': pinyin,
          'ms': ms,
          'ja': ja,
          'ja_reading': romaji,
        },
    ],
    'sentences': [
      {
        'question': false,
        'en': 'please give me water / give me water please',
        'zh': '请 给 我 水',
        'zh_reading': 'qǐng gěi wǒ shuǐ',
        'ms': 'tolong beri saya air',
        'ja': '水 を ください',
        'ja_reading': 'mizu o kudasai',
      },
    ],
  };
  return {
    'units': [
      unit('food', 'beginner', [
        ['water', '水', 'shuǐ', 'air', '水', 'mizu'],
        ['rice', '米饭', 'mǐfàn', 'nasi', 'ご飯', 'gohan'],
        ['bread', '面包', 'miànbāo', 'roti', 'パン', 'pan'],
        ['egg', '鸡蛋', 'jīdàn', 'telur', '卵', 'tamago'],
      ]),
      unit('travel', 'intermediate', [
        ['train', '火车', 'huǒchē', 'kereta api', '電車', 'densha'],
        ['map', '地图', 'dìtú', 'peta', '地図', 'chizu'],
        ['ticket', '票', 'piào', 'tiket', '切符', 'kippu'],
        ['bus', '巴士', 'bāshì', 'bas', 'バス', 'basu'],
      ]),
    ],
  };
}

/// Records a lesson as the API does (backend/src/course.js).
void finishTestLesson(LibraryData data, LibraryData event) {
  final key = event['lesson'] as String;
  final mistakes = event['mistakes'] as int;
  final [code, _, number] = key.split(':');
  final lessons = data['lessons'] ??= <String, int>{};
  final again = (lessons as Map).containsKey(key);
  final xp = again ? 5 : (number == '4' ? 20 : 10) + (mistakes == 0 ? 5 : 0);
  lessons[key] = mistakes == 0 ? 3 : (mistakes <= 2 ? 2 : 1);
  final total = (data['xp'] ??= <String, int>{}) as Map;
  total[code] = (total[code] ?? 0) + xp;
  final now = DateTime.now();
  final today = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).toIso8601String().substring(0, 10);
  final day = ((data['study'] ??= <String, dynamic>{}) as Map)[today] ??= {
    'xp': 0,
    'lessons': 0,
    'perfect': 0,
  };
  day['xp'] += xp;
  day['lessons'] += 1;
  if (mistakes == 0) day['perfect'] += 1;
  ((data['days'] ??= <String, int>{}) as Map)[today] ??= 0;
}

/// Records words that were said as the API does (backend/src/course.js).
void sayTestWords(LibraryData data, LibraryData event) {
  final unit = event['unit'] as String;
  final spoken = (data['spoken'] ??= <String, dynamic>{}) as Map;
  final before = (spoken[unit] ?? const []) as List;
  final fresh = [
    for (final w in event['words'] as List)
      if (!before.contains(w)) w,
  ];
  spoken[unit] = [...before, ...fresh];
  final xp = (data['xp'] ??= <String, int>{}) as Map;
  final code = unit.split(':').first;
  xp[code] = (xp[code] ?? 0) + fresh.length;
  final today = DateTime.now().toIso8601String().substring(0, 10);
  final day = ((data['study'] ??= <String, dynamic>{}) as Map)[today] ??= {
    'xp': 0,
    'lessons': 0,
    'perfect': 0,
  };
  day['xp'] += fresh.length;
  ((data['days'] ??= <String, int>{}) as Map)[today] ??= 0;
}

/// A phone that hears what the test puts in [hears]: a list of texts, or a
/// [SpeechProblem]. It hears nothing when the list is empty.
class FakeSpeech implements Speech {
  final said = <({String text, String code, bool slowly})>[];
  final hears = <Object>[];
  bool hasVoice = true;
  int listens = 0;

  /// Set to keep listening until it completes.
  Completer<void>? hold;

  @override
  Future<bool> say(String text, String code, {bool slowly = false}) async {
    said.add((text: text, code: code, slowly: slowly));
    return hasVoice;
  }

  @override
  Future<List<String>> listen(
    String code, {
    void Function(double)? onLevel,
  }) async {
    listens++;
    onLevel?.call(.5);
    if (hold != null) await hold!.future;
    final next = hears.isEmpty ? const <String>[] : hears.removeAt(0);
    if (next is SpeechProblem) throw SpeechException(next);
    return next as List<String>;
  }

  @override
  Future<void> finish() async {
    if (hold?.isCompleted == false) hold!.complete();
  }

  @override
  Future<void> stop() async {}
}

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

  /// Set to make only the practice lessons fail to load.
  bool failCourse = false;
  @override
  Future<LibraryData> course() async {
    if (failCourse) throw const ApiException(ApiErrorKind.server, 'No lessons');
    return testCourse();
  }

  /// Every finished lesson that was sent, the failed ones included.
  final attempts = <LibraryData>[];

  @override
  Future<LibraryData> update(LibraryData event, {String? day}) async {
    if (event['type'] == 'lesson') attempts.add(event);
    if (fail) throw const ApiException(ApiErrorKind.network, 'Offline');
    switch (event['type']) {
      case 'save':
        data['words'].add(event);
      case 'note':
        data['notes'][event['mission']] = event['text'];
      case 'objective':
        data['done'].add("${event['mission']}:${event['index']}");
      case 'remove':
        data['words'].removeWhere((w) => w['term'] == event['term']);
      case 'lesson':
        finishTestLesson(data, event);
      case 'spoken':
        sayTestWords(data, event);
    }
    return data;
  }
}

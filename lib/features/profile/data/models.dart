import 'package:equatable/equatable.dart';

import '../../../core/language/language.dart';
import '../../../core/validation/validators.dart';
import '../../location/member_location.dart';

class Language extends Equatable {
  const Language({
    required this.id,
    required this.code,
    required this.name,
    required this.nativeName,
  });

  factory Language.fromJson(Map<String, dynamic> j) => Language(
    id: j['id'] as int,
    code: j['code'] as String,
    name: j['name'] as String,
    nativeName: (j['nativeName'] ?? j['name']) as String,
  );

  final int id;
  final String code;
  final String name;
  final String nativeName;

  @override
  List<Object?> get props => [id, code, name, nativeName];
}

class Level extends Equatable {
  const Level({
    required this.code,
    required this.label,
    required this.rank,
    required this.forSpeaking,
  });

  factory Level.fromJson(Map<String, dynamic> j) => Level(
    code: j['code'] as String,
    label: j['label'] as String,
    rank: j['rank'] as int,
    forSpeaking: j['kind'] == 'speaking',
  );

  final String code;
  final String label;
  final int rank;
  final bool forSpeaking;

  @override
  List<Object?> get props => [code, label, rank, forSpeaking];
}

class Interest extends Equatable {
  const Interest({required this.id, required this.slug, required this.label});

  factory Interest.fromJson(Map<String, dynamic> j) => Interest(
    id: j['id'] as int,
    slug: j['slug'] as String,
    label: j['label'] as String,
  );

  Map<String, Object?> toJson() => {'id': id, 'slug': slug, 'label': label};

  final int id;
  final String slug;
  final String label;

  @override
  List<Object?> get props => [id, slug, label];
}

class Goal extends Equatable {
  const Goal({required this.slug, required this.label});

  factory Goal.fromJson(Map<String, dynamic> j) =>
      Goal(slug: j['slug'] as String, label: j['label'] as String);

  final String slug;
  final String label;

  @override
  List<Object?> get props => [slug, label];
}

/// The lists the onboarding and profile forms choose from.
class ReferenceData extends Equatable {
  const ReferenceData({
    required this.languages,
    required this.levels,
    required this.interests,
    required this.goals,
  });

  factory ReferenceData.fromJson(Map<String, dynamic> j) => ReferenceData(
    languages: [for (final l in j['languages'] as List) Language.fromJson(l)],
    levels: [for (final l in j['levels'] as List) Level.fromJson(l)],
    interests: [for (final i in j['interests'] as List) Interest.fromJson(i)],
    goals: [for (final g in j['goals'] as List) Goal.fromJson(g)],
  );

  final List<Language> languages;
  final List<Level> levels;
  final List<Interest> interests;
  final List<Goal> goals;

  List<Level> get speakingLevels =>
      levels.where((l) => l.forSpeaking).toList()
        ..sort((a, b) => b.rank.compareTo(a.rank));
  List<Level> get learningLevels =>
      levels.where((l) => !l.forSpeaking).toList()
        ..sort((a, b) => a.rank.compareTo(b.rank));

  String levelLabel(String code) =>
      levels.where((l) => l.code == code).firstOrNull?.label ?? code;

  @override
  List<Object?> get props => [languages, levels, interests, goals];
}

/// "beginner" -> "Beginner", in the app's language. Level codes match their
/// labels.
String levelName(String code) =>
    code.isEmpty ? code : tr(code[0].toUpperCase() + code.substring(1));

class LanguageSkill extends Equatable {
  const LanguageSkill({
    required this.languageId,
    required this.name,
    required this.level,
    this.code = '',
  });

  factory LanguageSkill.fromJson(Map<String, dynamic> j) => LanguageSkill(
    languageId: j['languageId'] as int,
    code: (j['code'] as String?) ?? '',
    name: j['name'] as String,
    level: j['level'] as String,
  );

  Map<String, Object?> toJson() => {
    'languageId': languageId,
    'code': code,
    'name': name,
    'level': level,
  };

  final int languageId;

  /// ISO 639-1 code such as "ja". Empty when the server did not send one.
  final String code;
  final String name;
  final String level;

  @override
  List<Object?> get props => [languageId, code, name, level];
}

enum ExchangeType {
  oneWay('one_way', 'One-way practice', 'Practise with a fluent speaker.'),
  mutual(
    'mutual',
    'Mutual exchange',
    'Take turns: 5 minutes in each language.',
  ),
  fellow('fellow', 'Fellow learner', 'Practise with someone learning too.'),
  any('any', 'Open to all', 'Match me with whoever is available.');

  const ExchangeType(this.code, this._label, this._description);
  final String code;
  final String _label, _description;
  String get label => tr(_label);
  String get description => tr(_description);

  static ExchangeType? fromCode(String? code) =>
      values.where((t) => t.code == code).firstOrNull;
}

class Profile extends Equatable {
  const Profile({
    required this.id,
    required this.email,
    this.nickname = '',
    required this.displayName,
    required this.onboardingCompleted,
    this.dateOfBirth,
    this.country,
    this.location,
    this.bio = '',
    this.avatarUrl,
    this.role = 'user',
    this.status = 'active',
    this.weeklyGoalMinutes,
    this.exchangeType,
    this.speaks = const [],
    this.learning = const [],
    this.interests = const [],
    this.goals = const [],
    this.joinedAt,
  });

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    id: j['id'] as String,
    email: j['email'] as String?,
    nickname: j['nickname'] as String? ?? '',
    displayName: (j['displayName'] as String?) ?? '',
    dateOfBirth: parseIsoDate(j['dateOfBirth'] as String?),
    country: j['country'] as String?,
    location: MemberLocation.fromJson(j['location']),
    bio: (j['bio'] as String?) ?? '',
    avatarUrl: j['avatarUrl'] as String?,
    role: (j['role'] as String?) ?? 'user',
    status: (j['status'] as String?) ?? 'active',
    weeklyGoalMinutes: j['weeklyGoalMinutes'] as int?,
    exchangeType: ExchangeType.fromCode(j['exchangeType'] as String?),
    onboardingCompleted: j['onboardingCompleted'] == true,
    speaks: [
      for (final s in (j['speaks'] as List?) ?? const [])
        LanguageSkill.fromJson(s as Map<String, dynamic>),
    ],
    learning: [
      for (final s in (j['learning'] as List?) ?? const [])
        LanguageSkill.fromJson(s as Map<String, dynamic>),
    ],
    interests: [
      for (final i in (j['interests'] as List?) ?? const [])
        Interest.fromJson(i as Map<String, dynamic>),
    ],
    goals: [for (final g in (j['goals'] as List?) ?? const []) g as String],
    joinedAt: DateTime.tryParse((j['joinedAt'] as String?) ?? ''),
  );

  /// As the API sends it, to keep it on the phone.
  Map<String, Object?> toJson() => {
    'id': id,
    'email': email,
    'nickname': nickname,
    'displayName': displayName,
    'dateOfBirth': dateOfBirth == null ? null : isoDate(dateOfBirth!),
    'country': country,
    'location': location == null
        ? null
        : {
            ...location!.toJson(),
            'updatedAt': location!.updatedAt?.toIso8601String(),
          },
    'bio': bio,
    'avatarUrl': avatarUrl,
    'role': role,
    'status': status,
    'weeklyGoalMinutes': weeklyGoalMinutes,
    'exchangeType': exchangeType?.code,
    'onboardingCompleted': onboardingCompleted,
    'speaks': [for (final s in speaks) s.toJson()],
    'learning': [for (final s in learning) s.toJson()],
    'interests': [for (final i in interests) i.toJson()],
    'goals': goals,
    'joinedAt': joinedAt?.toIso8601String(),
  };

  final String id;
  final String? email;
  final String nickname;
  final String displayName;
  final DateTime? dateOfBirth;
  final String? country;

  /// The city partners see, or null while the member does not show one.
  final MemberLocation? location;
  final String bio;
  final String? avatarUrl;
  final String role;
  final String status;
  final int? weeklyGoalMinutes;
  final ExchangeType? exchangeType;
  final bool onboardingCompleted;
  final List<LanguageSkill> speaks;
  final List<LanguageSkill> learning;
  final List<Interest> interests;
  final List<String> goals;

  /// When the account was created.
  final DateTime? joinedAt;

  bool get isSuspended => status == 'suspended';

  Profile withAvatar(String? url) => _copy(avatarUrl: url, location: location);

  Profile withLocation(MemberLocation? location) =>
      _copy(avatarUrl: avatarUrl, location: location);

  Profile _copy({
    required String? avatarUrl,
    required MemberLocation? location,
  }) => Profile(
    id: id,
    email: email,
    nickname: nickname,
    displayName: displayName,
    dateOfBirth: dateOfBirth,
    country: country,
    location: location,
    bio: bio,
    avatarUrl: avatarUrl,
    role: role,
    status: status,
    weeklyGoalMinutes: weeklyGoalMinutes,
    exchangeType: exchangeType,
    onboardingCompleted: onboardingCompleted,
    speaks: speaks,
    learning: learning,
    interests: interests,
    goals: goals,
    joinedAt: joinedAt,
  );

  @override
  List<Object?> get props => [
    id,
    email,
    nickname,
    displayName,
    dateOfBirth,
    country,
    location,
    bio,
    avatarUrl,
    role,
    status,
    weeklyGoalMinutes,
    exchangeType,
    onboardingCompleted,
    speaks,
    learning,
    interests,
    goals,
    joinedAt,
  ];
}

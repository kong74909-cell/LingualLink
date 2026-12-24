import '../language/language.dart';

/// Form checks shared by sign-up, login, onboarding and settings.
/// Each returns an error message, or null when the value is fine.
/// The API repeats the same checks, so the app is not the only guard.
abstract final class Validators {
  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  static String? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return tr('Enter your email.');
    if (!_email.hasMatch(v)) {
      return tr('Enter a valid email, like name@example.com.');
    }
    return null;
  }

  static String? loginPassword(String? value) =>
      (value ?? '').isEmpty ? tr('Enter your password.') : null;

  static String? newPassword(String? value) {
    final v = value ?? '';
    if (v.length < 8) return tr('Use at least 8 characters.');
    if (v.length > 72) return tr('Use 72 characters or fewer.');
    if (!RegExp('[A-Za-z]').hasMatch(v) || !RegExp('[0-9]').hasMatch(v)) {
      return tr('Use both letters and numbers.');
    }
    return null;
  }

  static String? Function(String?) confirmPassword(
    String Function() original,
  ) =>
      (value) => value == original() ? null : tr('The passwords do not match.');

  static String? nickname(String? value) {
    final name = value?.trim() ?? '';
    if (!RegExp(r'[\p{L}\p{N}\p{S}]', unicode: true).hasMatch(name)) {
      return tr('Enter a nickname.');
    }
    if (name.length > 24) return tr('Keep your nickname to 24 characters.');
    return null;
  }

  static String? displayName(String? value) {
    final v = value?.trim() ?? '';
    if (v.length < 2) return tr('Your name needs at least 2 characters.');
    if (v.length > 40) return tr('Keep your name to 40 characters.');
    return null;
  }

  static String? bio(String? value) => (value ?? '').trim().length > 160
      ? tr('Keep your bio to 160 characters.')
      : null;

  static String? dateOfBirth(DateTime? value, {DateTime? today}) {
    if (value == null) return tr('Enter your date of birth.');
    final age = ageOn(value, today ?? DateTime.now());
    if (age < 18) return tr('You must be 18 or older to use LinguaLink.');
    if (age > 120) return tr('Check the date of birth.');
    return null;
  }

  static int ageOn(DateTime birth, DateTime today) {
    var age = today.year - birth.year;
    if (today.month < birth.month ||
        (today.month == birth.month && today.day < birth.day)) {
      age--;
    }
    return age;
  }
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// 2000-05-17
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// 17 May 2000
String displayDate(DateTime d) => _date(tr('{day} {month} {year}'), d);

/// 17 May 2000, also on pages that are always in English.
String englishDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// 17 May
String displayDay(DateTime d) => _date(tr('{day} {month}'), d);

/// May 2000
String displayMonth(DateTime d) => _date(tr('{month} {year}'), d);

String _date(String pattern, DateTime d) => tr(pattern, {
  'day': d.day,
  'month': tr(_months[d.month - 1]),
  'year': d.year,
});

DateTime? parseIsoDate(String? value) {
  if (value == null) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(value);
  if (match == null) return null;
  return DateTime(
    int.parse(match[1]!),
    int.parse(match[2]!),
    int.parse(match[3]!),
  );
}

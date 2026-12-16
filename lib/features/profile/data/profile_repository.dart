import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../../onboarding/bloc/onboarding_draft.dart';
import 'models.dart';

abstract interface class ProfileRepository {
  Future<ReferenceData> loadReference();
  Future<Profile> fetchMe();
  Future<Profile> saveOnboarding(OnboardingDraft draft);

  /// Uploads a PNG profile photo and returns its public URL.
  Future<String> uploadAvatar(Uint8List png);
  Future<void> removeAvatar();
}

class ApiProfileRepository implements ProfileRepository {
  ApiProfileRepository(this._api);
  final ApiClient _api;
  ReferenceData? _reference;

  @override
  Future<ReferenceData> loadReference() async =>
      _reference ??= ReferenceData.fromJson(
        await _api.get('reference') as Map<String, dynamic>,
      );

  @override
  Future<Profile> fetchMe() async =>
      Profile.fromJson(await _api.get('users/me') as Map<String, dynamic>);

  @override
  Future<Profile> saveOnboarding(OnboardingDraft draft) async =>
      Profile.fromJson(
        await _api.put('users/me/onboarding', draft.toJson())
            as Map<String, dynamic>,
      );

  @override
  Future<String> uploadAvatar(Uint8List png) async {
    final body = await _api.uploadImage(
      'users/me/avatar',
      field: 'avatar',
      bytes: png,
      filename: 'avatar.png',
      mimeSubtype: 'png',
    );
    return (body as Map<String, dynamic>)['avatarUrl'] as String;
  }

  @override
  Future<void> removeAvatar() => _api.delete('users/me/avatar');
}

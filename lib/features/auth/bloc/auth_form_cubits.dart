import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/auth_repository.dart';

enum FormStatus { idle, submitting, failure, done }

class AuthFormState extends Equatable {
  const AuthFormState({
    this.status = FormStatus.idle,
    this.failure,
    this.info,
    this.outcome,
  });

  final FormStatus status;
  final AuthFailure? failure;

  /// A neutral message, such as "We sent a new link".
  final String? info;
  final SignUpOutcome? outcome;

  bool get submitting => status == FormStatus.submitting;

  @override
  List<Object?> get props => [
    status,
    failure?.kind,
    failure?.message,
    info,
    outcome,
  ];
}

class LoginCubit extends Cubit<AuthFormState> {
  LoginCubit(this._auth) : super(const AuthFormState());
  final AuthRepository _auth;

  Future<void> submit({required String email, required String password}) async {
    if (state.submitting) return;
    emit(const AuthFormState(status: FormStatus.submitting));
    try {
      await _auth.signIn(email: email, password: password);
      // The session cubit hears about the sign-in and moves the app on.
      emit(const AuthFormState(status: FormStatus.done));
    } on AuthFailure catch (failure) {
      emit(AuthFormState(status: FormStatus.failure, failure: failure));
    }
  }

  Future<void> resendConfirmation(String email) async {
    try {
      await _auth.resendConfirmation(email);
      emit(
        AuthFormState(
          info: 'We sent a new confirmation link to ${email.trim()}.',
        ),
      );
    } on AuthFailure catch (failure) {
      emit(AuthFormState(status: FormStatus.failure, failure: failure));
    }
  }
}

class RegisterCubit extends Cubit<AuthFormState> {
  RegisterCubit(this._auth) : super(const AuthFormState());
  final AuthRepository _auth;

  Future<void> submit({
    required String displayName,
    required String nickname,
    required String email,
    required String password,
    required DateTime dateOfBirth,
  }) async {
    if (state.submitting) return;
    emit(const AuthFormState(status: FormStatus.submitting));
    try {
      final outcome = await _auth.signUp(
        email: email,
        password: password,
        displayName: displayName,
        nickname: nickname.trim(),
        dateOfBirth: dateOfBirth,
      );
      emit(AuthFormState(status: FormStatus.done, outcome: outcome));
    } on AuthFailure catch (failure) {
      emit(AuthFormState(status: FormStatus.failure, failure: failure));
    }
  }
}

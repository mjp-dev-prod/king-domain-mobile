import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/debug_log.dart';
import '../../data/api_client.dart';
import '../../data/token_store.dart';
import 'push_service.dart';

/// Mirrors king-domain-backend's publicUser() shape (src/user/routes.js).
class AuthUser {
  final String id;
  final String email;
  final String role; // 'talent' | 'client'
  final String fullName;
  final bool emailVerified;
  /// The permanent public link to the profile photo, or null (initials are shown instead).
  final String? photoUrl;

  /// Education is Student and a school email was confirmed in the last 12 months (the server decides).
  final bool studentConfirmed;

  const AuthUser({
    required this.id,
    required this.email,
    required this.role,
    required this.fullName,
    required this.emailVerified,
    this.photoUrl,
    this.studentConfirmed = false,
  });

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      id: json['id'] as String,
      email: json['email'] as String,
      role: json['role'] as String,
      fullName: json['fullName'] as String,
      emailVerified: json['emailVerified'] as bool? ?? false,
      photoUrl: json['photoUrl'] as String?,
      studentConfirmed: json['studentConfirmed'] as bool? ?? false,
    );
  }
}

class AuthState {
  final AuthUser? user;
  final bool loading;

  /// A saved sign-in could not be checked because the server did not answer (asleep, or no connection). The sign-in is
  /// kept, not thrown away: the app says so and offers Try again.
  final bool unreachable;

  const AuthState({this.user, this.loading = true, this.unreachable = false});

  AuthState copyWith({AuthUser? user, bool? loading, bool clearUser = false}) {
    return AuthState(
      user: clearUser ? null : (user ?? this.user),
      loading: loading ?? this.loading,
    );
  }
}

/// Sends a sign-in or sign-up with room for a sleeping server to wake ([wakeTimeout]), and once more if the connection
/// failed outright before the wait was up (a server still starting can drop the first connection). A request that
/// waited the whole time is not sent again: the person is told and can try again themselves.
Future<dynamic> postWaking(String path, Map<String, dynamic> body) async {
  final started = DateTime.now();
  try {
    return await ApiClient.instance.post(path, body: body, timeout: wakeTimeout);
  } on ApiException catch (e) {
    final waited = DateTime.now().difference(started);
    if (e.status != 0 || waited >= wakeTimeout - const Duration(seconds: 1)) rethrow;
    kdLog('auth', '$path: no connection after ${waited.inMilliseconds} ms, trying once more');
    return ApiClient.instance.post(path, body: body, timeout: wakeTimeout - waited);
  }
}

/// Real auth, replacing the previous "any valid-looking input proceeds"
/// mock in login_screen.dart/sign_up_screen.dart. Talks to
/// king-domain-backend's /users routes (Sprint 1) directly — see
/// docs/research/BACKEND_SPRINT_PLAN.md.
class AuthNotifier extends Notifier<AuthState> {
  @override
  AuthState build() {
    _restoreSession();
    return const AuthState(loading: true);
  }

  /// Checks the saved sign-in again after "Could not reach the server".
  Future<void> retryRestore() async {
    state = const AuthState(loading: true);
    await _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      final token = await TokenStore.instance.getAccessToken();
      if (token == null) {
        state = const AuthState(loading: false);
        // Nobody signed in: start waking the server while they read Welcome, so signing in is quick.
        unawaited(ApiClient.instance.wakeUp());
        return;
      }
      // The first request after the app starts: ApiClient gives it the wake-up time (75 s).
      final data = await ApiClient.instance.get('/users/me');
      state = AuthState(user: AuthUser.fromJson(data['user'] as Map<String, dynamic>), loading: false);
    } catch (e) {
      if (e is ApiException && e.status == 0) {
        // No answer is not a bad sign-in: keep it, and let the person try again (it used to sign them out).
        kdLog('auth', 'restore: server did not answer (status ${e.status}), sign-in kept');
        state = const AuthState(loading: false, unreachable: true);
        return;
      }
      kdLog('auth', 'restore failed (${e is ApiException ? 'status ${e.status}' : e.runtimeType}), signed out');
      // Covers both an expired/invalid token (no way to refresh) and secure
      // storage being unavailable (e.g. no platform channel, as in widget
      // tests) — either way, fail into "not signed in" rather than hanging.
      try {
        await TokenStore.instance.clear();
      } catch (_) {
        // Storage itself may be what's unavailable — nothing to clean up.
      }
      state = const AuthState(loading: false);
    }
  }

  Future<void> signUp({
    required String email,
    required String password,
    required String role,
    required String fullName,
  }) async {
    final data = await postWaking('/users/signup', {'email': email, 'password': password, 'role': role, 'fullName': fullName});
    await TokenStore.instance.setTokens(
      accessToken: data['accessToken'] as String,
      refreshToken: data['refreshToken'] as String,
    );
    state = AuthState(user: AuthUser.fromJson(data['user'] as Map<String, dynamic>), loading: false);
  }

  Future<void> login({required String email, required String password}) async {
    final data = await postWaking('/users/login', {'email': email, 'password': password});
    await TokenStore.instance.setTokens(
      accessToken: data['accessToken'] as String,
      refreshToken: data['refreshToken'] as String,
    );
    state = AuthState(user: AuthUser.fromJson(data['user'] as Map<String, dynamic>), loading: false);
  }

  Future<void> verifyEmail(String code) async {
    final data = await ApiClient.instance.post('/users/verify-email', body: {'code': code});
    state = state.copyWith(user: AuthUser.fromJson(data['user'] as Map<String, dynamic>));
  }

  Future<void> resendCode() => ApiClient.instance.post('/users/resend-code');

  /// The server replies the same way whether or not an account exists for
  /// [email], so success here never confirms that one does.
  Future<void> requestPasswordReset(String email) =>
      ApiClient.instance.post('/users/auth/forgot-password', body: {'email': email});

  /// Signs the account out everywhere server-side; the user then signs in
  /// with the new password — no automatic login.
  Future<void> resetPassword({required String email, required String code, required String newPassword}) =>
      ApiClient.instance.post(
        '/users/auth/reset-password',
        body: {'email': email, 'code': code, 'newPassword': newPassword},
      );

  Future<void> logout() async {
    // First, while the sign-in still works: take this phone off the account, so the next person on it
    // never receives this person's pushes. Best-effort and silent (PushService never throws).
    try {
      await ref.read(pushServiceProvider).unregister();
    } catch (_) {}
    final refreshToken = await TokenStore.instance.getRefreshToken();
    try {
      await ApiClient.instance.post('/users/auth/logout', body: {'refreshToken': refreshToken});
    } catch (_) {
      // Logging out locally still matters even if the network call fails.
    }
    await TokenStore.instance.clear();
    state = const AuthState(loading: false);
  }

  /// Sets (or replaces) the signed-in person's profile photo. The server checks the file and
  /// answers with the updated user; a refusal throws an ApiException with its reason.
  Future<void> setPhoto(List<int> bytes, String fileName) async {
    final data = await ApiClient.instance.putMultipart('/users/me/photo', fileBytes: bytes, fileName: fileName);
    state = state.copyWith(user: AuthUser.fromJson(data['user'] as Map<String, dynamic>));
  }

  /// Asks the server to delete this account, proving it with the password. Only the request: when it
  /// succeeds the caller closes its sheet and then calls [logout], which clears this phone's tokens
  /// (its own server call finds the session already gone, and is ignored). A refusal throws an
  /// ApiException: 403 `wrong_password`, or 409 `active_contracts` with the jobs in `data`.
  Future<void> deleteAccount(String password) =>
      ApiClient.instance.delete('/users/me', body: {'password': password});

  Future<void> removePhoto() async {
    final data = await ApiClient.instance.delete('/users/me/photo');
    state = state.copyWith(user: AuthUser.fromJson(data['user'] as Map<String, dynamic>));
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

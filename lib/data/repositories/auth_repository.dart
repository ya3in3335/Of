import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';
import '../../core/errors/app_exception.dart';
import '../models/profile.dart';

class AuthRepository {
  AuthRepository(this._client);

  final SupabaseClient _client;

  GoTrueClient get _auth => _client.auth;

  Session? get currentSession => _auth.currentSession;
  User? get currentUser => _auth.currentUser;
  Stream<AuthState> get authStateChanges => _auth.onAuthStateChange;

  /// Staff log in with a username; the matching Auth email is
  /// `username@LOGIN_DOMAIN`. A full email is accepted too (bootstrap admin).
  static String emailFor(String identifier) {
    final id = identifier.trim().toLowerCase();
    return id.contains('@') ? id : '$id@${AppConfig.loginDomain}';
  }

  Future<void> signIn({required String identifier, required String password}) async {
    try {
      await _auth.signInWithPassword(email: emailFor(identifier), password: password);
    } catch (e) {
      throw AppException.from(e);
    }
  }

  /// Creates an account with the person's own email. It is born pending: the
  /// database refuses it every row until an administrator approves it, so
  /// nothing here hands out access.
  Future<void> signUp({required String email, required String password, required String fullName}) async {
    try {
      await _auth.signUp(
        email: email.trim().toLowerCase(),
        password: password,
        data: {'full_name': fullName.trim()},
      );
    } catch (e) {
      throw AppException.from(e);
    }
  }

  /// Signs in with the Android account picker: no browser, no deep link back.
  /// Google returns an ID token here and Supabase exchanges it for a session
  /// before this future completes, so the caller gets a real answer.
  ///
  /// A Google account the directory has never seen lands pending, like any
  /// other sign-up; one whose address already belongs to a confirmed account
  /// signs into that account.
  ///
  /// Returns false when the person backed out of the picker, which is not an
  /// error and should leave the screen as it was.
  Future<bool> signInWithGoogle() async {
    try {
      final google = GoogleSignIn(
        // Ask Google for a token minted for the Supabase project's web client,
        // which is the audience Supabase checks.
        serverClientId: AppConfig.googleWebClientId,
        scopes: const ['email', 'profile'],
      );
      // Leave no stale account selected from a previous attempt.
      await google.signOut();
      final account = await google.signIn();
      if (account == null) return false;

      final auth = await account.authentication;
      final idToken = auth.idToken;
      if (idToken == null) {
        throw const AppException(
          AppErrorKind.unknown,
          'Google returned no ID token. Check that the Android OAuth client '
          'matches this build\'s signing certificate.',
        );
      }
      await _auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: auth.accessToken,
      );
      return true;
    } catch (e) {
      throw AppException.from(e);
    }
  }

  /// The caller's own approval state. The only call a pending account can make.
  Future<AccountStatus?> myAccountStatus() async {
    try {
      final json = await _client.rpc('my_account_status');
      if (json == null) return null;
      return AccountStatus.fromJson(Map<String, dynamic>.from(json as Map));
    } catch (e) {
      throw AppException.from(e);
    }
  }

  Future<void> signOut() async {
    try {
      await _auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // Local sign-out always clears the stored session, even offline.
    }
  }

  /// The caller's profile if it is active; null means the account was
  /// deactivated (or never provisioned) and the app must sign out.
  Future<Profile?> fetchActiveProfile() async {
    try {
      final rows = await _client.rpc('current_profile') as List;
      if (rows.isEmpty) return null;
      return Profile.fromJson(Map<String, dynamic>.from(rows.first as Map));
    } catch (e) {
      throw AppException.from(e);
    }
  }

  /// Verifies the current password before setting a new one.
  Future<void> changePassword({required String currentPassword, required String newPassword}) async {
    final email = currentUser?.email;
    if (email == null) throw const AppException(AppErrorKind.sessionExpired);
    try {
      await _auth.signInWithPassword(email: email, password: currentPassword);
    } catch (e) {
      final err = AppException.from(e);
      throw err.kind == AppErrorKind.invalidCredentials ? const AppException(AppErrorKind.invalidCredentials) : err;
    }
    try {
      await _auth.updateUser(UserAttributes(password: newPassword));
    } catch (e) {
      throw AppException.from(e);
    }
  }

  Future<void> updateOwnProfile({required String fullName, String? phone}) async {
    try {
      await _client.rpc('update_own_profile', params: {'p_full_name': fullName, 'p_phone': phone});
    } catch (e) {
      throw AppException.from(e);
    }
  }
}

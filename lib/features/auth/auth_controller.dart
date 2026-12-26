import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;
import 'package:supabase_flutter/supabase_flutter.dart' as sb show AuthState;

import '../../core/config/app_config.dart';
import '../../core/errors/app_exception.dart';
import '../../core/preferences.dart';
import '../../core/providers.dart';
import '../../data/models/profile.dart';
import '../../data/repositories/auth_repository.dart';

enum AuthPhase {
  initializing,
  signedOut,

  /// Signed in to Auth, but the account is still at the door: either waiting
  /// for an administrator to review the sign-up, or refused. It can read
  /// nothing but its own status.
  awaitingApproval,
  signedIn,
}

class AuthState {
  const AuthState._(this.phase, {this.profile, this.account, this.signOutReason, this.verified = true});

  const AuthState.initializing() : this._(AuthPhase.initializing);
  const AuthState.signedOut([AppErrorKind? reason]) : this._(AuthPhase.signedOut, signOutReason: reason);
  const AuthState.awaitingApproval(AccountStatus account)
    : this._(AuthPhase.awaitingApproval, account: account);
  const AuthState.signedIn(Profile profile, {bool verified = true})
    : this._(AuthPhase.signedIn, profile: profile, verified: verified);

  final AuthPhase phase;
  final Profile? profile;

  /// Set only while the account waits at the door.
  final AccountStatus? account;

  /// Why the user was signed out without asking (session expired, account disabled).
  final AppErrorKind? signOutReason;

  /// False when the profile comes from the device (started offline); it is
  /// re-checked with the server as soon as the network is back.
  final bool verified;

  bool get isAdmin => profile?.isAdmin ?? false;
}

class AuthController extends Notifier<AuthState> {
  StreamSubscription<sb.AuthState>? _authSub;
  RealtimeChannel? _profileChannel;
  bool _userInitiatedSignOut = false;
  bool _checking = false;
  /// True while signIn() is running, so the auth event it raises does not
  /// start a second resolution of the same sign-in.
  bool _passwordSignInFlight = false;
  AppLifecycleListener? _lifecycle;

  @override
  AuthState build() {
    final repo = ref.watch(authRepositoryProvider);
    _authSub = repo.authStateChanges.listen(_onAuthEvent, onError: (_) {});
    // Coming back from the Google browser can restart the app. The session is
    // then still being parsed out of the deep link while build() runs, so the
    // first look finds nothing; look again when the app comes to the front.
    _lifecycle = AppLifecycleListener(onResume: _recheckSessionSoon);
    ref.onDispose(() {
      _authSub?.cancel();
      _lifecycle?.dispose();
      _removeProfileChannel();
    });

    // Re-verify an offline start as soon as the network returns.
    ref.listen<AsyncValue<bool>>(connectivityProvider, (prev, next) {
      if (next.value == true && state.phase == AuthPhase.signedIn && !state.verified) {
        unawaited(refreshProfile());
      }
    });

    final session = repo.currentSession;
    if (session == null) return const AuthState.signedOut();
    Future.microtask(() => _restore(session.user.id));
    return const AuthState.initializing();
  }

  Future<void> _restore(String userId) async {
    try {
      final profile = await ref.read(authRepositoryProvider).fetchActiveProfile();
      if (profile == null) {
        await _handleNoProfile();
        return;
      }
      await _setSignedIn(profile);
    } on AppException catch (e) {
      if (e.kind == AppErrorKind.offline || e.kind == AppErrorKind.timeout) {
        // Offline start: use the profile remembered on this device.
        final cached = ref.read(sessionMemoryProvider).loadProfile(userId);
        if (cached != null) {
          state = AuthState.signedIn(cached, verified: false);
          return;
        }
      }
      await _forceSignOut(e.kind == AppErrorKind.offline ? null : AppErrorKind.sessionExpired);
    }
  }

  Future<void> _setSignedIn(Profile profile) async {
    await ref.read(sessionMemoryProvider).saveProfile(profile);
    state = AuthState.signedIn(profile);
    _watchOwnProfile(profile.id);
  }

  /// Supabase pushes changes to the user's own profile row: a deactivation or
  /// role change takes effect on the device within seconds.
  void _watchOwnProfile(String userId) {
    _removeProfileChannel();
    if (AppConfig.demoMode) return; // the demo backend has no realtime server
    final SupabaseClient client;
    try {
      client = ref.read(supabaseClientProvider);
    } catch (_) {
      return; // no Supabase client (tests): deactivation is still caught on resume
    }
    _profileChannel = client
        .channel('own-profile-$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'profiles',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'id', value: userId),
          callback: (_) => unawaited(refreshProfile()),
        )
        .subscribe();
  }

  void _removeProfileChannel() {
    final channel = _profileChannel;
    _profileChannel = null;
    if (channel != null) {
      unawaited(ref.read(supabaseClientProvider).removeChannel(channel).catchError((_) => 'error'));
    }
  }

  /// Looks for a session that arrived without an event we caught — the deep
  /// link landing during start-up, mainly. Cheap, and a no-op when signed in.
  void _recheckSessionSoon() {
    if (state.phase == AuthPhase.signedIn || state.phase == AuthPhase.initializing) return;
    if (_passwordSignInFlight || _checking) return;
    unawaited(() async {
      // The link is parsed a moment after the app is shown again.
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (state.phase == AuthPhase.signedIn) return;
        if (ref.read(authRepositoryProvider).currentSession != null) {
          await _resolveSession();
          return;
        }
      }
    }());
  }

  void _onAuthEvent(sb.AuthState event) {
    // A session restored or parsed from the deep link before this listener
    // existed arrives as initialSession, not signedIn.
    if (event.event == AuthChangeEvent.initialSession &&
        event.session != null &&
        state.phase == AuthPhase.signedOut) {
      unawaited(_resolveSession());
      return;
    }
    if (event.event == AuthChangeEvent.signedOut && state.phase == AuthPhase.signedIn && !_userInitiatedSignOut) {
      // Refresh token rejected (expired, revoked or account banned).
      unawaited(_forceSignOut(AppErrorKind.sessionExpired));
      return;
    }
    // A Google sign-in arrives here, through the deep link, with no call of
    // ours waiting on it. Resolve it the same way a password sign-in is.
    if (event.event == AuthChangeEvent.signedIn &&
        state.phase != AuthPhase.signedIn &&
        !_passwordSignInFlight) {
      unawaited(_resolveSession());
    }
  }

  /// Turns a fresh Auth session into one of the three outcomes: signed in,
  /// waiting at the door, or signed out because the account is switched off.
  Future<void> _resolveSession() async {
    try {
      final profile = await ref.read(authRepositoryProvider).fetchActiveProfile();
      if (profile != null) {
        await _setSignedIn(profile);
        return;
      }
      await _handleNoProfile();
    } on AppException {
      await _forceSignOut(AppErrorKind.sessionExpired);
    }
  }

  /// Google through the Android account picker. The session exists by the
  /// time this returns, so resolve it here rather than waiting for an event.
  /// Returns false when the person backed out of the picker.
  Future<bool> signInWithGoogle() async {
    clearSignOutReason();
    _passwordSignInFlight = true;
    try {
      final signedIn = await ref.read(authRepositoryProvider).signInWithGoogle();
      if (!signedIn) return false;
      await _resolveSession();
      return true;
    } finally {
      _passwordSignInFlight = false;
    }
  }

  Future<void> signIn({required String identifier, required String password}) async {
    final repo = ref.read(authRepositoryProvider);
    _passwordSignInFlight = true;
    try {
      await _signIn(repo, identifier, password);
    } finally {
      _passwordSignInFlight = false;
    }
  }

  Future<void> _signIn(AuthRepository repo, String identifier, String password) async {
    await repo.signIn(identifier: identifier, password: password);
    Profile? profile;
    try {
      profile = await repo.fetchActiveProfile();
    } on AppException {
      await repo.signOut();
      rethrow;
    }
    if (profile == null) {
      // No active profile: either still waiting for approval, or switched off.
      final status = await _accountStatus();
      if (status != null && !status.canEnter) {
        state = AuthState.awaitingApproval(status);
        return;
      }
      await repo.signOut();
      throw const AppException(AppErrorKind.accountDisabled);
    }
    await _setSignedIn(profile);
  }

  /// Called on resume and on realtime profile updates.
  Future<void> refreshProfile() async {
    if (state.phase != AuthPhase.signedIn || _checking) return;
    _checking = true;
    try {
      final profile = await ref.read(authRepositoryProvider).fetchActiveProfile();
      if (profile == null) {
        await _handleNoProfile();
      } else {
        await ref.read(sessionMemoryProvider).saveProfile(profile);
        state = AuthState.signedIn(profile);
        if (_profileChannel == null) _watchOwnProfile(profile.id);
      }
    } on AppException catch (e) {
      if (e.kind == AppErrorKind.sessionExpired || e.kind == AppErrorKind.forbidden) {
        await _forceSignOut(AppErrorKind.sessionExpired);
      }
      // Offline: keep working with the device copy.
    } finally {
      _checking = false;
    }
  }

  void updateLocalProfile(Profile profile) {
    if (state.phase == AuthPhase.signedIn) {
      state = AuthState.signedIn(profile, verified: state.verified);
      unawaited(ref.read(sessionMemoryProvider).saveProfile(profile));
    }
  }

  /// Creates an account with the person's own email and parks it at the door.
  /// The server decides what it can see, which until approval is nothing.
  Future<void> signUp({required String email, required String password, required String fullName}) async {
    final repo = ref.read(authRepositoryProvider);
    await repo.signUp(email: email, password: password, fullName: fullName);
    if (repo.currentSession == null) {
      // The project asks for email confirmation: there is no session yet.
      state = const AuthState.signedOut();
      return;
    }
    final status = await _accountStatus();
    if (status != null && !status.canEnter) {
      state = AuthState.awaitingApproval(status);
      return;
    }
    await refreshProfile();
  }

  /// Re-asks the server where the account stands, for the waiting screen.
  Future<void> recheckApproval() async {
    if (state.phase != AuthPhase.awaitingApproval) return;
    final status = await _accountStatus();
    if (status == null) return;
    if (status.canEnter) {
      final profile = await ref.read(authRepositoryProvider).fetchActiveProfile();
      if (profile != null) {
        await _setSignedIn(profile);
        return;
      }
    }
    state = AuthState.awaitingApproval(status);
  }

  Future<AccountStatus?> _accountStatus() async {
    try {
      return await ref.read(authRepositoryProvider).myAccountStatus();
    } on AppException {
      return null;
    }
  }

  /// current_profile returned nothing. That is a pending or refused sign-up if
  /// the server says so, and a deactivated account otherwise.
  Future<void> _handleNoProfile() async {
    final status = await _accountStatus();
    if (status != null && !status.canEnter && status.approvalStatus != ApprovalStatus.approved) {
      _removeProfileChannel();
      state = AuthState.awaitingApproval(status);
      return;
    }
    await _forceSignOut(AppErrorKind.accountDisabled);
  }

  Future<void> signOut() async {
    _userInitiatedSignOut = true;
    try {
      await _wipeAndSignOut();
      state = const AuthState.signedOut();
    } finally {
      _userInitiatedSignOut = false;
    }
  }

  Future<void> _forceSignOut(AppErrorKind? reason) async {
    _userInitiatedSignOut = true;
    try {
      await _wipeAndSignOut();
      state = AuthState.signedOut(reason);
    } finally {
      _userInitiatedSignOut = false;
    }
  }

  Future<void> _wipeAndSignOut() async {
    _removeProfileChannel();
    await ref.read(authRepositoryProvider).signOut();
    await ref.read(localCacheProvider).clear();
    await ref.read(sessionMemoryProvider).clearUserData();
  }

  /// Acknowledge the sign-out message shown on the login screen.
  void clearSignOutReason() {
    if (state.phase == AuthPhase.signedOut && state.signOutReason != null) {
      state = const AuthState.signedOut();
    }
  }
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

/// The signed-in profile (null when signed out).
final currentProfileProvider = Provider<Profile?>((ref) => ref.watch(authControllerProvider).profile);

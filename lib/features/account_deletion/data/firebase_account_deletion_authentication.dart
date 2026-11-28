import 'package:firebase_auth/firebase_auth.dart';

import '../domain/account_deletion_contracts.dart';

final class FirebaseAccountDeletionAuthentication
    implements AccountDeletionReauthenticator {
  FirebaseAccountDeletionAuthentication(this._auth);

  final FirebaseAuth _auth;

  @override
  Future<RecentAuthenticationReceipt> reauthenticate({
    required String firebaseUid,
  }) async {
    final user = _requireUser(firebaseUid);
    final result = await user.getIdTokenResult();
    _requireUser(firebaseUid);
    final authenticatedAt = result.authTime;
    if (authenticatedAt == null) {
      throw const AccountDeletionException(
        AccountDeletionFailureCode.reauthenticationRequired,
      );
    }
    return RecentAuthenticationReceipt(
      firebaseUid: firebaseUid,
      authenticatedAtUtc: authenticatedAt.toUtc(),
    );
  }

  Future<String?> readToken(
    String firebaseUid, {
    required bool forceRefresh,
  }) async {
    final user = _requireUser(firebaseUid);
    try {
      final token = await user.getIdToken(forceRefresh);
      _requireUser(firebaseUid);
      return token;
    } on FirebaseAuthException {
      throw const AccountDeletionException(
        AccountDeletionFailureCode.reauthenticationRequired,
      );
    }
  }

  User _requireUser(String firebaseUid) {
    final user = _auth.currentUser;
    if (user == null || user.uid != firebaseUid || user.isAnonymous) {
      throw const AccountDeletionException(
        AccountDeletionFailureCode.reauthenticationRequired,
      );
    }
    return user;
  }
}

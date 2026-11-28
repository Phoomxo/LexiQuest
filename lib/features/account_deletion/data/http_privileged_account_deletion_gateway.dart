import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/account_deletion_contracts.dart';

typedef AccountDeletionIdTokenProvider =
    Future<String?> Function(String firebaseUid, {required bool forceRefresh});

final class HttpPrivilegedAccountDeletionGateway
    implements PrivilegedAccountDeletionGateway {
  factory HttpPrivilegedAccountDeletionGateway({
    required http.Client client,
    required Uri baseUri,
    required AccountDeletionIdTokenProvider idToken,
    Duration timeout = const Duration(seconds: 30),
  }) =>
      HttpPrivilegedAccountDeletionGateway._(client, baseUri, idToken, timeout);

  const HttpPrivilegedAccountDeletionGateway._(
    this._client,
    this._baseUri,
    this._idToken,
    this.timeout,
  );

  final http.Client _client;
  final Uri _baseUri;
  final AccountDeletionIdTokenProvider _idToken;
  final Duration timeout;

  @override
  Future<CloudDeletionReceipt> deleteRecursively({
    required String ownerId,
    required String firebaseUid,
    required String idempotencyKey,
    required FullAccountExportReceipt exportReceipt,
    required RecentAuthenticationReceipt authenticationReceipt,
  }) async {
    if (authenticationReceipt.firebaseUid != firebaseUid) {
      throw const AccountDeletionException(
        AccountDeletionFailureCode.reauthenticationRequired,
      );
    }
    final body = jsonEncode({
      'ownerId': ownerId,
      'idempotencyKey': idempotencyKey,
      'exportReceipt': {
        'ownerId': exportReceipt.ownerId,
        'artifactId': exportReceipt.artifactId,
        'artifactSha256': exportReceipt.artifactSha256,
        'bytesWritten': exportReceipt.bytesWritten,
        'schemaVersion': exportReceipt.schemaVersion,
        'coveredScopes': exportReceipt.coveredScopes.toList()..sort(),
        'completedAtUtc': exportReceipt.completedAtUtc.toIso8601String(),
      },
    });

    Future<http.Response> submit({required bool forceRefresh}) async {
      final token = (await _idToken(
        firebaseUid,
        forceRefresh: forceRefresh,
      ))?.trim();
      if (token == null || token.isEmpty) {
        throw const AccountDeletionException(
          AccountDeletionFailureCode.reauthenticationRequired,
        );
      }
      return _client
          .post(
            _baseUri.resolve('/v1/account-deletions'),
            headers: {
              'authorization': 'Bearer $token',
              'content-type': 'application/json',
              'idempotency-key': idempotencyKey,
            },
            body: body,
          )
          .timeout(timeout);
    }

    try {
      var response = await submit(forceRefresh: false);
      if (response.statusCode == 401) {
        response = await submit(forceRefresh: true);
      }
      if (response.statusCode != 200) {
        throw AccountDeletionException(_failureCode(response));
      }
      final json = jsonDecode(response.body);
      return switch (json) {
        {
          'receiptId': final String receiptId,
          'ownerId': final String returnedOwner,
          'firebaseUid': final String returnedUid,
          'idempotencyKey': final String returnedKey,
          'completedAtUtc': final String completedAt,
        }
            when receiptId.isNotEmpty &&
                returnedOwner == ownerId &&
                returnedUid == firebaseUid &&
                returnedKey == idempotencyKey =>
          CloudDeletionReceipt(
            receiptId: receiptId,
            ownerId: returnedOwner,
            firebaseUid: returnedUid,
            idempotencyKey: returnedKey,
            completedAtUtc: DateTime.parse(completedAt),
          ),
        _ => throw const FormatException('Invalid account deletion receipt.'),
      };
    } on AccountDeletionException {
      rethrow;
    } on TimeoutException catch (error) {
      throw AccountDeletionException(
        AccountDeletionFailureCode.cloudDeleteFailed,
        cause: error,
      );
    } on http.ClientException catch (error) {
      throw AccountDeletionException(
        AccountDeletionFailureCode.cloudDeleteFailed,
        cause: error,
      );
    } catch (error) {
      throw AccountDeletionException(
        AccountDeletionFailureCode.invalidCloudReceipt,
        cause: error,
      );
    }
  }

  AccountDeletionFailureCode _failureCode(http.Response response) {
    Object? detail;
    try {
      detail = jsonDecode(response.body);
    } on FormatException {
      detail = null;
    }
    return switch ((response.statusCode, detail)) {
      (401 || 403, _) => AccountDeletionFailureCode.reauthenticationRequired,
      (503, {'detail': {'code': 'ACCOUNT_DELETION_DISABLED'}}) =>
        AccountDeletionFailureCode.disabled,
      (503, {'detail': {'code': 'ACCOUNT_DELETION_UNAVAILABLE'}}) =>
        AccountDeletionFailureCode.unavailable,
      (409 || 422, _) => AccountDeletionFailureCode.invalidRequest,
      _ => AccountDeletionFailureCode.cloudDeleteFailed,
    };
  }
}

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

const _emulatorProject = 'demo-lexiquest-pre-beta';
const _emulatorHost = '10.0.2.2';
const useFirebaseEmulatorsForBuild =
    kDebugMode && bool.fromEnvironment('LEXIQUEST_FIREBASE_EMULATORS');

FirebaseAuth get runtimeFirebaseAuth => useFirebaseEmulatorsForBuild
    ? FirebaseAuth.instanceFor(app: Firebase.app(_emulatorProject))
    : FirebaseAuth.instance;

FirebaseFirestore get runtimeFirestore => useFirebaseEmulatorsForBuild
    ? FirebaseFirestore.instanceFor(app: Firebase.app(_emulatorProject))
    : FirebaseFirestore.instance;

Future<void>? _emulatorInitialization;

Future<void> initializeFirebaseEmulators() =>
    _emulatorInitialization ??= _connectFirebaseEmulators();

Future<void> _connectFirebaseEmulators() async {
  if (!useFirebaseEmulatorsForBuild ||
      kIsWeb ||
      defaultTargetPlatform != TargetPlatform.android) {
    throw UnsupportedError(
      'Firebase emulators require an Android debug build.',
    );
  }

  await Firebase.initializeApp(demoProjectId: _emulatorProject);
  await runtimeFirebaseAuth.useAuthEmulator(_emulatorHost, 9099);
  runtimeFirestore.useFirestoreEmulator(_emulatorHost, 8080);
}

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Firebase options for FLOX (`my-streaming-apps-cloud`), shared with
/// OmniStreamTV and FluxHub.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.iOS:
      case TargetPlatform.fuchsia:
        return web;
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDRQNzCNmPLCYGcYF9tptLIAbADYnHH49s',
    appId: '1:1048707869596:android:1809a444687804a4deb659',
    messagingSenderId: '1048707869596',
    projectId: 'my-streaming-apps-cloud',
    storageBucket: 'my-streaming-apps-cloud.firebasestorage.app',
  );

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDRQNzCNmPLCYGcYF9tptLIAbADYnHH49s',
    appId: '1:1048707869596:android:1809a444687804a4deb659',
    messagingSenderId: '1048707869596',
    projectId: 'my-streaming-apps-cloud',
    authDomain: 'my-streaming-apps-cloud.firebaseapp.com',
    storageBucket: 'my-streaming-apps-cloud.firebasestorage.app',
  );
}

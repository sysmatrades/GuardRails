package com.guardrails.mobile

import io.flutter.embedding.android.FlutterFragmentActivity

/// FlutterFragmentActivity is required by local_auth so the BiometricPrompt
/// can be hosted when unlocking the GuardRails terminal.
class MainActivity : FlutterFragmentActivity()

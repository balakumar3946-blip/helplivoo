import 'package:flutter/material.dart';

/// Central place for branding and connection settings.
class AppConfig {
  static const appName = 'HelpLivoo';
  static const tagline = 'Connect. Get Support. Resolve.';

  // Brand colours from the HelpLivoo logo.
  static const navy = Color(0xFF1B2F5E); // "Help", text
  static const blue = Color(0xFF1F4E9C); // the pin
  static const orange = Color(0xFFC2410C); // buttons (readable with white text)
  static const orangeLight = Color(0xFFEE7B2F); // "Livoo", marks on video
  static const ground = Color(0xFFF4F5F7);

  /// Where customers open the support link (the customer web page).
  /// Firebase Hosting gives the project this address for free; change it
  /// when helplivoo.com is set up.
  static const webBase = String.fromEnvironment('WEB_BASE',
      defaultValue: 'https://helplivoo.web.app');

  static String joinLink(String code) => '$webBase/j/$code';

  /// STUN lets most phones connect directly for free.
  /// Some mobile/corporate networks also need a TURN relay. Add one here
  /// (a free tier such as Metered Open Relay, or your own coturn server).
  static const Map<String, dynamic> iceServers = {
    'iceServers': [
      {
        'urls': [
          'stun:stun.l.google.com:19302',
          'stun:stun1.l.google.com:19302',
        ]
      },
    ],
    'sdpSemantics': 'unified-plan',
  };

  /// An invite link works for this long if nobody joins.
  static const sessionTimeout = Duration(minutes: 60);

  /// Free plan: calls per calendar month.
  static const freeCallsPerMonth = 5;
}

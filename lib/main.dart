import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'firebase_options.dart';
import 'screens/customer_join_screen.dart';
import 'screens/expert_home_screen.dart';
import 'screens/welcome_screen.dart';
import 'services/session_service.dart';

late SharedPreferences prefs;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }
  prefs = await SharedPreferences.getInstance();
  String? initError;
  try {
    await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform);
  } catch (e) {
    initError = '$e';
  }
  runApp(HelpLivooApp(initError: initError));
}

/// The 6-digit code in a link such as https://helplivoo.web.app/j/482913
/// (or ?c=482913).
String? codeFromUrl() {
  if (!kIsWeb) return null;
  final u = Uri.base;
  final segs = u.pathSegments.where((s) => s.isNotEmpty).toList();
  final fromPath = segs.length >= 2 && segs[segs.length - 2] == 'j'
      ? segs.last
      : null;
  final c = (fromPath ?? u.queryParameters['c'] ?? '').replaceAll(RegExp(r'\D'), '');
  return c.length == 6 ? c : null;
}

class HelpLivooApp extends StatelessWidget {
  const HelpLivooApp({super.key, this.initError});

  final String? initError;

  @override
  Widget build(BuildContext context) {
    final Widget home;
    if (initError != null) {
      home = Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Setup needed:\n\n$initError',
                textAlign: TextAlign.center),
          ),
        ),
      );
    } else if (kIsWeb) {
      // The web page is for customers only: they join from a link.
      home = CustomerJoinScreen(initialCode: codeFromUrl());
    } else if (SessionService.isExpertSignedIn) {
      home = const ExpertHomeScreen();
    } else {
      home = const WelcomeScreen();
    }
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AppConfig.ground,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppConfig.navy,
          primary: AppConfig.navy,
          secondary: AppConfig.orange,
          surface: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: AppConfig.ground,
          foregroundColor: AppConfig.navy,
          elevation: 0,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle:
                const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      home: home,
    );
  }
}

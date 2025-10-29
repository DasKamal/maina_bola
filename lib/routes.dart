// This file handles all route navigation to avoid circular imports

import 'package:flutter/material.dart';
import 'screens/main_screen.dart';
import 'auth/login_screen.dart';

class AppRoutes {
  static void navigateToMainScreen(BuildContext context, {required String username, required String baseURL}) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (context) => MainScreen(username: username, baseURL: baseURL),
      ),
    );
  }

  static void navigateToLoginScreen(BuildContext context) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (context) => LoginScreen(),
      ),
    );
  }

  static Widget getMainScreen({required String username, required String baseURL}) {
    return MainScreen(username: username, baseURL: baseURL);
  }

  static Widget getLoginScreen() {
    return LoginScreen();
  }
}
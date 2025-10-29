import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import '../routes.dart';

class AuthWrapper extends StatefulWidget {
  @override
  _AuthWrapperState createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _isLoading = true;
  bool _isLoggedIn = false;
  String _username = '';
  String _baseURL = '';

  @override
  void initState() {
    super.initState();
    _checkLoginStatus();
  }

  Future<void> _checkLoginStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final isLoggedIn = prefs.getBool('isLoggedIn') ?? false;
    final username = prefs.getString('username') ?? '';
    final baseURL = prefs.getString('baseURL') ?? 'https://miaarabia.codeplus.solutions';
    final apiToken = prefs.getString('apiToken');

    if (isLoggedIn && apiToken != null && baseURL.isNotEmpty) {
      final isValid = await _testApiToken(baseURL, apiToken);
      if (isValid) {
        setState(() {
          _isLoggedIn = true;
          _username = username;
          _baseURL = baseURL;
          _isLoading = false;
        });
        return;
      } else {
        await prefs.clear();
      }
    }

    setState(() {
      _isLoggedIn = false;
      _isLoading = false;
    });
  }

  Future<bool> _testApiToken(String baseURL, String apiToken) async {
    try {
      final testUri = Uri.parse('$baseURL/api/method/frappe.ping');
      final response = await http.get(
        testUri,
        headers: {'Authorization': 'token $apiToken'},
      ).timeout(Duration(seconds: 10));
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image.asset('lib/invoice_logo.png', height: 80, width: 80),
              SizedBox(height: 20),
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Checking authentication...'),
            ],
          ),
        ),
      );
    }
    
    return _isLoggedIn 
        ? AppRoutes.getMainScreen(username: _username, baseURL: _baseURL)
        : AppRoutes.getLoginScreen();
  }
}
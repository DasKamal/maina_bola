import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../models/app_config.dart';
import '../routes.dart';

class LoginScreen extends StatefulWidget {
  @override
  _LoginScreenState createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _baseURLController = TextEditingController(text: AppConfig.defaultBaseURL);
  
  bool _isLoading = false;
  bool _obscurePassword = true;
  String _errorMessage = '';
  bool _useApiKey = false;
  final TextEditingController _apiKeyController = TextEditingController();
  final TextEditingController _apiSecretController = TextEditingController();

  // ... (keep all your existing methods: _login, _loginWithUsernamePassword, etc.)
  // They remain the same as in your previous code

  Future<void> _login() async {
    if (_baseURLController.text.isEmpty) {
      setState(() {
        _errorMessage = 'Please enter the ERPNext URL';
      });
      return;
    }

    if (_useApiKey) {
      if (_apiKeyController.text.isEmpty || _apiSecretController.text.isEmpty) {
        setState(() {
          _errorMessage = 'Please enter both API Key and API Secret';
        });
        return;
      }
      await _loginWithApiKey();
    } else {
      if (_usernameController.text.isEmpty || _passwordController.text.isEmpty) {
        setState(() {
          _errorMessage = 'Please enter both username and password';
        });
        return;
      }
      await _loginWithUsernamePassword();
    }
  }

  Future<void> _loginWithUsernamePassword() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final baseURL = _baseURLController.text.trim();
      final username = _usernameController.text.trim();
      final password = _passwordController.text.trim();

      print('Attempting login for user: $username');

      // Use username:password as token directly (simplified approach)
      final token = '$username:$password';
      final testUri = Uri.parse('$baseURL/api/method/frappe.ping');
      
      final testResponse = await http.get(
        testUri,
        headers: {
          'Authorization': 'token $token',
        },
      );

      if (testResponse.statusCode == 200) {
        await _saveLoginAndNavigate(baseURL, username, token);
      } else {
        throw Exception('Invalid credentials. Status: ${testResponse.statusCode}');
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Login failed: ${e.toString()}';
        _isLoading = false;
      });
    }
  }

  Future<void> _loginWithApiKey() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final baseURL = _baseURLController.text.trim();
      final apiKey = _apiKeyController.text.trim();
      final apiSecret = _apiSecretController.text.trim();

      print('Attempting API key login with key: $apiKey');

      final testUri = Uri.parse('$baseURL/api/method/frappe.auth.get_logged_user');
      
      final testResponse = await http.get(
        testUri,
        headers: {
          'Authorization': 'token $apiKey:$apiSecret',
        },
      );

      print('API Key test response: ${testResponse.statusCode}');
      
      if (testResponse.statusCode == 200) {
        final userData = json.decode(testResponse.body);
        print('User data: $userData');
        
        String username = 'api_user';
        if (userData['message'] != null && userData['message'] is Map) {
          username = userData['message']['user']?.toString() ?? 'api_user';
        }
        
        print('API Key login successful for user: $username');
        await _saveLoginAndNavigate(baseURL, username, '$apiKey:$apiSecret');
      } else {
        throw Exception('API Key authentication failed. Status: ${testResponse.statusCode}');
      }
    } catch (e) {
      print('API Key login error: $e');
      setState(() {
        _errorMessage = 'API Key login failed: ${e.toString()}';
        _isLoading = false;
      });
    }
  }

  Future<void> _saveLoginAndNavigate(String baseURL, String username, String apiToken) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isLoggedIn', true);
    await prefs.setString('username', username);
    await prefs.setString('baseURL', baseURL);
    await prefs.setString('apiToken', apiToken);

    print('Login saved successfully for user: $username');
    
    setState(() {
      _isLoading = false;
    });

    AppRoutes.navigateToMainScreen(
      context,
      username: username,
      baseURL: baseURL,
    );
  }

  void _toggleLoginMethod() {
    setState(() {
      _useApiKey = !_useApiKey;
      _errorMessage = '';
      // Clear the fields when switching methods
      if (_useApiKey) {
        _usernameController.clear();
        _passwordController.clear();
      } else {
        _apiKeyController.clear();
        _apiSecretController.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.blueGrey[50],
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 400, // Limit maximum width
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Column(
                    children: [
                      Image.asset('lib/invoice_logo.png', height: 80, width: 80),
                      SizedBox(height: 16),
                      Text(
                        AppConfig.appName,
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.blueGrey[800]),
                      ),
                      SizedBox(height: 8),
                      Text('Sign in to access your documents', 
                        style: TextStyle(color: Colors.blueGrey[600]),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                  SizedBox(height: 32),
                  Card(
                    elevation: 4,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _baseURLController,
                            decoration: InputDecoration(
                              labelText: 'ERPNext URL',
                              prefixIcon: Icon(Icons.link),
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            ),
                          ),
                          SizedBox(height: 16),
                          
                          // Simplified Login Method Selection
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Login with:',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              SizedBox(height: 12),
                              // Single row with wrapped constraints
                              Container(
                                width: double.infinity,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: _buildLoginMethodChip(
                                        text: 'Username',
                                        isSelected: !_useApiKey,
                                        onTap: () {
                                          if (_useApiKey) _toggleLoginMethod();
                                        },
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: _buildLoginMethodChip(
                                        text: 'API Key',
                                        isSelected: _useApiKey,
                                        onTap: () {
                                          if (!_useApiKey) _toggleLoginMethod();
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          
                          SizedBox(height: 16),
                          if (!_useApiKey) ...[
                            TextFormField(
                              controller: _usernameController,
                              decoration: InputDecoration(
                                labelText: 'Username',
                                prefixIcon: Icon(Icons.person),
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                            ),
                            SizedBox(height: 16),
                            TextFormField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: Icon(Icons.lock),
                                suffixIcon: IconButton(
                                  icon: Icon(_obscurePassword ? Icons.visibility : Icons.visibility_off),
                                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                                ),
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                            ),
                          ] else ...[
                            TextFormField(
                              controller: _apiKeyController,
                              decoration: InputDecoration(
                                labelText: 'API Key',
                                prefixIcon: Icon(Icons.vpn_key),
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                            ),
                            SizedBox(height: 16),
                            TextFormField(
                              controller: _apiSecretController,
                              obscureText: true,
                              decoration: InputDecoration(
                                labelText: 'API Secret',
                                prefixIcon: Icon(Icons.security),
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                            ),
                          ],
                          SizedBox(height: 20),
                          if (_errorMessage.isNotEmpty)
                            Container(
                              width: double.infinity,
                              padding: EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.red[50],
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.red[200]!),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.error, color: Colors.red, size: 20),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _errorMessage, 
                                      style: TextStyle(color: Colors.red[700], fontSize: 12),
                                      overflow: TextOverflow.ellipsis,
                                      maxLines: 3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (_errorMessage.isNotEmpty) SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: ElevatedButton(
                              onPressed: _isLoading ? null : _login,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.blue,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              child: _isLoading
                                  ? Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        SizedBox(
                                          height: 20, 
                                          width: 20, 
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2, 
                                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white)
                                          ),
                                        ),
                                        SizedBox(width: 12),
                                        Text('Signing in...'),
                                      ],
                                    )
                                  : Text('Sign In', style: TextStyle(fontSize: 16)),
                            ),
                          ),
                          SizedBox(height: 16),
                          Text(
                            'Note: Make sure API access is enabled for your user in ERPNext',
                            style: TextStyle(fontSize: 12, color: Colors.grey[600], fontStyle: FontStyle.italic),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 20),
                  Text('Version ${AppConfig.version}', style: TextStyle(color: Colors.grey[500], fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Simplified chip widget with better constraints
  Widget _buildLoginMethodChip({
    required String text,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        constraints: BoxConstraints(
          minHeight: 44,
        ),
        decoration: BoxDecoration(
          color: isSelected ? Colors.blue : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? Colors.blue : Colors.grey[400]!,
            width: 1.5,
          ),
        ),
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Center(
          child: Text(
            text,
            style: TextStyle(
              color: isSelected ? Colors.white : Colors.grey[700],
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}
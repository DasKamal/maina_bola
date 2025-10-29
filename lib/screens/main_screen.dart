import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'purchase_orders_screen.dart';
import 'material_requests_screen.dart';
import '../routes.dart';

class MainScreen extends StatefulWidget {
  final String username;
  final String baseURL;

  const MainScreen({Key? key, required this.username, required this.baseURL}) : super(key: key);

  @override
  _MainScreenState createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;
  String? _apiToken;

  final List<Widget> _screens = [];
  final List<String> _appBarTitles = [
    'Purchase Orders',
    'Material Requests',
  ];

  @override
  void initState() {
    super.initState();
    _loadApiToken();
  }

  Future<void> _loadApiToken() async {
    final prefs = await SharedPreferences.getInstance();
    final apiToken = prefs.getString('apiToken');
    
    setState(() {
      _apiToken = apiToken;
      // Initialize screens with the API token
      _screens.addAll([
        PurchaseOrdersScreen(baseURL: widget.baseURL, apiToken: _apiToken ?? ''),
        MaterialRequestsScreen(baseURL: widget.baseURL, apiToken: _apiToken ?? ''),
      ]);
    });
  }

  Future<void> _logout() async {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Image.asset(
              'lib/invoice_logo.png',
              height: 24,
              width: 24,
            ),
            SizedBox(width: 8),
            Text('Logout'),
          ],
        ),
        content: Text('Are you sure you want to logout?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(context).pop();
              final prefs = await SharedPreferences.getInstance();
              await prefs.clear();
              
              AppRoutes.navigateToLoginScreen(context);
            },
            child: Text('Logout', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_apiToken == null) {
      return Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Image.asset(
              'lib/invoice_logo.png',
              height: 32,
              width: 32,
              fit: BoxFit.contain,
            ),
            SizedBox(width: 12),
            Text(_appBarTitles[_currentIndex]),
          ],
        ),
        backgroundColor: Colors.blueGrey,
        elevation: 2,
        actions: [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: Row(
              children: [
                Icon(Icons.person, size: 18, color: Colors.white70),
                SizedBox(width: 6),
                Text(
                  widget.username,
                  style: TextStyle(fontSize: 14, color: Colors.white70),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: Colors.white),
            onSelected: (value) {
              if (value == 'logout') {
                _logout();
              }
            },
            itemBuilder: (BuildContext context) => [
              PopupMenuItem<String>(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout, color: Colors.red),
                    SizedBox(width: 8),
                    Text('Logout'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: _screens.isEmpty ? Center(child: CircularProgressIndicator()) : _screens[_currentIndex],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        items: [
          BottomNavigationBarItem(
            icon: Icon(Icons.shopping_cart),
            label: 'Purchase Orders',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.inventory),
            label: 'Material Requests',
          ),
        ],
      ),
    );
  }
}
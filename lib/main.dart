import 'package:flutter/material.dart';
import 'auth/auth_wrapper.dart';
import 'models/app_config.dart';

import 'screens/material_requests_screen.dart';
import 'screens/purchase_orders_screen.dart'; // You'll need to create this similarly

void main() {
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      theme: ThemeData(
        primarySwatch: Colors.blue,
        useMaterial3: true,
      ),
      home: AuthWrapper(),
      debugShowCheckedModeBanner: false,
    );
  }
}



class MainScreen extends StatefulWidget {
  final String baseURL;
  final String apiToken;

  const MainScreen({Key? key, required this.baseURL, required this.apiToken}) : super(key: key);

  @override
  _MainScreenState createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;

  final List<Widget> _screens = [];
  final List<String> _appBarTitles = [
    'Purchase Orders',
    'Material Requests',
  ];

  @override
  void initState() {
    super.initState();
    // Initialize screens with the required parameters
    _screens.addAll([
      PurchaseOrdersScreen(baseURL: widget.baseURL, apiToken: widget.apiToken),
      MaterialRequestsScreen(baseURL: widget.baseURL, apiToken: widget.apiToken), // You'll need to create this
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Image.asset(
              'assets/invoice_logo.png',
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
      ),
      body: _screens[_currentIndex],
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
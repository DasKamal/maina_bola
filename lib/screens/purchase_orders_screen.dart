import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'dart:convert';
import 'dart:io';

class PurchaseOrdersScreen extends StatefulWidget {
  final String baseURL;
  final String apiToken;

  const PurchaseOrdersScreen({Key? key, required this.baseURL, required this.apiToken}) : super(key: key);

  @override
  _PurchaseOrdersScreenState createState() => _PurchaseOrdersScreenState();
}

class _PurchaseOrdersScreenState extends State<PurchaseOrdersScreen> {
  List<dynamic> purchaseOrders = [];
  List<dynamic> filteredOrders = [];
  bool isLoading = true;
  String selectedYear = DateTime.now().year.toString();
  List<String> years = [];
  String currentWorkflowFilter = 'All';
  String currentCostCenterFilter = 'All';
  bool _filtersExpanded = false;

  TextEditingController searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initializeYears();
    fetchPurchaseOrders();
  }

  void _initializeYears() {
    int currentYear = DateTime.now().year;
    years = [];
    for (int i = currentYear; i >= 2020; i--) {
      years.add(i.toString());
    }
  }

  Future<void> fetchPurchaseOrders() async {
    setState(() {
      isLoading = true;
      purchaseOrders.clear();
      filteredOrders.clear();
    });

    try {
      final uri = Uri.parse('${widget.baseURL}/api/method/frappe.desk.reportview.get');

      final body = {
        "doctype": "Purchase Order",
        "fields": [
          "name",
          "supplier",
          "transaction_date",
          "workflow_state",
          "grand_total",
          "status",
          "cost_center",
          "`tabPurchase Order Item`.`item_code`",
          "`tabPurchase Order Item`.`item_name`",
          "`tabPurchase Order Item`.`qty`",
          "`tabPurchase Order Item`.`rate`",
          "`tabPurchase Order Item`.`amount`",
          "`tabPurchase Order Item`.`cost_center` as item_cost_center"
        ],
        "filters": [
          ["transaction_date", ">=", "$selectedYear-01-01"],
          ["transaction_date", "<=", "$selectedYear-12-31"]
        ],
        "limit": 10000,
        "order_by": "transaction_date desc"
      };

      final response = await http.post(
        uri,
        headers: {
          'Authorization': 'token ${widget.apiToken}',
          'Content-Type': 'application/json',
        },
        body: json.encode(body),
      );

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final rawData = decoded['message']['values'] ?? [];

        final Map<String, dynamic> ordersMap = {};

        for (final row in rawData) {
          final poName = row[0]?.toString() ?? '';
          if (poName.isEmpty) continue;

          if (!ordersMap.containsKey(poName)) {
            ordersMap[poName] = {
              'name': poName,
              'supplier': row[1] ?? 'Unknown',
              'transaction_date': row[2] ?? '',
              'workflow_state': row[3] ?? row[5] ?? 'Unknown',
              'grand_total': row[4] ?? 0.0,
              'status': row[5] ?? 'Unknown',
              'cost_center': row[6] ?? 'Unknown',
              'items': [],
            };
          }

          final itemCode = row[7]?.toString();
          if (itemCode != null && itemCode.isNotEmpty) {
            final item = {
              'item_code': itemCode,
              'item_name': row[8] ?? itemCode,
              'qty': row[9] ?? 0,
              'rate': row[10] ?? 0.0,
              'amount': row[11] ?? 0.0,
              'cost_center': row[12] ?? 'Unknown',
            };
            ordersMap[poName]['items'].add(item);
          }
        }

        final ordersWithItems = ordersMap.values.toList();
        
        setState(() {
          purchaseOrders = ordersWithItems;
          filteredOrders = List.from(ordersWithItems);
          isLoading = false;
        });

        print('Completed loading ${ordersWithItems.length} purchase orders');
        
      } else {
        print('API Error: ${response.statusCode} ${response.body}');
        _showErrorDialog(context, 'Failed to load purchase orders: ${response.statusCode}');
      }
    } catch (e) {
      print('Error in fetch method: $e');
      _showErrorDialog(context, 'Failed to load purchase orders: $e');
    } finally {
      setState(() {
        isLoading = false;
      });
    }
  }

  // ADDED: Submit workflow action for Purchase Order
  Future<void> submitWorkflowAction(String poName, String action, {String? reason}) async {
    try {
      print('Submitting workflow action: $action for $poName');

      // Map actions to status/workflow_state values for Purchase Order
      final statusMapping = _getStatusMapping(action);
      
      final uri = Uri.parse('${widget.baseURL}/api/resource/Purchase Order/$poName');

      final body = {
        "workflow_state": statusMapping['workflow_state'],
        "docstatus": statusMapping['docstatus'],
      };

      print('Updating document with: $body');

      final response = await http.put(
        uri,
        headers: {
          'Authorization': 'token ${widget.apiToken}',
          'Content-Type': 'application/json',
        },
        body: json.encode(body),
      );

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        print('Document updated successfully: $action for $poName');
        print('Response: $decoded');
        
        // Add comment if reason is provided (for reject action)
        if (action.toLowerCase() == 'reject' && reason != null && reason.isNotEmpty) {
          await _addComment(poName, 'Rejection Reason: $reason');
        }
        
        // Show success message
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully $action Purchase Order $poName'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 3),
          ),
        );
        
        // Refresh the data
        fetchPurchaseOrders();
        
      } else {
        print('Document update failed: ${response.statusCode} ${response.body}');
        
        // Try alternative method if the first one fails
        await _tryAlternativeUpdateMethod(poName, action, reason: reason);
      }
    } catch (e) {
      print('Error submitting workflow action: $e');
      _showErrorDialog(context, 'Failed to submit workflow action: $e');
    }
  }

  // ADDED: Alternative method using Frappe client API for Purchase Order
  Future<void> _tryAlternativeUpdateMethod(String poName, String action, {String? reason}) async {
    try {
      print('Trying alternative update method for $action');
      
      final uri = Uri.parse('${widget.baseURL}/api/method/frappe.client.set_value');
      
      final statusMapping = _getStatusMapping(action);
      
      final body = {
        "doctype": "Purchase Order",
        "name": poName,
        "fieldname": "workflow_state",
        "value": statusMapping['workflow_state'],
      };

      final response = await http.post(
        uri,
        headers: {
          'Authorization': 'token ${widget.apiToken}',
          'Content-Type': 'application/json',
        },
        body: json.encode(body),
      );

      if (response.statusCode == 200) {
        print('Alternative update successful');
        
        // Add comment if reason is provided (for reject action)
        if (action.toLowerCase() == 'reject' && reason != null && reason.isNotEmpty) {
          await _addComment(poName, 'Rejection Reason: $reason');
        }
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully $action Purchase Order $poName'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 3),
          ),
        );
        fetchPurchaseOrders();
      } else {
        throw Exception('Alternative method also failed: ${response.statusCode}');
      }
    } catch (e) {
      print('Alternative method error: $e');
      rethrow;
    }
  }

  // ADDED: Add comment to the purchase order
  Future<void> _addComment(String poName, String comment) async {
    try {
      final uri = Uri.parse('${widget.baseURL}/api/method/frappe.desk.form.utils.add_comment');

      final body = {
        "reference_doctype": "Purchase Order",
        "reference_name": poName,
        "content": comment,
        "comment_email": "system@miaarabia.com",
        "comment_by": "System"
      };

      final response = await http.post(
        uri,
        headers: {
          'Authorization': 'token ${widget.apiToken}',
          'Content-Type': 'application/json',
        },
        body: json.encode(body),
      );

      if (response.statusCode == 200) {
        print('Comment added successfully: $comment');
      } else {
        print('Failed to add comment: ${response.statusCode} ${response.body}');
      }
    } catch (e) {
      print('Error adding comment: $e');
    }
  }

  // ADDED: Map actions to status values for Purchase Order
  Map<String, String> _getStatusMapping(String action) {
    action = action.toLowerCase();
    switch (action) {
      case 'Send To PM':
        return {'workflow_state': 'Approval By PM', 'docstatus': '0'};
      case 'reject':
        return {'workflow_state': 'Draft' ,'docstatus': '0'};
      case 'Send To Procurement Manager':
        return {'workflow_state': 'pending with Procurement Manager' ,'docstatus': '0'};
      case 'final approve':
        return {'workflow_state': 'Approved',  'docstatus': '1'};      
      default:
        return {'workflow_state': 'Draft', 'docstatus': '0'};
    }
  }

  // ADDED: Get workflow actions using state-based logic for Purchase Order
  Future<List<String>> getWorkflowActions(String poName) async {
    try {
      print('Getting workflow actions for: $poName');
      
      // Get the current document state
      final po = purchaseOrders.firstWhere((po) => po['name'] == poName);
      final currentState = po['workflow_state'] ?? po['status'];
      
      print('Current state: $currentState');
      
      // Define possible transitions based on state for Purchase Order
      return _getTransitionsForState(currentState);
    } catch (e) {
      print('Error getting workflow actions: $e');
      return [];
    }
  }

  // ADDED: Helper method to determine transitions based on workflow state for Purchase Order
  List<String> _getTransitionsForState(String state) {
    state = state.toLowerCase();
    
    // Customize this based on your actual Purchase Order workflow states and transitions
    if (state == 'pending with asst. procurement manager') {
      return ['Send To PM', 'Reject'];
    } else if (state == 'approval by pm') {
      return ['Send To Procurement Manager', 'Reject'];
    } else if (state == 'approval pending gm commercial') {
      return ['Final Approval', 'Reject'];
    } else if (state == 'pending with procurement manager') {
      return ['Final Approval', 'Reject'];
    } else if (state == 'approval by pmo') {
      return ['Send To Procurement Manager', 'Reject'];
    }
    
    else {
      return []; // Default actions
    }
  }

  // ADDED: Show rejection dialog with mandatory reason field for Purchase Order
  Future<void> _showRejectionDialog(BuildContext context, String poName) async {
    final reasonController = TextEditingController();
    final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.cancel, color: Colors.red),
            SizedBox(width: 8),
            Text('Reject Purchase Order'),
          ],
        ),
        content: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('You are about to reject Purchase Order: $poName'),
              SizedBox(height: 16),
              Text(
                'Rejection Reason *',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              TextFormField(
                controller: reasonController,
                maxLines: 4,
                decoration: InputDecoration(
                  hintText: 'Enter the reason for rejection...',
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.all(12),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter a rejection reason';
                  }
                  return null;
                },
              ),
              SizedBox(height: 8),
              Text(
                'This reason will be added as a comment to the purchase order.',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (_formKey.currentState!.validate()) {
                Navigator.of(context).pop(); // Close dialog
                await submitWorkflowAction(poName, 'Reject', reason: reasonController.text.trim());
                Navigator.of(context).pop(); // Close details dialog
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: Text('Confirm Reject'),
          ),
        ],
      ),
    );
  }

  Future<List<dynamic>> fetchPOAttachments(String poName) async {
    try {
      final uri = Uri.parse('${widget.baseURL}/api/method/frappe.client.get_list');

      final body = {
        "doctype": "File",
        "fields": ["name", "file_name", "file_url"],
        "filters": [
          ["attached_to_name", "=", poName],
          ["attached_to_doctype", "=", "Purchase Order"]
        ],
        "limit_page_length": 100
      };

      final response = await http.post(
        uri,
        headers: {
          'Authorization': 'token ${widget.apiToken}',
          'Content-Type': 'application/json',
        },
        body: json.encode(body),
      );

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final message = decoded['message'] ?? [];
        
        print('Fetched ${message.length} attachments for $poName');
        return message is List ? message : [];
      } else {
        print('Attachment fetch failed for $poName: ${response.statusCode}');
        return [];
      }
    } catch (e) {
      print('Error fetching attachments for $poName: $e');
      return [];
    }
  }

  Future<void> downloadAndOpenFile(String fileUrl, String fileName, BuildContext context) async {
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Downloading: $fileName'),
          backgroundColor: Colors.blue,
          duration: Duration(seconds: 5),
        ),
      );

      final fullUrl = '${widget.baseURL}$fileUrl';
      final uri = Uri.parse(fullUrl);

      print('Downloading file from: $fullUrl');

      final response = await http.get(
        uri,
        headers: {
          'Authorization': 'token ${widget.apiToken}',
        },
      );

      if (response.statusCode == 200) {
        final tempDir = await getTemporaryDirectory();
        final filePath = '${tempDir.path}/$fileName';
        
        final file = File(filePath);
        await file.writeAsBytes(response.bodyBytes);
        
        print('File downloaded to: $filePath');
        
        final result = await OpenFile.open(filePath);
        
        print('Open file result: ${result.type} - ${result.message}');
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('File opened: $fileName'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      } else {
        throw Exception('Failed to download file: ${response.statusCode} ${response.reasonPhrase}');
      }
    } catch (e) {
      print('Error downloading/opening file: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to open file: $fileName. Error: ${e.toString()}'),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  Future<Map<String, dynamic>> fetchTrackingData({
    required String materialRequest,
    required String itemCode,
    required String costCenter,
  }) async {
    try {
      final uri = Uri.parse('${widget.baseURL}/api/method/miaarabiaerp.HRDepartment.Time_Sheet_Summary.get_tracking_data');

      final body = {
        "material_request": materialRequest,
        "item_code": itemCode,
        "cost_center": costCenter,
      };

      final response = await http.post(
        uri,
        headers: {
          'Authorization': 'token ${widget.apiToken}',
          'Content-Type': 'application/json',
        },
        body: json.encode(body),
      );

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final trackingData = decoded['message'] ?? {};
        
        return trackingData is Map ? Map<String, dynamic>.from(trackingData) : {};
      } else {
        print('Tracking data fetch failed: ${response.statusCode}');
        return {};
      }
    } catch (e) {
      print('Error fetching tracking data: $e');
      return {};
    }
  }

  void _showErrorDialog(BuildContext context, String message) {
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
            Text('Error'),
          ],
        ),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  void _searchOrders(String query) {
    setState(() {
      if (query.isEmpty) {
        filteredOrders = List.from(purchaseOrders);
      } else {
        filteredOrders = purchaseOrders
            .where((po) {
              final name = _getSafeString(po['name']);
              final supplier = _getSafeString(po['supplier']);
              final workflowState = _getSafeString(po['workflow_state'] ?? po['status']);
              final costCenter = _getSafeString(po['cost_center']);
              return name.toLowerCase().contains(query.toLowerCase()) ||
                     supplier.toLowerCase().contains(query.toLowerCase()) ||
                     workflowState.toLowerCase().contains(query.toLowerCase()) ||
                     costCenter.toLowerCase().contains(query.toLowerCase());
            })
            .toList();
      }
    });
  }

  void _filterByWorkflowState(String workflowState) {
    setState(() {
      currentWorkflowFilter = workflowState;
      _applyFilters();
    });
  }

  void _filterByCostCenter(String costCenter) {
    setState(() {
      currentCostCenterFilter = costCenter;
      _applyFilters();
    });
  }

  void _applyFilters() {
    List<dynamic> filtered = List.from(purchaseOrders);

    if (currentWorkflowFilter != 'All') {
      filtered = filtered.where((po) {
        final currentWorkflowState = _getSafeString(po['workflow_state'] ?? po['status']);
        return currentWorkflowState == currentWorkflowFilter;
      }).toList();
    }

    if (currentCostCenterFilter != 'All') {
      filtered = filtered.where((po) {
        final costCenter = _getSafeString(po['cost_center']);
        return costCenter == currentCostCenterFilter;
      }).toList();
    }

    setState(() {
      filteredOrders = filtered;
      searchController.clear();
    });
  }

  void _clearAllFilters() {
    setState(() {
      currentWorkflowFilter = 'All';
      currentCostCenterFilter = 'All';
      searchController.clear();
      filteredOrders = List.from(purchaseOrders);
    });
  }

  String _getSafeString(dynamic value) {
    if (value == null) return 'Unknown';
    if (value is String) return value;
    if (value is int) return value.toString();
    if (value is double) return value.toString();
    return value.toString();
  }

  double _getSafeDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  Color _getWorkflowColor(String workflowState) {
    switch (workflowState.toLowerCase()) {
      case 'approved':
      case 'completed':
      case 'submitted':
        return Colors.green;
      case 'cancelled':
      case 'rejected':
        return Colors.red;
      case 'to receive':
      case 'to bill':
      case 'draft':
      case 'pending approval':
      case 'pending':
        return Colors.orange;
      case 'unknown':
        return Colors.grey;
      default:
        return Colors.blue;
    }
  }

  Map<String, int> get dynamicWorkflowCounts {
    final counts = <String, int>{};
    for (final order in purchaseOrders) {
      final workflowState = _getSafeString(order['workflow_state'] ?? order['status'] ?? 'Unknown');
      counts[workflowState] = (counts[workflowState] ?? 0) + 1;
    }
    return counts;
  }

  Map<String, int> get dynamicCostCenterCounts {
    final counts = <String, int>{};
    for (final order in purchaseOrders) {
      final costCenter = _getSafeString(order['cost_center'] ?? 'No Cost Center');
      counts[costCenter] = (counts[costCenter] ?? 0) + 1;
    }
    return counts;
  }

  List<String> get dynamicCostCenterList {
    final counts = dynamicCostCenterCounts;
    final costCenters = counts.keys.toList()
      ..sort((a, b) {
        final countA = counts[a] ?? 0;
        final countB = counts[b] ?? 0;
        if (countB != countA) {
          return countB.compareTo(countA);
        }
        return a.compareTo(b);
      });
    return costCenters;
  }

  @override
  Widget build(BuildContext context) {
    final hasActiveFilters = currentWorkflowFilter != 'All' || currentCostCenterFilter != 'All';

    return Scaffold(
      body: Column(
        children: [
          _buildCompactFilterSection(),

          if (isLoading) LinearProgressIndicator(minHeight: 3),

          if (hasActiveFilters)
            Container(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: Colors.blue[50],
              child: Row(
                children: [
                  Icon(Icons.filter_alt, size: 16, color: Colors.blue[700]),
                  SizedBox(width: 8),
                  Text('Active Filters:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: Colors.blue[700])),
                  SizedBox(width: 8),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (currentWorkflowFilter != 'All')
                          Chip(
                            label: Text('Workflow: $currentWorkflowFilter'),
                            deleteIcon: Icon(Icons.close, size: 16),
                            onDeleted: () => _filterByWorkflowState('All'),
                            backgroundColor: Colors.blue[100],
                          ),
                        if (currentCostCenterFilter != 'All')
                          Chip(
                            label: Text('Cost Center: ${_truncateText(currentCostCenterFilter, 20)}'),
                            deleteIcon: Icon(Icons.close, size: 16),
                            onDeleted: () => _filterByCostCenter('All'),
                            backgroundColor: Colors.blue[100],
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

          Expanded(
            child: isLoading && purchaseOrders.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Image.asset(
                          'lib/invoice_logo.png',
                          height: 80,
                          width: 80,
                          color: Colors.grey[400],
                        ),
                        SizedBox(height: 16),
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text(
                          'Loading purchase orders...',
                          style: TextStyle(color: Colors.grey[600]),
                        ),
                      ],
                    ),
                  )
                : filteredOrders.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Image.asset(
                              'lib/invoice_logo.png',
                              height: 80,
                              width: 80,
                              color: Colors.grey[400],
                            ),
                            SizedBox(height: 16),
                            Icon(Icons.receipt_long, size: 64, color: Colors.grey[400]),
                            SizedBox(height: 16),
                            Text(
                              'No purchase orders found',
                              style: TextStyle(fontSize: 18, color: Colors.grey[600]),
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Year: $selectedYear',
                              style: TextStyle(color: Colors.grey[500]),
                            ),
                            if (hasActiveFilters) ...[
                              SizedBox(height: 16),
                              ElevatedButton.icon(
                                onPressed: _clearAllFilters,
                                icon: Icon(Icons.filter_alt_off),
                                label: Text('Clear Filters'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.blue,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ],
                          ],
                        ),
                      )
                    : ListView.builder(
                        itemCount: filteredOrders.length,
                        itemBuilder: (context, index) {
                          final po = filteredOrders[index];
                          return PurchaseOrderCard(
                            purchaseOrder: po,
                            baseURL: widget.baseURL,
                            apiToken: widget.apiToken,
                            fetchAttachments: fetchPOAttachments,
                            downloadAndOpenFile: downloadAndOpenFile,
                            fetchTrackingData: fetchTrackingData,
                            // ADDED: Pass the new workflow functions
                            submitWorkflowAction: submitWorkflowAction,
                            getWorkflowActions: getWorkflowActions,
                            showRejectionDialog: _showRejectionDialog,
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactFilterSection() {
    return Card(
      margin: EdgeInsets.all(8),
      elevation: 2,
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Year',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                    SizedBox(height: 4),
                    Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey[400]!),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: DropdownButton<String>(
                          value: selectedYear,
                          onChanged: (String? newValue) {
                            if (newValue != null) {
                              setState(() {
                                selectedYear = newValue;
                              });
                              fetchPurchaseOrders();
                            }
                          },
                          items: years.map<DropdownMenuItem<String>>((String value) {
                            return DropdownMenuItem<String>(
                              value: value,
                              child: Text(value),
                            );
                          }).toList(),
                          underline: SizedBox(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Search',
                        style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                      ),
                      SizedBox(height: 4),
                      TextField(
                        controller: searchController,
                        decoration: InputDecoration(
                          hintText: 'PO, Supplier, Status...',
                          prefixIcon: Icon(Icons.search, size: 20),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          isDense: true,
                        ),
                        onChanged: _searchOrders,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                    _filtersExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                  ),
                  onPressed: () {
                    setState(() {
                      _filtersExpanded = !_filtersExpanded;
                    });
                  },
                  tooltip: _filtersExpanded ? 'Hide filters' : 'Show filters',
                ),
              ],
            ),

            if (_filtersExpanded) ...[
              SizedBox(height: 12),
              Divider(),
              SizedBox(height: 8),

              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cost Center',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                  SizedBox(height: 4),
                  Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey[400]!),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: DropdownButton<String>(
                      value: currentCostCenterFilter,
                      isExpanded: true,
                      underline: SizedBox(),
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      items: [
                        DropdownMenuItem<String>(
                          value: 'All',
                          child: Text(
                            'All Cost Centers',
                            style: TextStyle(fontSize: 14),
                          ),
                        ),
                        ...dynamicCostCenterList.map((costCenter) {
                          final count = dynamicCostCenterCounts[costCenter] ?? 0;
                          return DropdownMenuItem<String>(
                            value: costCenter,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    costCenter,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 14),
                                  ),
                                ),
                                SizedBox(width: 8),
                                Container(
                                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    count.toString(),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.blue,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                      onChanged: (String? newValue) {
                        if (newValue != null) {
                          _filterByCostCenter(newValue);
                        }
                      },
                    ),
                  ),
                ],
              ),

              SizedBox(height: 12),

              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Workflow State',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                  SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _buildCompactWorkflowChip('All', purchaseOrders.length),
                      ...dynamicWorkflowCounts.entries.map((entry) {
                        return _buildCompactWorkflowChip(entry.key, entry.value);
                      }).toList(),
                    ],
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCompactWorkflowChip(String workflowState, int count) {
    final isSelected = currentWorkflowFilter == workflowState;
    final color = _getWorkflowColor(workflowState);

    return ChoiceChip(
      label: Text(
        '${_truncateText(workflowState, 12)} ($count)',
        style: TextStyle(
          fontSize: 12,
          color: isSelected ? Colors.white : color,
        ),
      ),
      selected: isSelected,
      backgroundColor: color.withOpacity(0.1),
      selectedColor: color,
      onSelected: (bool selected) {
        _filterByWorkflowState(workflowState);
      },
    );
  }

  String _truncateText(String text, int maxLength) {
    if (text.length <= maxLength) return text;
    return text.substring(0, maxLength) + '...';
  }
}

class PurchaseOrderCard extends StatelessWidget {
  final dynamic purchaseOrder;
  final String baseURL;
  final String apiToken;
  final Future<List<dynamic>> Function(String) fetchAttachments;
  final Future<void> Function(String, String, BuildContext) downloadAndOpenFile;
  final Future<Map<String, dynamic>> Function({
    required String materialRequest,
    required String itemCode,
    required String costCenter,
  }) fetchTrackingData;
  // ADDED: New workflow functions
  final Future<void> Function(String, String, {String? reason}) submitWorkflowAction;
  final Future<List<String>> Function(String) getWorkflowActions;
  final Future<void> Function(BuildContext, String) showRejectionDialog;

  const PurchaseOrderCard({
    Key? key,
    required this.purchaseOrder,
    required this.baseURL,
    required this.apiToken,
    required this.fetchAttachments,
    required this.downloadAndOpenFile,
    required this.fetchTrackingData,
    // ADDED: New parameters
    required this.submitWorkflowAction,
    required this.getWorkflowActions,
    required this.showRejectionDialog,
  }) : super(key: key);

  String _getSafeString(dynamic value) {
    if (value == null) return 'N/A';
    if (value is String) return value;
    if (value is int) return value.toString();
    if (value is double) return value.toString();
    return value.toString();
  }

  double _getSafeDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  String _formatDate(dynamic dateString) {
    if (dateString == null) return 'N/A';
    final String dateStr = _getSafeString(dateString);
    return dateStr.split(' ')[0];
  }

  String _formatAmount(dynamic amount) {
    return _getSafeDouble(amount).toStringAsFixed(2);
  }

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'completed':
      case 'approved':
      case 'submitted':
        return Colors.green;
      case 'cancelled':
      case 'rejected':
        return Colors.red;
      case 'to receive':
      case 'to bill':
      case 'to receive and bill':
      case 'draft':
      case 'pending approval':
      case 'pending':
        return Colors.orange;
      default:
        return Colors.blue;
    }
  }

  @override
  Widget build(BuildContext context) {
    final workflowState = _getSafeString(purchaseOrder['workflow_state'] ?? purchaseOrder['status']);
    final costCenter = _getSafeString(purchaseOrder['cost_center']);
    final items = purchaseOrder['items'] ?? [];

    return Card(
      margin: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      elevation: 1,
      child: ListTile(
        leading: Container(
          width: 4,
          decoration: BoxDecoration(
            color: _getStatusColor(workflowState),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        title: Text(
          _getSafeString(purchaseOrder['name']),
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Supplier: ${_getSafeString(purchaseOrder['supplier'])}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            SizedBox(height: 2),
            Text('Date: ${_formatDate(purchaseOrder['transaction_date'])}'),
            SizedBox(height: 2),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: _getStatusColor(workflowState).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: _getStatusColor(workflowState).withOpacity(0.3)),
                  ),
                  child: Text(
                    workflowState,
                    style: TextStyle(
                      fontSize: 11,
                      color: _getStatusColor(workflowState),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (costCenter != 'N/A' && costCenter != 'Unknown')
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.purple.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: Colors.purple.withOpacity(0.3)),
                    ),
                    child: Text(
                      costCenter,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.purple,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${_formatAmount(purchaseOrder['grand_total'])}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.green[700],
              ),
            ),
            if (items is List && items.isNotEmpty)
              Text(
                '${items.length} items',
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey[600],
                ),
              ),
          ],
        ),
        onTap: () {
          _showPODetails(context, purchaseOrder);
        },
      ),
    );
  }

  void _showPODetails(BuildContext context, dynamic purchaseOrder) {
    final workflowState = _getSafeString(purchaseOrder['workflow_state'] ?? purchaseOrder['status']);
    final costCenter = _getSafeString(purchaseOrder['cost_center']);
    final items = purchaseOrder['items'] ?? [];

    showDialog(
      context: context,
      builder: (context) => Dialog(
        insetPadding: EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 1000,
            maxHeight: MediaQuery.of(context).size.height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.blueGrey[50],
                  borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
                ),
                child: Row(
                  children: [
                    Image.asset(
                      'lib/invoice_logo.png',
                      height: 24,
                      width: 24,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'PO Details: ${_getSafeString(purchaseOrder['name'])}',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.blueGrey[800],
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildDetailSection(
                        title: 'Basic Information',
                        children: [
                          _buildDetailRow('Supplier', _getSafeString(purchaseOrder['supplier'])),
                          _buildDetailRow('Date', _formatDate(purchaseOrder['transaction_date'])),
                          _buildDetailRow('Workflow State', workflowState, 
                            valueColor: _getStatusColor(workflowState)),
                          if (costCenter != 'N/A' && costCenter != 'Unknown')
                            _buildDetailRow('Cost Center', costCenter, 
                              valueColor: Colors.purple),
                          _buildDetailRow('Total Amount', '${_formatAmount(purchaseOrder['grand_total'])}',
                            valueStyle: TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
                        ],
                      ),

                      // ADDED: Workflow Actions Section
                      SizedBox(height: 20),
                      _buildWorkflowActionsSection(context, purchaseOrder['name'], workflowState),
                      SizedBox(height: 20),
                      _buildAttachmentsButton(context, purchaseOrder['name']),
                      SizedBox(height: 20),
                      _buildItemsTable(context, items, purchaseOrder['name']),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ADDED: Workflow Actions Section for Purchase Order
  Widget _buildWorkflowActionsSection(BuildContext context, String poName, String currentState) {
    return _buildDetailSection(
      title: 'Workflow Actions',
      children: [
        Center(
          child: FutureBuilder<List<String>>(
            future: getWorkflowActions(poName),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return Container(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 8),
                      Text('Loading workflow actions...'),
                    ],
                  ),
                );
              }

              if (snapshot.hasError) {
                print('Error loading workflow actions: ${snapshot.error}');
                return Container(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Icon(Icons.error, color: Colors.red, size: 48),
                      SizedBox(height: 8),
                      Text(
                        'Error loading workflow actions',
                        style: TextStyle(color: Colors.red),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Please check console for details',
                        style: TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    ],
                  ),
                );
              }

              final actions = snapshot.data ?? [];

              if (actions.isEmpty) {
                return Container(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Icon(Icons.info, color: Colors.blue, size: 48),
                      SizedBox(height: 8),
                      Text(
                        'No workflow actions available',
                        style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Current State: $currentState',
                        style: TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    ],
                  ),
                );
              }

              return Column(
                children: [
                  Text(
                    'Available Actions for "$currentState" state:',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Colors.blueGrey[700],
                    ),
                  ),
                  SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    children: actions.map((action) {
                      Color buttonColor;
                      IconData icon;
                      switch (action.toLowerCase()) {
                        case 'approve':
                          buttonColor = Colors.green;
                          icon = Icons.check_circle;
                          break;
                        case 'reject':
                          buttonColor = Colors.red;
                          icon = Icons.cancel;
                          break;
                        case 'cancel':
                          buttonColor = Colors.orange;
                          icon = Icons.block;
                          break;
                        case 'submit':
                          buttonColor = Colors.blue;
                          icon = Icons.send;
                          break;
                        case 'close':
                          buttonColor = Colors.grey;
                          icon = Icons.lock;
                          break;
                        case 'reopen':
                          buttonColor = Colors.teal;
                          icon = Icons.refresh;
                          break;
                        default:
                          buttonColor = Colors.blue;
                          icon = Icons.play_arrow;
                      }

                      return ElevatedButton.icon(
                        onPressed: () async {
                          // For reject action, show the rejection dialog with reason field
                          if (action.toLowerCase() == 'reject') {
                            await showRejectionDialog(context, poName);
                          } else {
                            // For other actions, show confirmation dialog
                            bool shouldProceed = await showDialog(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: Text('Confirm $action'),
                                content: Text('Are you sure you want to $action this Purchase Order?'),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.of(context).pop(false),
                                    child: Text('Cancel'),
                                  ),
                                  ElevatedButton(
                                    onPressed: () => Navigator.of(context).pop(true),
                                    style: ElevatedButton.styleFrom(backgroundColor: buttonColor),
                                    child: Text('Confirm $action'),
                                  ),
                                ],
                              ),
                            );

                            if (shouldProceed == true) {
                              await submitWorkflowAction(poName, action);
                              Navigator.of(context).pop(); // Close the details dialog
                            }
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: buttonColor,
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        ),
                        icon: Icon(icon, size: 20),
                        label: Text(
                          action.toUpperCase(),
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAttachmentsButton(BuildContext context, String poName) {
    return _buildDetailSection(
      title: 'Attachments',
      children: [
        Center(
          child: ElevatedButton.icon(
            onPressed: () async {
              _showAttachmentsDialog(context, poName);
            },
            icon: Icon(Icons.attach_file),
            label: Text('View Attachments'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  void _showAttachmentsDialog(BuildContext context, String poName) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Image.asset(
              'lib/invoice_logo.png',
              height: 20,
              width: 20,
            ),
            SizedBox(width: 8),
            Text('Attachments for $poName'),
          ],
        ),
        content: FutureBuilder<List<dynamic>>(
          future: fetchAttachments(poName),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return Container(
                height: 100,
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('Loading attachments...'),
                    ],
                  ),
                ),
              );
            }

            if (snapshot.hasError) {
              return Container(
                height: 100,
                child: Center(
                  child: Text('Error loading attachments: ${snapshot.error}'),
                ),
              );
            }

            final attachments = snapshot.data ?? [];

            if (attachments.isEmpty) {
              return Container(
                height: 100,
                child: Center(
                  child: Text('No attachments found'),
                ),
              );
            }

            return Container(
              width: double.maxFinite,
              height: 300,
              child: ListView.builder(
                itemCount: attachments.length,
                itemBuilder: (context, index) {
                  final attachment = attachments[index];
                  final fileName = _getSafeString(attachment['file_name']);
                  final fileUrl = _getSafeString(attachment['file_url']);
                  
                  return Card(
                    margin: EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: Icon(Icons.attach_file, color: Colors.orange),
                      title: Text(
                        fileName,
                        style: TextStyle(fontSize: 14),
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        icon: Icon(Icons.download, size: 20),
                        onPressed: () => downloadAndOpenFile(fileUrl, fileName, context),
                        tooltip: 'Download and open $fileName',
                      ),
                      onTap: () => downloadAndOpenFile(fileUrl, fileName, context),
                    ),
                  );
                },
              ),
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailSection({required String title, required List<Widget> children}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Colors.blueGrey[800],
          ),
        ),
        SizedBox(height: 12),
        Container(
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.grey[50],
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.grey[300]!),
          ),
          child: Column(
            children: children,
          ),
        ),
      ],
    );
  }

  Widget _buildDetailRow(String label, String value, {Color? valueColor, TextStyle? valueStyle}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 120,
            child: Text(
              '$label:',
              style: TextStyle(fontWeight: FontWeight.w600, color: Colors.grey[700]),
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              style: valueStyle ?? TextStyle(
                color: valueColor ?? Colors.grey[800],
              ),
            ),
          ),
        ],
      )
    );
  }

  Widget _buildItemsTable(BuildContext context, List<dynamic> items, String poName) {
    if (items.isEmpty) {
      return _buildDetailSection(
        title: 'Items',
        children: [
          Center(
            child: Text(
              'No items found for this purchase order',
              style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic),
            ),
          ),
        ],
      );
    }

    return _buildDetailSection(
      title: 'Items (${items.length})',
      children: [
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey[400]!),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: Colors.blueGrey[50],
                  border: Border(bottom: BorderSide(color: Colors.grey[400]!)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: Text(
                          'Item Description',
                          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey[800]),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Qty',
                          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey[800]),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Rate',
                          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey[800]),
                          textAlign: TextAlign.right,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Amount',
                          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey[800]),
                          textAlign: TextAlign.right,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Tracking',
                          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey[800]),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              ...items.asMap().entries.map<Widget>((entry) {
                final index = entry.key;
                final item = entry.value;

                final itemName = _getSafeString(item['item_name'] ?? item['item_code'] ?? 'Unnamed Item');
                final itemCode = _getSafeString(item['item_code']);
                final qty = _getSafeString(item['qty'] ?? '0');
                final rate = _formatAmount(item['rate'] ?? 0);
                final amount = _formatAmount(item['amount'] ?? 0);
                final itemCostCenter = _getSafeString(item['cost_center'] ?? item['item_cost_center']);

                return Container(
                  decoration: BoxDecoration(
                    color: index.isEven ? Colors.white : Colors.grey[50],
                    border: Border(bottom: BorderSide(color: Colors.grey[300]!)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    itemName,
                                    style: TextStyle(fontWeight: FontWeight.w500),
                                  ),
                                  if (itemCode != 'N/A' && itemCode != itemName && itemCode != 'Unknown')
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4.0),
                                      child: Text(
                                        'Code: $itemCode',
                                        style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Text(
                                qty,
                                textAlign: TextAlign.center,
                                style: TextStyle(fontWeight: FontWeight.w500),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                rate,
                                textAlign: TextAlign.right,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                amount,
                                textAlign: TextAlign.right,
                                style: TextStyle(fontWeight: FontWeight.w500, color: Colors.green[700]),
                              ),
                            ),
                            Expanded(
                              child: Center(
                                child: IconButton(
                                  icon: Icon(Icons.history, color: Colors.blue),
                                  onPressed: () {
                                    _showTrackingDialog(
                                      context, 
                                      poName, 
                                      itemCode, 
                                      itemCostCenter,
                                      itemName
                                    );
                                  },
                                  tooltip: 'View Tracking History',
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (itemCostCenter != 'N/A' && itemCostCenter != 'Unknown')
                          Padding(
                            padding: const EdgeInsets.only(top: 8.0),
                            child: Row(
                              children: [
                                Icon(Icons.business, size: 12, color: Colors.purple),
                                SizedBox(width: 4),
                                Text(
                                  'Cost Center: $itemCostCenter',
                                  style: TextStyle(
                                    color: Colors.purple[600],
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ],
          ),
        ),

        Container(
          margin: EdgeInsets.only(top: 8),
          decoration: BoxDecoration(
            color: Colors.blueGrey[100],
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: Colors.grey[400]!),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    'Grand Total',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                Expanded(
                  child: SizedBox(),
                ),
                Expanded(
                  child: SizedBox(),
                ),
                Expanded(
                  child: Text(
                    _formatAmount(purchaseOrder['grand_total']),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Colors.green[700],
                    ),
                  ),
                ),
                Expanded(
                  child: SizedBox(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showTrackingDialog(BuildContext context, String materialRequest, String itemCode, String costCenter, String itemName) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog(
        insetPadding: EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 800,
            maxHeight: MediaQuery.of(context).size.height * 0.8,
          ),
          child: Scaffold(
            appBar: AppBar(
              title: Row(
                children: [
                  Image.asset(
                    'lib/invoice_logo.png',
                    height: 24,
                    width: 24,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Item Tracking History',
                          style: TextStyle(fontSize: 16),
                        ),
                        Text(
                          'PO: $materialRequest',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  icon: Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            body: FutureBuilder<Map<String, dynamic>>(
              future: fetchTrackingData(
                materialRequest: materialRequest,
                itemCode: itemCode,
                costCenter: costCenter,
              ),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text(
                          'Loading tracking data...',
                          style: TextStyle(color: Colors.grey[600]),
                        ),
                      ],
                    ),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.error_outline, size: 64, color: Colors.red),
                        SizedBox(height: 16),
                        Text(
                          'Unable to load tracking data',
                          style: TextStyle(fontSize: 16, color: Colors.red),
                        ),
                        SizedBox(height: 8),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 32),
                          child: Text(
                            'Error: ${snapshot.error}',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey[600]),
                          ),
                        ),
                        SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(Icons.close),
                          label: Text('Close'),
                        ),
                      ],
                    ),
                  );
                }

                final trackingData = snapshot.data ?? {};
                
                // Calculate remaining quantities
                double mrQty = _getSafeDouble(trackingData['mr_qty'] ?? 0);
                double mrQtyStopped = _getSafeDouble(trackingData['mr_qty_stopped'] ?? 0);
                double poQty = _getSafeDouble(trackingData['po_qty'] ?? 0);
                double poPreclosedQty = _getSafeDouble(trackingData['po_preclosed_qty'] ?? 0);
                double prQty = _getSafeDouble(trackingData['pr_qty'] ?? 0);
                double grnAppQty = _getSafeDouble(trackingData['pr_approveqty'] ?? 0);

                double remainingInPO = 0;
                double remainingInMR = 0;

                if (prQty > (poQty + poPreclosedQty)) {
                  remainingInPO = prQty - (poQty + poPreclosedQty);
                }

                if ((poQty + poPreclosedQty) > (mrQty + mrQtyStopped)) {
                  remainingInMR = (poQty + poPreclosedQty) - (mrQty + mrQtyStopped);
                }

                return SingleChildScrollView(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Item Information Card
                      Card(
                        elevation: 2,
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Item Details',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.blueGrey[800],
                                ),
                              ),
                              SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: _buildInfoItem('Item Code', itemCode),
                                  ),
                                  Expanded(
                                    child: _buildInfoItem('Cost Center', costCenter),
                                  ),
                                ],
                              ),
                              SizedBox(height: 8),
                              _buildInfoItem('Item Name', itemName),
                            ],
                          ),
                        ),
                      ),

                      SizedBox(height: 20),

                      // Tracking Summary Header
                      Center(
                        child: Text(
                          'Tracking Summary',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.blue[700],
                          ),
                        ),
                      ),

                      SizedBox(height: 16),

                      // Responsive Tracking Cards
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final isWide = constraints.maxWidth > 600;
                          return GridView.count(
                            shrinkWrap: true,
                            physics: NeverScrollableScrollPhysics(),
                            crossAxisCount: isWide ? 3 : 2,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                            childAspectRatio: isWide ? 1.2 : 1.1,
                            padding: EdgeInsets.symmetric(horizontal: 8),
                            children: [
                              _buildEnhancedTrackingCard(
                                title: 'Material Request',
                                value: mrQty.toStringAsFixed(2),
                                color: Colors.blue,
                                icon: Icons.list_alt,
                                description: 'Total requested quantity',
                              ),
                              _buildEnhancedTrackingCard(
                                title: 'MR Stopped',
                                value: mrQtyStopped.toStringAsFixed(2),
                                color: Colors.orange,
                                icon: Icons.pause_circle,
                                description: 'Cancelled/stopped quantity',
                              ),
                              _buildEnhancedTrackingCard(
                                title: 'Purchase Order',
                                value: poQty.toStringAsFixed(2),
                                color: Colors.green,
                                icon: Icons.shopping_cart,
                                description: 'Ordered quantity',
                                warning: remainingInMR > 0 
                                    ? '${remainingInMR.toStringAsFixed(2)} exceeds MR'
                                    : null,
                              ),
                              _buildEnhancedTrackingCard(
                                title: 'PO Preclosed',
                                value: poPreclosedQty.toStringAsFixed(2),
                                color: Colors.purple,
                                icon: Icons.check_circle,
                                description: 'Pre-closed quantity',
                              ),
                              _buildEnhancedTrackingCard(
                                title: 'Goods Received',
                                value: prQty.toStringAsFixed(2),
                                color: Colors.teal,
                                icon: Icons.inventory,
                                description: 'Received quantity',
                                warning: remainingInPO > 0 
                                    ? '${remainingInPO.toStringAsFixed(2)} remaining'
                                    : null,
                              ),
                              _buildEnhancedTrackingCard(
                                title: 'GRN/SRN Under Approval',
                                value: grnAppQty.toStringAsFixed(2),
                                color: Colors.purple,
                                icon: Icons.check_circle,
                                description: 'GRN/SRN under Approval',
                              ),
                              _buildSummaryCard(
                                totalOrdered: (poQty + poPreclosedQty),
                                totalReceived: prQty,
                                totalRequested: (mrQty + mrQtyStopped),
                              ),
                            ],
                          );
                        },
                      ),

                      SizedBox(height: 20),

                      // Status Summary
                      Card(
                        elevation: 2,
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Status Summary',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.blueGrey[800],
                                ),
                              ),
                              SizedBox(height: 12),
                              _buildStatusIndicator(
                                'Material Request Fulfillment',
                                (mrQty + mrQtyStopped) > 0 
                                    ? ((poQty + poPreclosedQty) / (mrQty + mrQtyStopped)) * 100
                                    : 0,
                              ),
                              SizedBox(height: 8),
                              _buildStatusIndicator(
                                'Purchase Order Completion',
                                (poQty + poPreclosedQty) > 0 
                                    ? (prQty / (poQty + poPreclosedQty)) * 100
                                    : 0,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            bottomNavigationBar: Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: Colors.grey[300]!)),
              ),
              child: Row(
                children: [
                  Icon(Icons.info, size: 16, color: Colors.blue),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'All quantities are in the same unit of measurement',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                  ),
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('Close'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Colors.grey[600],
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: 4),
        Text(
          value.isNotEmpty ? value : 'N/A',
          style: TextStyle(
            fontSize: 14,
            color: Colors.blueGrey[800],
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildEnhancedTrackingCard({
    required String title,
    required String value,
    required Color color,
    required IconData icon,
    required String description,
    String? warning,
  }) {
    return Card(
      elevation: 3,
      child: Container(
        padding: EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: color, width: 4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: color),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            
            SizedBox(height: 8),
            
            Text(
              value,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            
            SizedBox(height: 4),
            
            Text(
              description,
              style: TextStyle(
                fontSize: 11,
                color: Colors.grey[600],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            
            if (warning != null) ...[
              SizedBox(height: 8),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Colors.orange.withOpacity(0.3)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning, size: 12, color: Colors.orange),
                    SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        warning,
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.orange[700],
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard({
    required double totalOrdered,
    required double totalReceived,
    required double totalRequested,
  }) {
    final completionRate = totalOrdered > 0 ? (totalReceived / totalOrdered) * 100 : 0;
    
    return Card(
      elevation: 3,
      child: Container(
        padding: EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: Colors.blueGrey, width: 4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.summarize, size: 20, color: Colors.blueGrey),
                SizedBox(width: 8),
                Text(
                  'Summary',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.blueGrey,
                  ),
                ),
              ],
            ),
            
            SizedBox(height: 8),
            
            _buildSummaryItem('Total Ordered', totalOrdered.toStringAsFixed(2)),
            _buildSummaryItem('Total Received', totalReceived.toStringAsFixed(2)),
            _buildSummaryItem('Completion', '${completionRate.toStringAsFixed(1)}%'),
            
            SizedBox(height: 8),
            
            LinearProgressIndicator(
              value: completionRate / 100,
              backgroundColor: Colors.grey[300],
              //color: _getProgressColor(completionRate),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryItem(String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11, color: Colors.grey[600]),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Colors.blueGrey[800],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusIndicator(String label, double percentage) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 14, color: Colors.grey[700]),
            ),
            Text(
              '${percentage.toStringAsFixed(1)}%',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: _getProgressColor(percentage),
              ),
            ),
          ],
        ),
        SizedBox(height: 4),
        LinearProgressIndicator(
          value: percentage / 100,
          backgroundColor: Colors.grey[300],
          color: _getProgressColor(percentage),
        ),
      ],
    );
  }

  Color _getProgressColor(double percentage) {
    if (percentage >= 90) return Colors.green;
    if (percentage >= 70) return Colors.blue;
    if (percentage >= 50) return Colors.orange;
    return Colors.red;
  }
}
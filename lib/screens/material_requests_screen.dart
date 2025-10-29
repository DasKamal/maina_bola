import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'dart:convert';
import 'dart:io';

class MaterialRequestsScreen extends StatefulWidget {
  final String baseURL;
  final String apiToken;

  const MaterialRequestsScreen({Key? key, required this.baseURL, required this.apiToken}) : super(key: key);

  @override
  _MaterialRequestsScreenState createState() => _MaterialRequestsScreenState();
}

class _MaterialRequestsScreenState extends State<MaterialRequestsScreen> {
  List<dynamic> materialRequests = [];
  List<dynamic> filteredRequests = [];
  bool isLoading = true;
  String selectedYear = DateTime.now().year.toString();
  List<String> years = [];
  String currentStatusFilter = 'All';
  bool _filtersExpanded = false;

  TextEditingController searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initializeYears();
    fetchMaterialRequests();
  }

  void _initializeYears() {
    int currentYear = DateTime.now().year;
    years = [];
    for (int i = currentYear; i >= 2020; i--) {
      years.add(i.toString());
    }
  }

  Future<void> fetchMaterialRequests() async {
    setState(() {
      isLoading = true;
      materialRequests.clear();
      filteredRequests.clear();
    });

    try {
      final uri = Uri.parse('${widget.baseURL}/api/method/frappe.desk.reportview.get');

      final body = {
        "doctype": "Material Request",
        "fields": [
          "name",
          "material_request_type",
          "transaction_date",
          "workflow_state",
          "status",
          "schedule_date",
          "cost_center_name",
          "`tabMaterial Request Item`.`item_code`",
          "`tabMaterial Request Item`.`item_name`",
          "`tabMaterial Request Item`.`qty`",
          "`tabMaterial Request Item`.`uom`",
          "`tabMaterial Request Item`.`cost_center` as item_cost_center"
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

        final Map<String, dynamic> requestsMap = {};

        for (final row in rawData) {
          final mrName = row[0]?.toString() ?? '';
          if (mrName.isEmpty) continue;

          if (!requestsMap.containsKey(mrName)) {
            requestsMap[mrName] = {
              'name': mrName,
              'material_request_type': row[1] ?? 'Unknown',
              'transaction_date': row[2] ?? '',
              'workflow_state': row[3] ?? row[4] ?? 'Unknown',
              'status': row[4] ?? 'Unknown',
              'schedule_date': row[5] ?? '',
              'cost_center_name': row[6] ?? 'Unknown',
              'items': [],
            };
          }

          final itemCode = row[7]?.toString();
          if (itemCode != null && itemCode.isNotEmpty) {
            final item = {
              'item_code': itemCode,
              'item_name': row[8] ?? itemCode,
              'qty': row[9] ?? 0,
              'uom': row[10] ?? 'Nos',
              'cost_center': row[11] ?? 'Unknown',
            };
            requestsMap[mrName]['items'].add(item);
          }
        }

        final requestsWithItems = requestsMap.values.toList();
        
        setState(() {
          materialRequests = requestsWithItems;
          filteredRequests = List.from(requestsWithItems);
          isLoading = false;
        });

        //print('Completed loading ${requestsWithItems.length} material requests');
        
      } else {
        //print('API Error: ${response.statusCode} ${response.body}');
        _showErrorDialog('Failed to load material requests: ${response.statusCode}');
      }
    } catch (e) {
      print('Error in fetch method: $e');
      _showErrorDialog('Failed to load material requests: $e');
    } finally {
      setState(() {
        isLoading = false;
      });
    }
  }

  // ALTERNATIVE: Submit workflow action using document update
  Future<void> submitWorkflowAction(String mrName, String action, {String? reason}) async {
    try {
      print('Submitting workflow action: $action for $mrName');

      // Map actions to status/workflow_state values
      final statusMapping = _getStatusMapping(action);
      
      final uri = Uri.parse('${widget.baseURL}/api/resource/Material Request/$mrName');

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
        print('Document updated successfully: $action for $mrName');
        print('Response: $decoded');
        
        // Add comment if reason is provided (for reject action)
        if (action.toLowerCase() == 'reject' && reason != null && reason.isNotEmpty) {
          await _addComment(mrName, 'Rejection Reason: $reason');
        }
        
        // Show success message
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully $action Material Request $mrName'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 3),
          ),
        );
        
        // Refresh the data
        fetchMaterialRequests();
        
      } else {
        print('Document update failed: ${response.statusCode} ${response.body}');
        
        // Try alternative method if the first one fails
        await _tryAlternativeUpdateMethod(mrName, action, reason: reason);
      }
    } catch (e) {
      print('Error submitting workflow action: $e');
      _showErrorDialog('Failed to submit workflow action: $e');
    }
  }

  // Alternative method using Frappe client API
  Future<void> _tryAlternativeUpdateMethod(String mrName, String action, {String? reason}) async {
    try {
      print('Trying alternative update method for $action');
      
      final uri = Uri.parse('${widget.baseURL}/api/method/frappe.client.set_value');
      
      final statusMapping = _getStatusMapping(action);
      
      final body = {
        "doctype": "Material Request",
        "name": mrName,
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
          await _addComment(mrName, 'Rejection Reason: $reason');
        }
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully $action Material Request $mrName'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 3),
          ),
        );
        fetchMaterialRequests();
      } else {
        throw Exception('Alternative method also failed: ${response.statusCode}');
      }
    } catch (e) {
      print('Alternative method error: $e');
      rethrow;
    }
  }

  // Add comment to the material request
  Future<void> _addComment(String mrName, String comment) async {
    try {
      final uri = Uri.parse('${widget.baseURL}/api/method/frappe.desk.form.utils.add_comment');

      final body = {
        "reference_doctype": "Material Request",
        "reference_name": mrName,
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

  // Map actions to status values
  Map<String, String> _getStatusMapping(String action) {
    action = action.toLowerCase();
    switch (action) {
      case 'send to pmo':
        return {'workflow_state': 'Approval By PMO'};
      case 'reject':
        return {'workflow_state': 'Draft' ,'docstatus': '0'};
      case 'approve':
        return {'workflow_state': 'Approved', 'docstatus': '1'};
      case 'final approve':
        return {'workflow_state': 'Approved',  'docstatus': '1'};
      case 'request revision':
        return {'workflow_state': 'Draft',  'docstatus': '0'};
      case 'submit':
        return {'workflow_state': 'Approval By PM',  'docstatus': '0'};
      case 'close':
        return {'workflow_state': 'Completed',  'docstatus': '0'};
      default:
        return {'workflow_state': 'Pending', 'docstatus': '0'};
    }
  }

  // Get workflow actions using state-based logic
  Future<List<String>> getWorkflowActions(String mrName) async {
    try {
      print('Getting workflow actions for: $mrName');
      
      // Get the current document state
      final mr = materialRequests.firstWhere((mr) => mr['name'] == mrName);
      final currentState = mr['workflow_state'] ?? mr['status'];
      
      print('Current state: $currentState');
      
      // Define possible transitions based on state
      return _getTransitionsForState(currentState);
    } catch (e) {
      print('Error getting workflow actions: $e');
      return [];
    }
  }

  // Helper method to determine transitions based on workflow state
  List<String> _getTransitionsForState(String state) {
    state = state.toLowerCase();
    
    // Customize this based on your actual workflow states and transitions
    if (state == 'pending with gm business developments') {
      return ['Final Approve', 'Reject'];
    } else if (state == 'approval by pm') {
      return ['Send To PMO', 'Reject'];
    } else if (state == 'approval by pmo') {
      return ['Approve', 'Reject'];
    } else if (state == 'approved') {
      return [];
    } else if (state == 'rejected') {
      return ['Reopen', 'Cancel'];
    } else {
      return []; // Default actions
    }
  }

  // Show rejection dialog with mandatory reason field
  Future<void> _showRejectionDialog(BuildContext context, String mrName) async {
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
            Text('Reject Material Request'),
          ],
        ),
        content: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('You are about to reject Material Request: $mrName'),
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
                'This reason will be added as a comment to the material request.',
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
                await submitWorkflowAction(mrName, 'Reject', reason: reasonController.text.trim());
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

  Future<List<dynamic>> fetchMRAttachments(String mrName) async {
    try {
      final uri = Uri.parse('${widget.baseURL}/api/method/frappe.client.get_list');

      final body = {
        "doctype": "File",
        "fields": ["name", "file_name", "file_url"],
        "filters": [
          ["attached_to_name", "=", mrName],
          ["attached_to_doctype", "=", "Material Request"]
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
        
        print('Fetched ${message.length} attachments for $mrName');
        return message is List ? message : [];
      } else {
        print('Attachment fetch failed for $mrName: ${response.statusCode}');
        return [];
      }
    } catch (e) {
      print('Error fetching attachments for $mrName: $e');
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
        
        print('Fetched tracking data for $itemCode: $trackingData');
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

  void _showErrorDialog(String message) {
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
        content: SingleChildScrollView(
          child: Text(message),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  void _searchRequests(String query) {
    setState(() {
      if (query.isEmpty) {
        filteredRequests = List.from(materialRequests);
      } else {
        filteredRequests = materialRequests
            .where((mr) {
              final name = _getSafeString(mr['name']);
              final requestType = _getSafeString(mr['material_request_type']);
              final workflowState = _getSafeString(mr['workflow_state'] ?? mr['status']);
              final costCenter = _getSafeString(mr['cost_center_name']);
              return name.toLowerCase().contains(query.toLowerCase()) ||
                     requestType.toLowerCase().contains(query.toLowerCase()) ||
                     workflowState.toLowerCase().contains(query.toLowerCase()) ||
                     costCenter.toLowerCase().contains(query.toLowerCase());
            })
            .toList();
      }
    });
  }

  void _filterByStatus(String status) {
    setState(() {
      currentStatusFilter = status;
      _applyFilters();
    });
  }

  void _applyFilters() {
    List<dynamic> filtered = List.from(materialRequests);

    if (currentStatusFilter != 'All') {
      filtered = filtered.where((mr) {
        final currentStatus = _getSafeString(mr['workflow_state'] ?? mr['status']);
        return currentStatus == currentStatusFilter;
      }).toList();
    }

    setState(() {
      filteredRequests = filtered;
      searchController.clear();
    });
  }

  void _clearAllFilters() {
    setState(() {
      currentStatusFilter = 'All';
      searchController.clear();
      filteredRequests = List.from(materialRequests);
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

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'completed':
      case 'approved':
      case 'submitted':
        return Colors.green;
      case 'cancelled':
      case 'rejected':
        return Colors.red;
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

  Map<String, int> get dynamicStatusCounts {
    final counts = <String, int>{};
    for (final request in materialRequests) {
      final status = _getSafeString(request['workflow_state'] ?? request['status'] ?? 'Unknown');
      counts[status] = (counts[status] ?? 0) + 1;
    }
    return counts;
  }

  @override
  Widget build(BuildContext context) {
    final hasActiveFilters = currentStatusFilter != 'All';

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
                        if (currentStatusFilter != 'All')
                          Chip(
                            label: Text('Status: $currentStatusFilter'),
                            deleteIcon: Icon(Icons.close, size: 16),
                            onDeleted: () => _filterByStatus('All'),
                            backgroundColor: Colors.blue[100],
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

          Expanded(
            child: isLoading && materialRequests.isEmpty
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
                          'Loading material requests...',
                          style: TextStyle(color: Colors.grey[600]),
                        ),
                      ],
                    ),
                  )
                : filteredRequests.isEmpty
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
                            Icon(Icons.inventory, size: 64, color: Colors.grey[400]),
                            SizedBox(height: 16),
                            Text(
                              'No material requests found',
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
                        itemCount: filteredRequests.length,
                        itemBuilder: (context, index) {
                          final mr = filteredRequests[index];
                          return MaterialRequestCard(
                            materialRequest: mr,
                            baseURL: widget.baseURL,
                            apiToken: widget.apiToken,
                            fetchAttachments: fetchMRAttachments,
                            downloadAndOpenFile: downloadAndOpenFile,
                            fetchTrackingData: fetchTrackingData,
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
                              fetchMaterialRequests();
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
                          hintText: 'MR, Type, Status...',
                          prefixIcon: Icon(Icons.search, size: 20),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          isDense: true,
                        ),
                        onChanged: _searchRequests,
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
                    'Status',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                  SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _buildCompactStatusChip('All', materialRequests.length),
                      ...dynamicStatusCounts.entries.map((entry) {
                        return _buildCompactStatusChip(entry.key, entry.value);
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

  Widget _buildCompactStatusChip(String status, int count) {
    final isSelected = currentStatusFilter == status;
    final color = _getStatusColor(status);

    return ChoiceChip(
      label: Text(
        '${_truncateText(status, 12)} ($count)',
        style: TextStyle(
          fontSize: 12,
          color: isSelected ? Colors.white : color,
        ),
      ),
      selected: isSelected,
      backgroundColor: color.withOpacity(0.1),
      selectedColor: color,
      onSelected: (bool selected) {
        _filterByStatus(status);
      },
    );
  }

  String _truncateText(String text, int maxLength) {
    if (text.length <= maxLength) return text;
    return text.substring(0, maxLength) + '...';
  }
}

class MaterialRequestCard extends StatelessWidget {
  final dynamic materialRequest;
  final String baseURL;
  final String apiToken;
  final Future<List<dynamic>> Function(String) fetchAttachments;
  final Future<void> Function(String, String, BuildContext) downloadAndOpenFile;
  final Future<Map<String, dynamic>> Function({
    required String materialRequest,
    required String itemCode,
    required String costCenter,
  }) fetchTrackingData;
  final Future<void> Function(String, String, {String? reason}) submitWorkflowAction;
  final Future<List<String>> Function(String) getWorkflowActions;
  final Future<void> Function(BuildContext, String) showRejectionDialog;

  const MaterialRequestCard({
    Key? key,
    required this.materialRequest,
    required this.baseURL,
    required this.apiToken,
    required this.fetchAttachments,
    required this.downloadAndOpenFile,
    required this.fetchTrackingData,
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

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'completed':
      case 'approved':
      case 'submitted':
        return Colors.green;
      case 'cancelled':
      case 'rejected':
        return Colors.red;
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
    final workflowState = _getSafeString(materialRequest['workflow_state'] ?? materialRequest['status']);
    final requestType = _getSafeString(materialRequest['material_request_type']);
    final items = materialRequest['items'] ?? [];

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
          _getSafeString(materialRequest['name']),
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Type: $requestType',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            SizedBox(height: 2),
            Text('Date: ${_formatDate(materialRequest['transaction_date'])}'),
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
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.blue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.blue.withOpacity(0.3)),
                  ),
                  child: Text(
                    requestType,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.blue,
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
            if (materialRequest['schedule_date'] != null)
              Text(
                'Due: ${_formatDate(materialRequest['schedule_date'])}',
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey[600],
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
          _showMRDetails(context, materialRequest);
        },
      ),
    );
  }

  void _showMRDetails(BuildContext context, dynamic materialRequest) {
    final workflowState = _getSafeString(materialRequest['workflow_state'] ?? materialRequest['status']);
    final requestType = _getSafeString(materialRequest['material_request_type']);
    final items = materialRequest['items'] ?? [];
    final documentCostCenter = _getSafeString(materialRequest['cost_center_name']);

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
                        'MR Details: ${_getSafeString(materialRequest['name'])}',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.blueGrey[800],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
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
                          _buildDetailRow('Request Type', requestType),
                          _buildDetailRow('Date', _formatDate(materialRequest['transaction_date'])),
                          _buildDetailRow('Workflow State', workflowState, 
                            valueColor: _getStatusColor(workflowState)),
                          if (documentCostCenter != 'N/A' && documentCostCenter != 'Unknown')
                            _buildDetailRow('Cost Center', documentCostCenter, 
                              valueColor: Colors.purple),
                          if (materialRequest['schedule_date'] != null)
                            _buildDetailRow('Schedule Date', _formatDate(materialRequest['schedule_date']),
                              valueColor: Colors.blue),
                        ],
                      ),

                      SizedBox(height: 20),
                      _buildWorkflowActionsSection(context, materialRequest['name'], workflowState),
                      SizedBox(height: 20),
                      _buildAttachmentsButton(context, materialRequest['name']),
                      SizedBox(height: 20),
                      _buildItemsTable(context, items, materialRequest['name'], documentCostCenter),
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

  Widget _buildWorkflowActionsSection(BuildContext context, String mrName, String currentState) {
    return _buildDetailSection(
      title: 'Workflow Actions',
      children: [
        Center(
          child: FutureBuilder<List<String>>(
            future: getWorkflowActions(mrName),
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
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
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
                        case 'request revision':
                          buttonColor = Colors.purple;
                          icon = Icons.edit;
                          break;
                        case 'reopen':
                          buttonColor = Colors.teal;
                          icon = Icons.refresh;
                          break;
                        case 'close':
                          buttonColor = Colors.grey;
                          icon = Icons.lock;
                          break;
                        default:
                          buttonColor = Colors.blue;
                          icon = Icons.play_arrow;
                      }

                      return Container(
                        margin: EdgeInsets.symmetric(horizontal: 4),
                        child: ElevatedButton.icon(
                          onPressed: () async {
                            if (action.toLowerCase() == 'reject') {
                              await showRejectionDialog(context, mrName);
                            } else {
                              bool shouldProceed = await showDialog(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title: Text('Confirm $action'),
                                  content: Text('Are you sure you want to $action this Material Request?'),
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
                                await submitWorkflowAction(mrName, action);
                                Navigator.of(context).pop();
                              }
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: buttonColor,
                            foregroundColor: Colors.white,
                            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            minimumSize: Size(0, 40),
                          ),
                          icon: Icon(icon, size: 16),
                          label: Text(
                            action.toUpperCase(),
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                          ),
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

  Widget _buildAttachmentsButton(BuildContext context, String mrName) {
    return _buildDetailSection(
      title: 'Attachments',
      children: [
        Center(
          child: ElevatedButton.icon(
            onPressed: () async {
              _showAttachmentsDialog(context, mrName);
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

  void _showAttachmentsDialog(BuildContext context, String mrName) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog(
        insetPadding: EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 600,
            maxHeight: MediaQuery.of(context).size.height * 0.8,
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
                        'Attachments for $mrName',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.blueGrey[800],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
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
                child: FutureBuilder<List<dynamic>>(
                  future: fetchAttachments(mrName),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return Center(child: CircularProgressIndicator());
                    }

                    if (snapshot.hasError) {
                      return Center(child: Text('Error loading attachments'));
                    }

                    final attachments = snapshot.data ?? [];

                    if (attachments.isEmpty) {
                      return Center(child: Text('No attachments found'));
                    }

                    return ListView.builder(
                      itemCount: attachments.length,
                      itemBuilder: (context, index) {
                        final attachment = attachments[index];
                        final fileName = _getSafeString(attachment['file_name']);
                        final fileUrl = _getSafeString(attachment['file_url']);
                        
                        return Card(
                          margin: EdgeInsets.all(8),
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
                            ),
                            onTap: () => downloadAndOpenFile(fileUrl, fileName, context),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              Container(
                padding: EdgeInsets.all(16),
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text('Close'),
                ),
              ),
            ],
          ),
        ),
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
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      )
    );
  }

  Widget _buildItemsTable(BuildContext context, List<dynamic> items, String mrName, String documentCostCenter) {
    if (items.isEmpty) {
      return _buildDetailSection(
        title: 'Items',
        children: [
          Center(
            child: Text(
              'No items found for this material request',
              style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic),
            ),
          ),
        ],
      );
    }

    return _buildDetailSection(
      title: 'Items (${items.length})',
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Container(
            constraints: BoxConstraints(
              minWidth: MediaQuery.of(context).size.width * 0.8,
            ),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey[400]!),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              children: [
                // Table Header
                Container(
                  decoration: BoxDecoration(
                    color: Colors.blueGrey[50],
                    border: Border(bottom: BorderSide(color: Colors.grey[400]!)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: Row(
                      children: [
                        Container(
                          width: 200,
                          child: Text(
                            'Item Description',
                            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey[800]),
                          ),
                        ),
                        Container(
                          width: 80,
                          child: Text(
                            'Qty',
                            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey[800]),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Container(
                          width: 80,
                          child: Text(
                            'UOM',
                            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blueGrey[800]),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Container(
                          width: 80,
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

                // Table Rows
                ...items.asMap().entries.map<Widget>((entry) {
                  final index = entry.key;
                  final item = entry.value;

                  final itemName = _getSafeString(item['item_name'] ?? item['item_code'] ?? 'Unnamed Item');
                  final itemCode = _getSafeString(item['item_code']);
                  final qty = _getSafeString(item['qty'] ?? '0');
                  final uom = _getSafeString(item['uom'] ?? 'Nos');
                  final itemCostCenter = _getSafeString(item['cost_center'] ?? documentCostCenter ?? 'Unknown');

                  return Container(
                    decoration: BoxDecoration(
                      color: index.isEven ? Colors.white : Colors.grey[50],
                      border: Border(bottom: BorderSide(color: Colors.grey[300]!)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Row(
                        children: [
                          Container(
                            width: 200,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  itemName,
                                  style: TextStyle(fontWeight: FontWeight.w500),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (itemCode != 'N/A' && itemCode != itemName && itemCode != 'Unknown')
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4.0),
                                    child: Text(
                                      'Code: $itemCode',
                                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Container(
                            width: 80,
                            child: Text(
                              qty,
                              textAlign: TextAlign.center,
                              style: TextStyle(fontWeight: FontWeight.w500),
                            ),
                          ),
                          Container(
                            width: 80,
                            child: Text(
                              uom,
                              textAlign: TextAlign.center,
                              style: TextStyle(fontWeight: FontWeight.w500),
                            ),
                          ),
                          Container(
                            width: 80,
                            child: Center(
                              child: IconButton(
                                icon: Icon(Icons.history, color: Colors.blue, size: 20),
                                onPressed: () {
                                  _showTrackingDialog(
                                    context, 
                                    mrName, 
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
                    ),
                  );
                }).toList(),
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
            maxWidth: 700,
            maxHeight: MediaQuery.of(context).size.height * 0.9,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.blue[700],
                  borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
                ),
                child: Row(
                  children: [
                    Image.asset(
                      'lib/invoice_logo.png',
                      height: 24,
                      width: 24,
                      color: Colors.white,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Item Tracking History',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'MR: ${materialRequest.split('-').take(3).join('-')}...',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withOpacity(0.9),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(16),
                  child: FutureBuilder<Map<String, dynamic>>(
                    future: fetchTrackingData(
                      materialRequest: materialRequest,
                      itemCode: itemCode,
                      costCenter: costCenter,
                    ),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return Container(
                          height: 200,
                          child: Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                CircularProgressIndicator(),
                                SizedBox(height: 16),
                                Text('Loading tracking data...'),
                              ],
                            ),
                          ),
                        );
                      }

                      if (snapshot.hasError) {
                        return Container(
                          height: 200,
                          child: Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.error_outline, color: Colors.red, size: 48),
                                SizedBox(height: 16),
                                Text(
                                  'Error loading tracking data',
                                  style: TextStyle(color: Colors.red),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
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
                      double prAppQty = _getSafeDouble(trackingData['pr_approveqty'] ?? 0);

                      double remainingInPO = 0;
                      double remainingInMR = 0;

                      if (prQty > (poQty + poPreclosedQty)) {
                        remainingInPO = prQty - (poQty + poPreclosedQty);
                      }

                      if ((poQty + poPreclosedQty) > (mrQty + mrQtyStopped)) {
                        remainingInMR = (poQty + poPreclosedQty) - (mrQty + mrQtyStopped);
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Item Information Card
                          Card(
                            elevation: 2,
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Row(
                                children: [
                                  Icon(Icons.inventory, color: Colors.blue, size: 40),
                                  SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          itemName,
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.blue[800],
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        SizedBox(height: 4),
                                        Text(
                                          'Item Code: $itemCode',
                                          style: TextStyle(color: Colors.grey[600]),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        SizedBox(height: 4),
                                        Text(
                                          'Cost Center: $costCenter',
                                          style: TextStyle(color: Colors.grey[600]),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          SizedBox(height: 20),

                          // Tracking Summary Section
                          Text(
                            'TRACKING SUMMARY',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.blueGrey[800],
                              letterSpacing: 1.2,
                            ),
                          ),
                          SizedBox(height: 16),

                          // Responsive Grid Layout
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final crossAxisCount = constraints.maxWidth > 600 ? 2 : 1;
                              return GridView.count(
                                shrinkWrap: true,
                                physics: NeverScrollableScrollPhysics(),
                                crossAxisCount: crossAxisCount,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                                childAspectRatio: crossAxisCount == 2 ? 1.8 : 2.5,
                                children: [
                                  _buildEnhancedTrackingCard(
                                    'Total Material Request',
                                    mrQty.toStringAsFixed(2),
                                    'Initial requested quantity',
                                    Colors.blue,
                                    Icons.shopping_cart,
                                  ),
                                  _buildEnhancedTrackingCard(
                                    'Material Request Stopped',
                                    mrQtyStopped.toStringAsFixed(2),
                                    'Cancelled or stopped quantity',
                                    Colors.orange,
                                    Icons.pause_circle,
                                  ),
                                  _buildEnhancedTrackingCard(
                                    'Purchase Order',
                                    poQty.toStringAsFixed(2),
                                    remainingInMR > 0 
                                      ? 'Remaining in MR: ${remainingInMR.toStringAsFixed(2)}'
                                      : 'Ordered quantity',
                                    Colors.green,
                                    Icons.description,
                                  ),
                                  _buildEnhancedTrackingCard(
                                    'PO Preclosed',
                                    poPreclosedQty.toStringAsFixed(2),
                                    'Pre-closed purchase orders',
                                    Colors.purple,
                                    Icons.lock_clock,
                                  ),
                                  _buildEnhancedTrackingCard(
                                    'GRN / SRN',
                                    prQty.toStringAsFixed(2),
                                    remainingInPO > 0
                                      ? 'Remaining in PO: ${remainingInPO.toStringAsFixed(2)}'
                                      : 'Received quantity',
                                    Colors.teal,
                                    Icons.inventory_2,
                                  ),
                                  _buildEnhancedTrackingCard(
                                     'GRN/SRN Under Approval',
                                    prAppQty.toStringAsFixed(2),
                                    'Pre-closed purchase orders',
                                    const Color.fromARGB(255, 20, 188, 230),
                                    Icons.lock_clock,
                                  ),
                                ],
                              );
                            },
                          ),

                          SizedBox(height: 20),

                          // Progress Visualization
                          if (mrQty > 0) ...[
                            Text(
                              'PROGRESS OVERVIEW',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: Colors.blueGrey[700],
                              ),
                            ),
                            SizedBox(height: 12),
                            _buildProgressBar(mrQty, poQty + poPreclosedQty, prQty),
                            SizedBox(height: 8),
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              children: [
                                Text(
                                  'MR: ${mrQty.toStringAsFixed(2)}',
                                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                ),
                                Text(
                                  'PO: ${(poQty + poPreclosedQty).toStringAsFixed(2)}',
                                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                ),
                                Text(
                                  'GRN/SRN: ${prQty.toStringAsFixed(2)}',
                                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                                ),
                              ],
                            ),
                          ],

                          SizedBox(height: 20),

                          // Summary Statistics
                          Card(
                            elevation: 1,
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'SUMMARY',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.blueGrey[800],
                                    ),
                                  ),
                                  SizedBox(height: 12),
                                  _buildSummaryRow('Total Processed', (poQty + poPreclosedQty).toStringAsFixed(2)),
                                  _buildSummaryRow('Total Received', prQty.toStringAsFixed(2)),
                                  _buildSummaryRow('Pending in MR', remainingInMR.toStringAsFixed(2)),
                                  _buildSummaryRow('Pending in PO', remainingInPO.toStringAsFixed(2)),
                                  if (mrQtyStopped > 0)
                                    _buildSummaryRow('Stopped/Cancelled', mrQtyStopped.toStringAsFixed(2), isAlert: true),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEnhancedTrackingCard(String title, String value, String subtitle, Color color, IconData icon) {
    return Card(
      elevation: 3,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              color.withOpacity(0.1),
              color.withOpacity(0.05),
            ],
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(icon, size: 18, color: color),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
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
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
              SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 10,
                  color: Colors.grey[600],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProgressBar(double mrQty, double poQty, double prQty) {
    final total = mrQty;
    final poPercent = total > 0 ? (poQty / total) : 0;
    final prPercent = total > 0 ? (prQty / total) : 0;

    return Container(
      height: 12,
      decoration: BoxDecoration(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(6),
      ),
      child: Stack(
        children: [
          // PO Progress
          Container(
            width: double.infinity,
            child: Row(
              children: [
                Expanded(
                  flex: (poPercent * 100).round(),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.green,
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(6),
                        bottomLeft: Radius.circular(6),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 100 - (poPercent * 100).round(),
                  child: Container(color: Colors.transparent),
                ),
              ],
            ),
          ),
          
          // PR Progress (overlay on PO)
          Container(
            width: double.infinity,
            child: Row(
              children: [
                Expanded(
                  flex: (prPercent * 100).round(),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.teal,
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(6),
                        bottomLeft: Radius.circular(6),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 100 - (prPercent * 100).round(),
                  child: Container(color: Colors.transparent),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {bool isAlert = false}) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[700],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isAlert ? Colors.orange : Colors.blueGrey[800],
            ),
          ),
        ],
      ),
    );
  }
}
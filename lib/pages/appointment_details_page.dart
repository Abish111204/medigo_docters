import 'dart:io';
import 'dart:typed_data'; // Required for Web Bytes
import 'package:flutter/foundation.dart'; // Required for kIsWeb
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import 'package:medigo_doctor/l10n/generated/app_localizations.dart';
import 'package:medigo_doctor/main.dart';
import 'package:medigo_doctor/pages/prescription_page.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class AppointmentDetailsPage extends StatefulWidget {
  final Map<String, dynamic> appointment;

  const AppointmentDetailsPage({
    super.key,
    required this.appointment,
  });

  @override
  State<AppointmentDetailsPage> createState() => _AppointmentDetailsPageState();
}

class _AppointmentDetailsPageState extends State<AppointmentDetailsPage> {
  late Future<List<Map<String, dynamic>>> _reportsFuture;
  bool _isUploading = false;
  String? _patientId;
  String? _doctorId;
  String _doctorName = 'Doctor';
  String? _patientPhoneNumber;
  late String _currentStatus;
  late String _sharedFolderName;

  @override
  void initState() {
    super.initState();

    final profileData = widget.appointment['profiles'];
    if (profileData is Map<String, dynamic>) {
      _patientId = profileData['id'];
      _patientPhoneNumber = profileData['phone_number']?.toString();
    }

    _doctorId = supabase.auth.currentUser?.id;
    _currentStatus = widget.appointment['status'] ?? 'Upcoming';
    
    // Get the folder name decided by the user at booking time
    // If none exists, default to 'Prescriptions' to avoid errors
    _sharedFolderName = widget.appointment['shared_patient_folder'] ?? 'Prescriptions';

    _reportsFuture = _fetchMedicalReports();
    _fetchDoctorName();
  }

  Future<void> _fetchDoctorName() async {
    if (_doctorId == null) return;
    try {
      final data = await supabase.from('doctors').select('name').eq('user_id', _doctorId!).maybeSingle();
      if (mounted && data != null) {
        setState(() => _doctorName = data['name'] ?? 'Doctor');
      }
    } catch (e) { /* ignore */ }
  }

  Future<List<Map<String, dynamic>>> _fetchMedicalReports() async {
    if (_patientId == null) return [];

    try {
      // 1. Fetch ALL records for this patient from the shared database
      final patientQuery = await supabase
          .from('medical_records')
          .select()
          .eq('user_id', _patientId!)
          .eq('patient_name', _sharedFolderName) // <--- STRICT FILTER: Only show this folder
          .order('created_at', ascending: false);

      final List<Map<String, dynamic>> allReports = [];

      for (var item in patientQuery) {
        allReports.add({
          'title': item['description'] ?? item['file_name'] ?? 'Untitled',
          'date': item['created_at'],
          'path': item['file_path'],
          'bucket': 'medical_records',
          'uploaded_by': item['description'].toString().contains('Doctor') ? 'Doctor' : 'Patient',
        });
      }

      return allReports;
    } catch (e) {
      print("Error fetching reports: $e");
      return [];
    }
  }

  Future<void> _updateAppointmentStatus(String newStatus) async {
    try {
      await supabase.from('appointments').update({'status': newStatus}).eq('id', widget.appointment['id']);
      if (mounted) {
        setState(() => _currentStatus = newStatus);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Marked as $newStatus'), backgroundColor: Colors.green));
        Navigator.of(context).pop(true);
      }
    } catch (e) { /* handle error */ }
  }

  Future<void> _uploadReport() async {
    if (_patientId == null || _doctorId == null) return;
    setState(() => _isUploading = true);

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
        withData: true, 
      );

      if (result == null) {
        setState(() => _isUploading = false);
        return;
      }

      final fileName = result.files.single.name;
      final filePath = '$_patientId/${DateTime.now().millisecondsSinceEpoch}_$fileName';
      
      final ext = result.files.single.extension?.toLowerCase();
      String contentType = 'application/octet-stream';
      if (ext == 'pdf') contentType = 'application/pdf';
      else if (['jpg', 'jpeg'].contains(ext)) contentType = 'image/jpeg';
      else if (ext == 'png') contentType = 'image/png';

      if (kIsWeb) {
        await supabase.storage.from('medical_records').uploadBinary(filePath, result.files.single.bytes!, fileOptions: FileOptions(contentType: contentType));
      } else {
        await supabase.storage.from('medical_records').upload(filePath, File(result.files.single.path!), fileOptions: FileOptions(contentType: contentType));
      }

      // --- LOGIC: Determine Correct Folder Name ---
      String folderName = widget.appointment['shared_patient_folder'] ?? '';
      if (folderName.isEmpty) {
         final p = widget.appointment['profiles'];
         if (p != null) {
           folderName = "${p['first_name'] ?? ''} ${p['last_name'] ?? ''}".trim();
         }
         if (folderName.isEmpty) folderName = "Medical Records";
      }

      await supabase.from('medical_records').insert({
        'user_id': _patientId,
        'file_name': fileName,
        'file_path': filePath,
        'description': 'Uploaded by Dr. $_doctorName',
        'patient_name': folderName, // <--- Uses Shared Folder or Patient Name
      });

      await supabase.from('patient_medical_reports').insert({
        'patient_id': _patientId,
        'appointment_id': widget.appointment['id'],
        'report_title': fileName,
        'file_url': filePath,
        'doctor_id': _doctorId,
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Uploaded successfully!'), backgroundColor: Colors.green));
        setState(() {
          _reportsFuture = _fetchMedicalReports();
          _isUploading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _openReport(String bucket, String filePath, String title) async {
    try {
      if (kIsWeb) {
        final url = supabase.storage.from(bucket).getPublicUrl(filePath);
        if (await canLaunchUrl(Uri.parse(url))) {
          await launchUrl(Uri.parse(url));
        }
        return;
      }

      final bytes = await supabase.storage.from(bucket).download(filePath);
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$title');
      await file.writeAsBytes(bytes);
      await OpenFilex.open(file.path);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open file')));
    }
  }

  Future<void> _makePhoneCall(String phoneNumber) async {
    final Uri launchUri = Uri(scheme: 'tel', path: phoneNumber);
    if (await canLaunchUrl(launchUri)) await launchUrl(launchUri);
  }

  @override
  Widget build(BuildContext context) {
    final translations = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final patientName = (widget.appointment['patient_name'] ?? 'No Name').toString();

    return Scaffold(
      appBar: AppBar(title: Text(patientName)),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          // Patient Info
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(translations.patientDetails, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold, color: theme.colorScheme.primary)),
                  const SizedBox(height: 12),
                  Text("Name: $patientName"),
                  Text("Age: ${widget.appointment['patient_age'] ?? 'N/A'}"),
                  Text("Gender: ${widget.appointment['patient_gender'] ?? 'N/A'}"),
                  Row(
                    children: [
                      Text("Phone: ${_patientPhoneNumber ?? 'N/A'}"),
                      if (_patientPhoneNumber != null)
                        IconButton(
                          icon: const Icon(Icons.call, color: Colors.green, size: 20), 
                          onPressed: () => _makePhoneCall(_patientPhoneNumber!)
                        )
                    ],
                  ),
                  const Divider(),
                  Row(
                    children: [
                      const Icon(Icons.folder_shared, color: Colors.blue, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        "Viewing Folder: $_sharedFolderName",
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Actions
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text("Complete"),
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
                  onPressed: _currentStatus == 'Completed' ? null : () => _updateAppointmentStatus('Completed'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.receipt_long),
                  label: const Text("Prescribe"),
                  style: ElevatedButton.styleFrom(backgroundColor: theme.primaryColor, foregroundColor: Colors.white),
                  onPressed: () {
                    Navigator.push(context, MaterialPageRoute(builder: (context) => PrescriptionPage(appointment: widget.appointment)));
                  },
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),

          // Reports List
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(translations.medicalReports, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              _isUploading
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : IconButton(icon: Icon(Icons.upload_file, color: theme.primaryColor), onPressed: _uploadReport),
            ],
          ),
          
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _reportsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
              final reports = snapshot.data ?? [];
              
              if (reports.isEmpty) {
                return Container(
                  padding: const EdgeInsets.all(32),
                  alignment: Alignment.center,
                  child: Column(
                    children: [
                      Icon(Icons.folder_open, size: 48, color: Colors.grey.shade300),
                      const SizedBox(height: 8),
                      Text("No records in '$_sharedFolderName'.", style: TextStyle(color: Colors.grey.shade600)),
                    ],
                  ),
                );
              }

              return ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: reports.length,
                itemBuilder: (context, index) {
                  final report = reports[index];
                  final isDoctorUpload = report['uploaded_by'] == 'Doctor';
                  return Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: isDoctorUpload ? Colors.blue.shade50 : Colors.orange.shade50,
                        child: Icon(
                          isDoctorUpload ? Icons.medical_services : Icons.person,
                          color: isDoctorUpload ? Colors.blue : Colors.orange,
                          size: 20,
                        ),
                      ),
                      title: Text(report['title'], style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text("${report['uploaded_by']} • ${DateFormat('MM/dd').format(DateTime.parse(report['date']))}"),
                      trailing: const Icon(Icons.open_in_new, color: Colors.grey),
                      onTap: () => _openReport(report['bucket'], report['path'], report['title']),
                    ),
                  ).animate().fadeIn();
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
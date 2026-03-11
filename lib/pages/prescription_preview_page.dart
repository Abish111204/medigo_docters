import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:medigo_doctor/main.dart';
import 'package:medigo_doctor/pages/prescription_page.dart'; 
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PrescriptionPreviewPage extends StatefulWidget {
  final Map<String, dynamic> appointment;
  final List<PrescribedMedicine> medicines;
  final List<String> labTests;
  final String diagnosis; // <--- NEW FIELD

  const PrescriptionPreviewPage({
    super.key,
    required this.appointment,
    required this.medicines,
    required this.labTests,
    required this.diagnosis, // <--- REQUIRED
  });

  @override
  State<PrescriptionPreviewPage> createState() => _PrescriptionPreviewPageState();
}

class _PrescriptionPreviewPageState extends State<PrescriptionPreviewPage> {
  bool _isSending = false;
  bool _isLoadingDetails = true;
  
  // Data Placeholders
  String _docName = "Doctor";
  String _docSpec = "";
  String _docQual = "";
  String _docReg = "";
  String _hospName = "";
  String _hospAddr = "";
  String _docPhone = "";
  
  String _patName = "";
  String _patAge = "";
  String _patGender = "";
  String _patId = "";

  @override
  void initState() {
    super.initState();
    _fetchDoctorDetails();
  }

  Future<void> _fetchDoctorDetails() async {
    try {
      final docId = widget.appointment['doctor_id'];
      final docData = await supabase.from('doctors').select().eq('id', docId).single();

      if (mounted) {
        setState(() {
          _docName = docData['name'] ?? 'Unknown';
          _docSpec = docData['specialization'] ?? '';
          _docQual = docData['qualification'] ?? '';
          _docReg = docData['registration_number'] ?? '';
          _hospName = docData['hospital_name'] ?? 'MediGo Clinic';
          _hospAddr = docData['hospital_address'] ?? '';
          _docPhone = docData['contact_number'] ?? '';
          
          _patName = widget.appointment['patient_name'] ?? 'Patient';
          _patAge = widget.appointment['patient_age']?.toString() ?? '';
          _patGender = widget.appointment['patient_gender'] ?? '';
          _patId = widget.appointment['profiles']?['id']?.toString().substring(0, 8).toUpperCase() ?? "MRN";
          
          _isLoadingDetails = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingDetails = false);
    }
  }

  String get _qrData {
    final medList = widget.medicines.map((m) => "${m.drugName}<${m.strength}>[${m.quantity}]").join(',');
    return "MRN:$_patId|Doc:$_docName|Rx:$medList|Lab:${widget.labTests.join(',')}";
  }

  Future<void> _sendPrescription() async {
    setState(() => _isSending = true);

    try {
      final pdfBytes = await _generatePdf();
      final patientId = widget.appointment['profiles']['id'];
      final doctorAuthId = supabase.auth.currentUser!.id;
      
      String targetFolder = widget.appointment['shared_patient_folder'] ?? widget.appointment['patient_name'] ?? "Medical Records";
      final fileName = "Rx_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.pdf";
      final filePath = "$patientId/$fileName";

      // 1. Upload PDF
      await supabase.storage.from('medical_records').uploadBinary(
        filePath,
        pdfBytes,
        fileOptions: const FileOptions(contentType: 'application/pdf'),
      );

      // 2. Save Data (INCLUDING DIAGNOSIS)
      await supabase.from('prescriptions').insert({
        'appointment_id': widget.appointment['id'],
        'doctor_id': widget.appointment['doctor_id'],
        'patient_id': patientId,
        'diagnosis': widget.diagnosis, // <--- SAVING DIAGNOSIS
        'medicines': widget.medicines.map((m) => {
          'name': m.drugName,
          'strength': m.strength,
          'form': m.dosageForm,
          'freq': m.frequency,
          'duration': m.duration,
          'qty': m.quantity,
          'sig': m.instructions,
        }).toList(),
        'lab_tests': widget.labTests.map((l) => {'name': l}).toList(),
        'qr_data': _qrData,
      });

      // 3. Medical Record Entry
      await supabase.from('medical_records').insert({
        'user_id': patientId,
        'file_name': fileName,
        'file_path': filePath,
        'description': 'Rx: $_docName',
        'patient_name': targetFolder,
      });

      // 4. Doctor History
      await supabase.from('patient_medical_reports').insert({
        'patient_id': patientId,
        'appointment_id': widget.appointment['id'],
        'report_title': fileName,
        'file_url': filePath,
        'doctor_id': doctorAuthId,
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Prescription Sent!"), backgroundColor: Colors.green));
        Navigator.pop(context); 
        Navigator.pop(context); 
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e"), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<Uint8List> _generatePdf() async {
    final pdf = pw.Document();
    final fontRegular = await PdfGoogleFonts.latoRegular();
    final fontBold = await PdfGoogleFonts.latoBold();
    
    final headerStyle = pw.TextStyle(font: fontBold, fontSize: 10, color: PdfColors.grey700);
    final contentStyle = pw.TextStyle(font: fontRegular, fontSize: 10, color: PdfColors.black);
    final titleStyle = pw.TextStyle(font: fontBold, fontSize: 18, color: PdfColors.teal900);

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Header
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text("Dr. $_docName", style: titleStyle),
                      pw.Text("$_docQual - $_docSpec", style: contentStyle),
                      pw.Text("Reg No: $_docReg", style: headerStyle),
                      pw.SizedBox(height: 4),
                      pw.Text(_hospName, style: pw.TextStyle(font: fontBold, fontSize: 12)),
                      pw.Text(_hospAddr, style: headerStyle),
                      pw.Text("Ph: $_docPhone", style: headerStyle),
                    ],
                  ),
                  pw.Container(
                    height: 50, width: 50,
                    decoration: const pw.BoxDecoration(shape: pw.BoxShape.circle, color: PdfColors.teal50),
                    child: pw.Center(child: pw.Text("Clinic\nLogo", textAlign: pw.TextAlign.center, style: headerStyle)),
                  )
                ],
              ),
              
              pw.SizedBox(height: 10),
              pw.Divider(thickness: 1, color: PdfColors.teal),
              pw.SizedBox(height: 10),

              // Patient Info
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                     pw.Text("Patient Name: $_patName", style: pw.TextStyle(font: fontBold, fontSize: 12)),
                     pw.Text("ID/MRN: $_patId", style: contentStyle),
                  ]),
                  pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                     pw.Text("Age/Gender: $_patAge / $_patGender", style: contentStyle),
                     pw.Text("Date: ${DateFormat('dd-MMM-yyyy').format(DateTime.now())}", style: contentStyle),
                  ]),
                ],
              ),
              pw.SizedBox(height: 15),

              // --- DIAGNOSIS SECTION (NEW) ---
              if (widget.diagnosis.isNotEmpty) ...[
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.all(8),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.grey100,
                    borderRadius: pw.BorderRadius.circular(4)
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text("Diagnosis / Clinical Notes:", style: pw.TextStyle(font: fontBold, fontSize: 11)),
                      pw.SizedBox(height: 4),
                      pw.Text(widget.diagnosis, style: contentStyle),
                    ]
                  )
                ),
                pw.SizedBox(height: 15),
              ],

              // Rx Symbol
              pw.Text("Rx", style: pw.TextStyle(font: fontBold, fontSize: 24, fontStyle: pw.FontStyle.italic)),
              pw.SizedBox(height: 8),

              // Medicines Table
              if (widget.medicines.isNotEmpty)
                pw.Table.fromTextArray(
                  border: null,
                  headerStyle: pw.TextStyle(font: fontBold, fontSize: 10, color: PdfColors.white),
                  headerDecoration: const pw.BoxDecoration(color: PdfColors.teal700),
                  cellHeight: 35,
                  headers: ['Drug Name (Inscription)', 'Dosage/Strength', 'Instructions (Sig)', 'Duration', 'Qty'],
                  data: widget.medicines.map((med) => [
                    "${med.drugName}\n(${med.dosageForm})",
                    med.strength,
                    "${med.frequency}\n${med.instructions}",
                    med.duration,
                    med.quantity
                  ]).toList(),
                  rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5))),
                  cellStyle: contentStyle,
                ),

              pw.SizedBox(height: 20),

              // Lab Tests
              if (widget.labTests.isNotEmpty) ...[
                pw.Text("Lab Investigations / Advice", style: pw.TextStyle(font: fontBold, fontSize: 12, decoration: pw.TextDecoration.underline)),
                pw.SizedBox(height: 8),
                ...widget.labTests.map((t) => pw.Bullet(text: t, style: contentStyle)),
              ],

              pw.Spacer(),

              // Footer
              pw.Divider(thickness: 0.5),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: _qrData, width: 60, height: 60),
                      pw.SizedBox(height: 4),
                      pw.Text("Scan for Digital Record", style: pw.TextStyle(fontSize: 8, color: PdfColors.grey)),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Text("Digitally Signed", style: pw.TextStyle(font: fontRegular, color: PdfColors.teal, fontSize: 10, fontStyle: pw.FontStyle.italic)),
                      pw.SizedBox(height: 20), 
                      pw.Container(height: 1, width: 120, color: PdfColors.black),
                      pw.SizedBox(height: 4),
                      pw.Text("Dr. $_docName", style: pw.TextStyle(font: fontBold, fontSize: 11)),
                      pw.Text("Reg: $_docReg", style: headerStyle),
                    ],
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    return pdf.save();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Prescription Preview")),
      body: _isLoadingDetails 
        ? const Center(child: CircularProgressIndicator())
        : Column(
            children: [
              Expanded(
                child: PdfPreview(
                  build: (format) => _generatePdf(),
                  canChangePageFormat: false,
                  pdfFileName: "Prescription.pdf",
                ),
              ),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, -5))]),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isSending ? null : _sendPrescription,
                    icon: const Icon(Icons.send_rounded),
                    label: _isSending 
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white))
                      : const Text("CONFIRM & SEND"),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16)),
                  ),
                ),
              ),
            ],
          ),
    );
  }
}
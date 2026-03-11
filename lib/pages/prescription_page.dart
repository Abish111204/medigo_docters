import 'package:flutter/material.dart';
import 'package:medigo_doctor/pages/prescription_preview_page.dart';

// --- The Model Class ---
class PrescribedMedicine {
  String drugName;
  String strength;
  String dosageForm;
  String frequency;
  String duration;
  String instructions;
  String quantity;

  PrescribedMedicine({
    required this.drugName,
    required this.strength,
    required this.dosageForm,
    required this.frequency,
    required this.duration,
    required this.instructions,
    required this.quantity,
  });
}

class PrescriptionPage extends StatefulWidget {
  final Map<String, dynamic> appointment;
  const PrescriptionPage({super.key, required this.appointment});

  @override
  State<PrescriptionPage> createState() => _PrescriptionPageState();
}

class _PrescriptionPageState extends State<PrescriptionPage> {
  // Controller for Diagnosis / Notes
  final TextEditingController _diagnosisController = TextEditingController();

  // List to hold the detailed medicines
  final List<PrescribedMedicine> _medicines = [];
  
  // Controllers for Lab Tests
  final List<TextEditingController> _labControllers = [];

  // Dropdown options
  final List<String> _frequencyOptions = [
    '0-0-1', '0-1-0', '0-1-1', '1-0-0', '1-0-1', '1-1-0', '1-1-1'
  ];
  final List<String> _formOptions = [
    'Tablet', 'Capsule', 'Syrup', 'Injection', 'Cream', 'Drops', 'Sachet'
  ];

  @override
  void initState() {
    super.initState();
    _addLabField();
  }

  void _addLabField() {
    setState(() => _labControllers.add(TextEditingController()));
  }

  void _removeLabField(int index) {
    if (_labControllers.length > 1) {
      setState(() {
        _labControllers[index].dispose();
        _labControllers.removeAt(index);
      });
    }
  }

  // --- Show Dialog to Add Detailed Medicine ---
  void _showAddMedicineDialog() {
    final nameCtrl = TextEditingController();
    final strengthCtrl = TextEditingController();
    final durationCtrl = TextEditingController();
    final instrCtrl = TextEditingController(text: 'After Food');
    final qtyCtrl = TextEditingController();
    
    String? selectedFrequency;
    String? selectedForm = 'Tablet';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder( 
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text("Add Medication"),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl, 
                  decoration: const InputDecoration(labelText: "Drug Name (Generic)"),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: strengthCtrl, 
                        decoration: const InputDecoration(labelText: "Strength (e.g. 500mg)"),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: selectedForm,
                        decoration: const InputDecoration(labelText: "Form"),
                        items: _formOptions.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                        onChanged: (v) => setDialogState(() => selectedForm = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: selectedFrequency,
                        decoration: const InputDecoration(labelText: "Freq (e.g. 1-0-1)"),
                        items: _frequencyOptions.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                        onChanged: (v) => setDialogState(() => selectedFrequency = v),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: durationCtrl, 
                        decoration: const InputDecoration(labelText: "Duration (e.g. 5 Days)"),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: qtyCtrl, 
                  decoration: const InputDecoration(labelText: "Quantity (Dispense)"),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: instrCtrl, 
                  decoration: const InputDecoration(labelText: "Instructions (Sig)"),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
              ElevatedButton(
                onPressed: () {
                  if (nameCtrl.text.isNotEmpty && selectedFrequency != null && selectedForm != null) {
                    setState(() {
                      _medicines.add(PrescribedMedicine(
                        drugName: nameCtrl.text,
                        strength: strengthCtrl.text,
                        dosageForm: selectedForm!,
                        frequency: selectedFrequency!,
                        duration: durationCtrl.text,
                        instructions: instrCtrl.text,
                        quantity: qtyCtrl.text,
                      ));
                    });
                    Navigator.pop(ctx);
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text("Please enter Name and select Frequency & Form")),
                    );
                  }
                },
                child: const Text("Add"),
              )
            ],
          );
        },
      ),
    );
  }

  void _removeMedicine(int index) {
    setState(() => _medicines.removeAt(index));
  }

  void _goToPreview() {
    // Collect Lab Tests
    final labs = _labControllers
        .map((c) => c.text.trim())
        .where((t) => t.isNotEmpty)
        .toList();

    // Check if empty (Diagnosis alone is valid too, so we check if ALL are empty)
    if (_medicines.isEmpty && labs.isEmpty && _diagnosisController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please enter Diagnosis, Medicine, or Lab Test.")),
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PrescriptionPreviewPage(
          appointment: widget.appointment,
          medicines: _medicines, 
          labTests: labs,
          diagnosis: _diagnosisController.text.trim(), // <--- PASSING THE DIAGNOSIS
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Write Prescription")),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // --- 1. NEW DIAGNOSIS FIELD ---
            _buildSectionHeader("📝 Diagnosis / Clinical Notes"),
            TextField(
              controller: _diagnosisController,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: "Enter diagnosis, symptoms, or patient history...",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),

            // --- 2. MEDICINES SECTION ---
            _buildSectionHeader("💊 Inscription (Medicines)"),
            if (_medicines.isEmpty) 
              const Padding(
                padding: EdgeInsets.all(8.0), 
                child: Text("No medicines added.", style: TextStyle(color: Colors.grey)),
              ),
            
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _medicines.length,
              itemBuilder: (ctx, index) {
                final med = _medicines[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text("${med.drugName} ${med.strength}", style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text("${med.dosageForm} | ${med.frequency} for ${med.duration}\nSig: ${med.instructions}"),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete, color: Colors.red), 
                      onPressed: () => _removeMedicine(index),
                    ),
                  ),
                );
              },
            ),
            
            OutlinedButton.icon(
              onPressed: _showAddMedicineDialog,
              icon: const Icon(Icons.add),
              label: const Text("Add Medicine Details"),
            ),

            const SizedBox(height: 32),

            // --- 3. LAB TESTS SECTION ---
            _buildSectionHeader("🧪 Lab Tests / Investigations"),
            ..._labControllers.asMap().entries.map((entry) => Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: entry.value, 
                      decoration: InputDecoration(hintText: "Test Name", filled: true, fillColor: Colors.grey.shade50),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline, color: Colors.red), 
                    onPressed: () => _removeLabField(entry.key),
                  ),
                ],
              ),
            )),
            TextButton.icon(
              onPressed: _addLabField, 
              icon: const Icon(Icons.add), 
              label: const Text("Add Lab Test"),
            ),

            const SizedBox(height: 40),

            // --- PREVIEW BUTTON ---
            ElevatedButton.icon(
              onPressed: _goToPreview,
              icon: const Icon(Icons.visibility),
              label: const Text("GENERATE RX PDF"),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                backgroundColor: Theme.of(context).primaryColor,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
    );
  }
}
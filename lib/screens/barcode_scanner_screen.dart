import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class BarcodeScannerScreen extends StatefulWidget {
  const BarcodeScannerScreen({super.key});

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );
  final TextEditingController _manualController = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  bool _hasPopped = false;
  bool _torchEnabled = false;
  bool _isAnalyzingImage = false;

  @override
  void dispose() {
    _manualController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _returnBarcode(String rawCode) {
    final clean = rawCode.trim();
    if (clean.isEmpty || _hasPopped || !mounted) return;
    _hasPopped = true;
    Navigator.of(context).pop(clean);
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
      if (!mounted) return;
      setState(() => _torchEnabled = !_torchEnabled);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Flashlight is unavailable on this camera.')),
      );
    }
  }

  Future<void> _pickBarcodeFromGallery() async {
    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gallery barcode decoding is mobile-only. Enter digits below.'),
        ),
      );
      return;
    }

    try {
      final XFile? picked = await _picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;

      setState(() => _isAnalyzingImage = true);
      final BarcodeCapture? capture = await _controller.analyzeImage(picked.path);
      if (!mounted) return;
      setState(() => _isAnalyzingImage = false);

      final barcodes = capture?.barcodes ?? [];
      for (final b in barcodes) {
        final value = b.rawValue?.trim() ?? '';
        if (value.isNotEmpty) {
          _returnBarcode(value);
          return;
        }
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No readable barcode detected in that image.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isAnalyzingImage = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not read barcode image: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan Product Barcode'),
        actions: [
          IconButton(
            icon: const Icon(Icons.photo_library_outlined),
            tooltip: 'Upload Barcode Photo',
            onPressed: _isAnalyzingImage ? null : _pickBarcodeFromGallery,
          ),
          IconButton(
            icon: Icon(_torchEnabled ? Icons.flash_on : Icons.flash_off),
            tooltip: 'Toggle Flash',
            onPressed: _toggleTorch,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: (BarcodeCapture capture) {
                    for (final barcode in capture.barcodes) {
                      final code = barcode.rawValue?.trim() ?? '';
                      if (code.isNotEmpty) {
                        _returnBarcode(code);
                        break;
                      }
                    }
                  },
                  errorBuilder: (
                    BuildContext context,
                    MobileScannerException error,
                  ) {
                    final details = error.errorDetails?.message ??
                        'Camera failed to initialize. Check Camera permission or retry.';
                    return Container(
                      color: Colors.black,
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade900,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.tealAccent,
                              width: 1.5,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.videocam_off_outlined,
                                color: Colors.white,
                                size: 36,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Camera Preview Unavailable',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                details,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12.5,
                                ),
                              ),
                              const SizedBox(height: 14),
                              FilledButton.tonalIcon(
                                onPressed: () => _controller.start(),
                                icon: const Icon(Icons.refresh),
                                label: const Text('Retry Camera'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (_isAnalyzingImage)
                  Container(
                    color: Colors.black54,
                    child: const Center(
                      child: CircularProgressIndicator(),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(
              16,
              14,
              16,
              MediaQuery.of(context).viewInsets.bottom + 16,
            ),
            color: Theme.of(context).colorScheme.surface,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  onPressed: _isAnalyzingImage ? null : _pickBarcodeFromGallery,
                  icon: const Icon(Icons.image_search),
                  label: const Text('Upload Barcode Photo from Gallery'),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Or enter barcode digits manually:',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _manualController,
                        keyboardType: TextInputType.number,
                        onSubmitted: _returnBarcode,
                        decoration: const InputDecoration(
                          hintText: 'e.g. 5449000000996',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: () => _returnBarcode(_manualController.text),
                      child: const Text('Lookup'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
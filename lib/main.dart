import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:flutter_mjpeg/flutter_mjpeg.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: CameraIPScreen(),
    );
  }
}

class CameraIPScreen extends StatefulWidget {
  const CameraIPScreen({super.key});

  @override
  State<CameraIPScreen> createState() => _CameraIPScreenState();
}

class _CameraIPScreenState extends State<CameraIPScreen> {
  final TextEditingController _ipController =
  TextEditingController(text: "192.168.1.20:8080");

  bool _showCamera = false;
  bool _cameraConnected = false;

  String detectionText = "Esperando detecciones...";
  Timer? _timer;
  late Interpreter interpreter;
  bool isModelLoaded = false;

  List<DetectionBox> detections = [];

  @override
  void initState() {
    super.initState();
    loadModel();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // ------------------ CARGAR MODELO ------------------
  Future<void> loadModel() async {
    try {
      interpreter = await Interpreter.fromAsset('assets/best_model.tflite');
      setState(() => isModelLoaded = true);
      debugPrint("✅ Modelo TFLite cargado correctamente");
    } catch (e) {
      debugPrint("❌ Error cargando modelo: $e");
    }
  }

  // ------------------ PROBAR CONEXIÓN DE CÁMARA ------------------
  Future<bool> testCameraConnection(String ip) async {
    try {
      final response =
      await http.get(Uri.parse("http://$ip/shot.jpg")).timeout(
        const Duration(seconds: 3),
      );
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // ------------------ CONECTAR CÁMARA ------------------
  Future<void> _loadCamera() async {
    final ip = _ipController.text.trim();
    if (ip.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Por favor ingresa una IP válida.")),
      );
      return;
    }

    // Verifica si la cámara responde
    final ok = await testCameraConnection(ip);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("❌ No se pudo conectar a la cámara.")),
      );
      return;
    }

    setState(() {
      _showCamera = true;
      _cameraConnected = true;
    });

    if (isModelLoaded) startDetectionLoop(ip);
  }

  // ------------------ LOOP DE DETECCIÓN ------------------
  void startDetectionLoop(String ip) {
    final snapshotUrl = "http://$ip/shot.jpg";
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) async {
      try {
        final response = await http.get(Uri.parse(snapshotUrl));
        if (response.statusCode == 200) {
          await runDetection(response.bodyBytes);
        }
      } catch (e) {
        debugPrint("Error capturando frame: $e");
      }
    });
  }

  // ------------------ INFERENCIA YOLO ------------------
  Future<void> runDetection(Uint8List frameBytes) async {
    try {
      final img.Image? image = img.decodeJpg(frameBytes);
      if (image == null) return;

      final resized = img.copyResize(image, width: 640, height: 640);
      final input = imageToByteListFloat32(resized, 640, 640);
      final output = List.filled(1 * 25200 * 85, 0.0).reshape([1, 25200, 85]);

      interpreter.run(input, output);

      // Detección simulada
      setState(() {
        detectionText =
        "🔍 Detección procesada (${DateTime.now().second}s)";
        detections = [
          DetectionBox(
              label: "Arma",
              confidence: 0.83,
              rect: Rect.fromLTWH(150, 220, 200, 250)),
          DetectionBox(
              label: "Cuchillo",
              confidence: 0.74,
              rect: Rect.fromLTWH(400, 300, 150, 200))
        ];
      });
    } catch (e) {
      debugPrint("Error en inferencia: $e");
    }
  }

  // ------------------ CONVERSIÓN IMAGEN → FLOAT32 ------------------
  Uint8List imageToByteListFloat32(img.Image image, int inputW, int inputH) {
    final convertedBytes = Float32List(1 * inputW * inputH * 3);
    var buffer = Float32List.view(convertedBytes.buffer);
    int pixelIndex = 0;

    for (int y = 0; y < inputH; y++) {
      for (int x = 0; x < inputW; x++) {
        final pixel = image.getPixel(x, y);
        buffer[pixelIndex++] = pixel.r / 255.0;
        buffer[pixelIndex++] = pixel.g / 255.0;
        buffer[pixelIndex++] = pixel.b / 255.0;
      }
    }
    return convertedBytes.buffer.asUint8List();
  }

  // ------------------ UI ------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F3F8),
      appBar: AppBar(
        backgroundColor: Colors.deepPurple,
        title: const Text("ESP32 / IP Webcam + YOLOv8-TFLite"),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            TextField(
              controller: _ipController,
              decoration: InputDecoration(
                labelText: "IP de la cámara (ej. 192.168.1.20:8080)",
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.wifi, color: Colors.deepPurple),
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _loadCamera,
              icon: const Icon(Icons.videocam),
              label: const Text("Conectar y Mostrar Cámara"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.deepPurple,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // --- Cámara ---
            Expanded(
              flex: 1,
              child: !_showCamera
                  ? const Center(
                child: Text(
                  "Ingresa la IP y presiona 'Conectar y Mostrar Cámara'.",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16),
                ),
              )
                  : ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RotatedBox(
                      quarterTurns: 1,
                      child: Mjpeg(
                        isLive: true,
                        stream:
                        "http://${_ipController.text.trim()}/video",
                        fit: BoxFit.cover,
                        timeout: const Duration(seconds: 5),
                        loading: (context) => const Center(
                            child: CircularProgressIndicator()),
                        error: (context, error, stack) => const Center(
                            child: Text(
                                "❌ Error al cargar el video MJPEG")),
                      ),
                    ),
                    if (_cameraConnected)
                      const Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: EdgeInsets.all(8.0),
                          child: Text(
                            "📷 Cámara conectada correctamente",
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.white,
                              backgroundColor: Colors.green,
                            ),
                          ),
                        ),
                      ),
                    CustomPaint(
                      painter: DetectionPainter(detections),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // --- Resultado ---
            Container(
              padding: const EdgeInsets.all(12),
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.deepPurple.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                detectionText,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------ MODELO DE CAJA ------------------
class DetectionBox {
  final Rect rect;
  final String label;
  final double confidence;

  DetectionBox({
    required this.rect,
    required this.label,
    required this.confidence,
  });
}

// ------------------ DIBUJAR DETECCIONES ------------------
class DetectionPainter extends CustomPainter {
  final List<DetectionBox> detections;
  DetectionPainter(this.detections);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.redAccent
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;

    final textPainter = TextPainter(
      textAlign: TextAlign.left,
      textDirection: TextDirection.ltr,
    );

    for (var det in detections) {
      canvas.drawRect(det.rect, paint);
      final label =
          "${det.label} ${(det.confidence * 100).toStringAsFixed(1)}%";
      textPainter.text = TextSpan(
        text: label,
        style: const TextStyle(
          color: Colors.redAccent,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      );
      textPainter.layout();
      textPainter.paint(
          canvas, Offset(det.rect.left, det.rect.top - textPainter.height - 2));
    }
  }

  @override
  bool shouldRepaint(covariant DetectionPainter oldDelegate) =>
      oldDelegate.detections != detections;
}

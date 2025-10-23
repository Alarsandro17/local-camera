import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
  String detectionText = "Esperando detecciones...";
  late WebViewController _controller;

  Timer? _timer;
  late Interpreter interpreter;
  bool isModelLoaded = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted);
    loadModel();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // ------------------ CARGAR MODELO TFLITE ------------------
  Future<void> loadModel() async {
    try {
      interpreter = await Interpreter.fromAsset('assets/best_model.tflite');
      setState(() {
        isModelLoaded = true;
      });
      debugPrint("✅ Modelo TFLite cargado correctamente");
    } catch (e) {
      debugPrint("❌ Error cargando modelo: $e");
    }
  }

  // ------------------ CARGAR STREAM EN WEBVIEW ------------------
  void _loadCamera() {
    final ip = _ipController.text.trim();

    if (ip.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Por favor ingresa una IP válida.")),
      );
      return;
    }

    final url = "http://$ip/video";
    _controller.loadRequest(Uri.parse(url));

    // Empieza detección en paralelo
    if (isModelLoaded) {
      startDetectionLoop(ip);
    }

    setState(() {
      _showCamera = true;
    });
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
        debugPrint("Error obteniendo imagen: $e");
      }
    });
  }

  // ------------------ EJECUTAR DETECCIÓN ------------------
  Future<void> runDetection(Uint8List frameBytes) async {
    try {
      final img.Image? image = img.decodeJpg(frameBytes);
      if (image == null) return;

      final resized = img.copyResize(image, width: 640, height: 640);
      final input = imageToByteListFloat32(resized, 640, 640);
      final output = List.filled(1 * 25200 * 85, 0.0).reshape([1, 25200, 85]);

      interpreter.run(input, output);

      setState(() {
        detectionText =
        "🔍 Detección procesada correctamente (${DateTime.now().second}s)";
      });
    } catch (e) {
      debugPrint("Error en inferencia: $e");
    }
  }

  // ------------------ CONVERTIR IMAGEN A TENSOR ------------------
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

  // ------------------ INTERFAZ ------------------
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
                labelText: "Ingresa la IP de la cámara (ej. 192.168.1.20:8080)",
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
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 24),
            Expanded(
              child: _showCamera
                  ? WebViewWidget(controller: _controller)
                  : const Center(
                child: Text(
                  "Ingresa la IP y presiona 'Conectar y Mostrar Cámara'.",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16),
                ),
              ),
            ),
            const SizedBox(height: 12),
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

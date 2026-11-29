/// v0.15.1 — گرفتن عکس با دوربین رایانه (camera_windows)
/// پیش‌نمایش زنده + دکمه ثبت؛ مسیر فایل موقت با Navigator برگردانده می‌شود.
library;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

class DesktopCameraCapturePage extends StatefulWidget {
  final String title;
  const DesktopCameraCapturePage({super.key, this.title = 'دوربین رایانه'});

  @override
  State<DesktopCameraCapturePage> createState() =>
      _DesktopCameraCapturePageState();
}

class _DesktopCameraCapturePageState extends State<DesktopCameraCapturePage> {
  CameraController? _controller;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() => error =
            'دوربینی شناسایی نشد — وب‌کم را وصل کنید و برنامه را دوباره باز کنید');
        return;
      }
      final c = CameraController(
        cameras.first,
        ResolutionPreset.high,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _controller = c);
    } catch (e) {
      if (!mounted) return;
      setState(() => error = 'خطا در راه‌اندازی دوربین: $e');
    }
  }

  Future<void> _shoot() async {
    final c = _controller;
    if (c == null || busy) return;
    setState(() => busy = true);
    try {
      final x = await c.takePicture();
      if (!mounted) return;
      Navigator.pop(context, x.path);
      return;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('خطا در گرفتن عکس: $e'),
        backgroundColor: Colors.red,
      ));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: error != null
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.videocam_off_rounded,
                        size: 44, color: Colors.redAccent),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 13.5)),
                    ),
                  ],
                ),
              )
            : _controller == null
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    children: [
                      Expanded(
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.center,
                            child: FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox(
                                width: _controller!.value.previewSize!.height,
                                height:
                                    _controller!.value.previewSize!.width,
                                child: CameraPreview(_controller!),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: FilledButton.icon(
                          icon: busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.camera_alt, size: 20),
                          label: const Text('گرفتن عکس'),
                          onPressed: busy ? null : _shoot,
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

/// v0.15.1 — گرفتن عکس با دوربین رایانه (camera_windows)
/// پیش‌نمایش زنده + دکمه ثبت؛ مسیر فایل موقت با Navigator برگردانده می‌شود.
///
/// نسخه ۳ — فاز ۵ (بند ۸ گزارش کاربر): وب\u200cکم لب\u200cتاپ در برنامه کار
/// نمی\u200cکرد؛ ریشه\u200cها:
///  ۱) فقط «نخستین دوربین» امتحان می\u200cشد — وقتی چند دستگاه (مثلاً موبایل
///     متصل + وب\u200cکم داخلی) هست، اولی ممکن است دستگاه غلط باشد؛
///  ۲) فقط کیفیت High امتحان می\u200cشد — وب\u200cکم\u200cهای قدیمی از پریست بالا
///     پشتیبانی نمی\u200cکنند و کل راه\u200cاندازی خطا می\u200cداد؛
///  راه\u200cحل: انتخاب دوربین از همه دوربین\u200cهای شناسایی\u200cشده + ریزش خودکار
///     کیفیت (high → medium → low) + پیام خطای قابل فهم با دکمه تلاش دوباره.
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
  List<CameraDescription> _cameras = const [];
  int _selected = 0;
  // نسخه ۳ — بند ۸: ریزش کیفیت — وب‌کم‌های مختلف پریست‌های متفاوت دارند
  static const List<ResolutionPreset> _presets = [
    ResolutionPreset.high,
    ResolutionPreset.medium,
    ResolutionPreset.low,
  ];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init({bool keepCamera = false}) async {
    try {
      if (!keepCamera || _cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (_cameras.isEmpty) {
        if (!mounted) return;
        setState(() => error =
            'دوربینی شناسایی نشد — وب\u200cکم را وصل کنید و «تلاش دوباره» را بزنید.\n'
            'اگر برنامه از نصب\u200cکننده با دسترسی کاربر عادی اجرا شده، '
            'یک\u200cبار هم با Run as Administrator اجرا کنید.');
        return;
      }
      // ریست خطا
      if (mounted) setState(() => error = null);
      String? lastErr;
      // ریزش کیفیت — تا یکی از پریست\u200cها راه\u200cاندازی شود
      for (final preset in _presets) {
        final c = CameraController(
          _cameras[_selected.clamp(0, _cameras.length - 1)],
          preset,
          imageFormatGroup: ImageFormatGroup.jpeg,
        );
        try {
          await c.initialize();
          if (!mounted) {
            await c.dispose();
            return;
          }
          setState(() => _controller = c);
          return;
        } catch (e) {
          lastErr = e.toString();
          try {
            await c.dispose();
          } catch (_) {}
        }
      }
      if (!mounted) return;
      setState(() => error =
          'هیچ کیفیت از وب\u200cکم قابل راه\u200cاندازی نبود.\n$lastErr\n\n'
          'نکته: اگر برنامه دیگری (مثل Skype/Teams) وب\u200cکم را اشغال کرده، '
          'اول آن را ببندید و «تلاش دوباره» را بزنید.');
    } catch (e) {
      if (!mounted) return;
      setState(() => error =
          'خطا در شناسایی دوربین: $e\nاگر برنامه تازه باز شده، وب\u200cکم را '
          'کمی بعد با «تلاش دوباره» امتحان کنید.');
    }
  }

  Future<void> _switchCamera(int idx) async {
    if (idx == _selected) return;
    _controller?.dispose();
    _controller = null;
    setState(() {
      _selected = idx;
      error = null;
    });
    await _init(keepCamera: true);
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
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        setState(() => error = null);
                        await _init();
                      },
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('تلاش دوباره'),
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
                      // نسخه ۳ — بند ۸: انتخاب بین همه دوربین‌های شناسایی‌شده
                      if (_cameras.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            alignment: WrapAlignment.center,
                            children: [
                              for (var i = 0; i < _cameras.length; i++)
                                ChoiceChip(
                                  label: Text(
                                    '${_cameras[i].name}'
                                    ' (${_cameras[i].lensDirection == CameraLensDirection.front ? 'جلویی' : 'پشتی/اصلی'})',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  selected: i == _selected,
                                  onSelected: (_) => _switchCamera(i),
                                ),
                            ],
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

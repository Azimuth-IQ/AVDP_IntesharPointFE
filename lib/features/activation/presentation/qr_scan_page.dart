import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inteshar/app/theme.dart';
import 'package:inteshar/core/utils/hand_off.dart';
import 'package:inteshar/shared/widgets/brand_cta.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

/// The live camera: calls back with the text of every QR it reads.
typedef QrCamera = Widget Function(ValueChanged<String> onRead);

/// Null where there is no scanning: on the website the numbers are typed.
final qrCameraProvider = Provider<QrCamera?>((_) => kIsWeb ? null : (onRead) => _Camera(onRead: onRead));

/// PROD-171: the camera over the whole screen until it reads the QR asked for. Pops with its text.
class QrScanPage extends ConsumerStatefulWidget {
  final String title;
  final String hint;

  /// Why a QR is not the one asked for, or null to take it. The camera goes on after a wrong one.
  final String? Function(String text) wrong;
  const QrScanPage({super.key, required this.title, required this.hint, required this.wrong});

  @override
  ConsumerState<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends ConsumerState<QrScanPage> {
  String? _wrong;
  bool _done = false;

  void _read(String text) {
    if (_done || !mounted) return;
    final wrong = widget.wrong(text);
    if (wrong != null) {
      if (wrong != _wrong) setState(() => _wrong = wrong);
      return;
    }
    _done = true;
    HapticFeedback.mediumImpact();
    Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final camera = ref.watch(qrCameraProvider);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: Text(widget.title)),
      body: Column(children: [
        Expanded(child: camera == null ? const SizedBox.shrink() : camera(_read)),
        SafeArea(
          top: false,
          child: Container(
            width: double.infinity,
            color: Colors.black,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Text(
              _wrong ?? widget.hint,
              key: ValueKey(_wrong == null ? 'qr-hint' : 'qr-wrong'),
              textAlign: TextAlign.center,
              style: IntesharType.codec(
                  size: 16, height: 1.4, w: FontWeight.w800, color: _wrong == null ? Colors.white : const Color(0xFFFFC94D)),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Camera extends StatefulWidget {
  final ValueChanged<String> onRead;
  const _Camera({required this.onRead});

  @override
  State<_Camera> createState() => _CameraState();
}

class _CameraState extends State<_Camera> {
  // The zoom helps with a QR on a television across the shop.
  final _camera = MobileScannerController(formats: const [BarcodeFormat.qrCode], autoZoom: true);

  @override
  void dispose() {
    unawaited(_camera.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        MobileScanner(
          controller: _camera,
          onDetect: (found) {
            for (final b in found.barcodes) {
              final text = b.rawValue;
              if (text != null && text.trim().isNotEmpty) return widget.onRead(text);
            }
          },
          errorBuilder: (_, e) => _NoCamera(e.errorCode, onRetry: () => unawaited(_camera.start())),
        ),
        IgnorePointer(
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.7,
              child: AspectRatio(
                aspectRatio: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white70, width: 3),
                    borderRadius: BorderRadius.circular(IntesharRadii.lg),
                  ),
                ),
              ),
            ),
          ),
        ),
        PositionedDirectional(
          end: 12,
          bottom: 12,
          child: ValueListenableBuilder(
            valueListenable: _camera,
            builder: (_, state, _) => Column(children: [
              if (state.torchState != TorchState.unavailable)
                _button(state.torchState == TorchState.on ? Icons.flash_on : Icons.flash_off, _camera.toggleTorch),
              if ((state.availableCameras ?? 0) > 1) _button(Icons.cameraswitch_outlined, _camera.switchCamera),
            ]),
          ),
        ),
      ]);

  Widget _button(IconData icon, Future<void> Function() onTap) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: IconButton.filled(
          style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white, minimumSize: const Size(48, 48)),
          onPressed: () => unawaited(onTap()),
          icon: Icon(icon),
        ),
      );
}

class _NoCamera extends StatelessWidget {
  final MobileScannerErrorCode why;
  final VoidCallback onRetry;
  const _NoCamera(this.why, {required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final denied = why == MobileScannerErrorCode.permissionDenied;
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.no_photography_outlined, size: 48, color: Colors.white),
            const SizedBox(height: 14),
            Text(
              denied
                  ? (ar ? 'اسمح للتطبيق باستعمال الكاميرا، أو ارجع واكتب الرقم.' : 'Allow the app to use the camera, or go back and type the number.')
                  : (ar ? 'الكاميرا لا تعمل على هذا الجهاز. ارجع واكتب الرقم.' : 'The camera does not work on this device. Go back and type the number.'),
              textAlign: TextAlign.center,
              style: IntesharType.codec(size: 16, height: 1.4, w: FontWeight.w800, color: Colors.white),
            ),
            const SizedBox(height: 18),
            BrandCTAButton(
              label: denied ? (ar ? 'فتح الإعدادات' : 'Open settings') : (ar ? 'إعادة المحاولة' : 'Try again'),
              expand: false,
              onPressed: () {
                if (!denied) return onRetry();
                HandOff.mark();
                unawaited(openAppSettings());
              },
            ),
          ]),
        ),
      ),
    );
  }
}

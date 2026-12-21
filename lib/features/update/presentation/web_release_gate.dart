import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inteshar/app/theme.dart';
import 'package:inteshar/features/update/application/web_release_controller.dart';
import 'package:inteshar/shared/widgets/min_tap_target.dart';

/// PROD-139 — wraps the app on the website: asks the server now and then whether a newer build is out, and puts a
/// strip across the top when one is. Mounted above the router (see `app.dart`), like the offline strip, so it covers
/// every page. The sign-in page reloads by itself instead (see [WebReleaseController]).
///
/// Off the website, or on a build that was not stamped, it is the child and nothing else.
class WebReleaseGate extends ConsumerStatefulWidget {
  final Widget child;
  const WebReleaseGate({super.key, required this.child});

  @override
  ConsumerState<WebReleaseGate> createState() => _WebReleaseGateState();
}

class _WebReleaseGateState extends ConsumerState<WebReleaseGate> with WidgetsBindingObserver {
  Timer? _recheck;
  late final bool _on = ref.read(webRunningBuildProvider) > 0;

  @override
  void initState() {
    super.initState();
    if (!_on) return;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    _recheck = Timer.periodic(webReleaseRecheckEvery, (_) => _check());
  }

  @override
  void dispose() {
    _recheck?.cancel();
    if (_on) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    // The tab came back into view: the moment an agent returns to a page left open since yesterday.
    if (lifecycle == AppLifecycleState.resumed) _check();
  }

  void _check() {
    if (mounted) ref.read(webReleaseProvider.notifier).check();
  }

  @override
  Widget build(BuildContext context) {
    if (!_on) return widget.child;
    final waiting = ref.watch(webReleaseProvider).updateWaiting;
    // The same shape with and without the strip, so the app below is never rebuilt when it appears.
    return Column(
      children: [
        if (waiting) WebReleaseStrip(onUpdate: () => ref.read(webReleaseProvider.notifier).reloadNow()),
        Expanded(
          child: MediaQuery.removePadding(context: context, removeTop: waiting, child: widget.child),
        ),
      ],
    );
  }
}

/// «نسخة جديدة من الموقع متوفرة — تحديث». Reloading is the user's choice here: a half-filled form would be lost.
class WebReleaseStrip extends StatelessWidget {
  const WebReleaseStrip({super.key, required this.onUpdate});
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    // The same ink bar as the offline strip: a message from the system, not from HQ.
    final bg = cs.onSurface;
    final fg = cs.surface;
    return Material(
      color: bg,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
          child: Row(
            children: [
              Icon(Icons.system_update_alt_rounded, size: 20, color: fg),
              const SizedBox(width: IntesharSpacing.sm2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ar ? 'نسخة جديدة من الموقع متوفرة' : 'A new version of the website is ready',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IntesharText.bodyLg(color: fg, w: IntesharWeight.heavy),
                    ),
                    Text(
                      ar
                          ? 'اضغط «تحديث» لتحميلها. ما كتبته في هذه الصفحة ولم تحفظه سيُفقد.'
                          : 'Press Update to load it. Anything typed on this page and not saved will be lost.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: IntesharType.sans(12, color: fg.withValues(alpha: 0.86)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: IntesharSpacing.sm),
              MinTapTarget(
                minSize: const Size(48, 48),
                child: TextButton(
                  key: const Key('web-release-update'),
                  onPressed: onUpdate,
                  style: TextButton.styleFrom(
                    foregroundColor: fg,
                    textStyle: IntesharText.body(w: IntesharWeight.bold),
                  ),
                  child: Text(ar ? 'تحديث' : 'Update'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

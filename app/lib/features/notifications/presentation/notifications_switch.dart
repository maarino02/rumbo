import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/core/presentation/widgets/form_error_message.dart';
import 'package:rumbo/features/notifications/data/app_settings.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:rumbo/features/notifications/domain/notifications_status.dart';
import 'package:rumbo/features/notifications/presentation/notification_texts.dart';
import 'package:rumbo/features/notifications/presentation/notifications_notifier.dart';

/// Turns the notifications of this device on and off. Takes no space where
/// there are none.
class NotificationsSwitch extends ConsumerStatefulWidget {
  const NotificationsSwitch({super.key});

  @override
  ConsumerState<NotificationsSwitch> createState() =>
      _NotificationsSwitchState();
}

class _NotificationsSwitchState extends ConsumerState<NotificationsSwitch> {
  late final AppLifecycleListener _lifecycle;

  /// What the user asked for, while it is being done.
  bool? _changingTo;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onShow: _checkAgain);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// The user may come back from the settings, where they gave permission.
  void _checkAgain() {
    if (_changingTo == null &&
        ref.read(notificationsProvider).value == NotificationsStatus.blocked) {
      ref.invalidate(notificationsProvider);
    }
  }

  Future<void> _change(bool enable) async {
    setState(() {
      _changingTo = enable;
      _problem = null;
    });
    final notifier = ref.read(notificationsProvider.notifier);
    String? problem;
    try {
      await (enable ? notifier.enable() : notifier.disable());
    } on NotificationsFailure catch (failure) {
      problem = notificationsFailureMessage(failure, enabling: enable);
    }
    if (!mounted) return;
    setState(() {
      _changingTo = null;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(notificationsProvider).value;
    if (status == null || status == NotificationsStatus.unsupported) {
      return const SizedBox.shrink();
    }
    final openSettings = ref.watch(openAppSettingsProvider);
    final blocked = status == NotificationsStatus.blocked;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Avisos en este dispositivo'),
            subtitle: Text(
              blocked
                  ? notificationsBlockedMessage(
                      canOpenSettings: openSettings != null,
                    )
                  : 'Cambios, recordatorios, votaciones y gente que se une a tus '
                        'quedadas',
            ),
            value: _changingTo ?? status == NotificationsStatus.on,
            // It also works when blocked: the system may ask again.
            onChanged: _changingTo == null ? _change : null,
          ),
          if (blocked && openSettings != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => unawaited(openSettings()),
                child: const Text('Abrir ajustes'),
              ),
            ),
          if (_problem case final problem?) FormErrorMessage(problem),
        ],
      ),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/presentation/widgets/submit_button.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/events/data/events_repository.dart';
import 'package:rumbo/features/events/domain/event_failure.dart';
import 'package:rumbo/features/events/domain/event_preview.dart';
import 'package:rumbo/features/events/presentation/event_dates.dart';
import 'package:rumbo/features/events/presentation/event_failure_message.dart';
import 'package:rumbo/features/events/presentation/my_events_provider.dart';
import 'package:rumbo/features/events/presentation/open_in_app.dart';
import 'package:rumbo/features/notifications/presentation/notifications_offer.dart';
import 'package:url_launcher/url_launcher.dart';

/// The preview of the event an invitation code leads to, or `null` if it
/// leads nowhere.
final invitePreviewProvider = FutureProvider.autoDispose
    .family<EventPreview?, String>(
      (ref, code) => ref.watch(eventsRepositoryProvider).previewInvite(code),
    );

/// Where an invitation link leads: `/invite?code=...`.
///
/// An open route: without a session it offers to open the app or to sign in
/// (and come back here); with one, it shows the event and lets the user join.
class InviteScreen extends ConsumerWidget {
  const InviteScreen({required this.code, super.key});

  /// The code in the link; `null` or empty if the link was cut.
  final String? code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(currentUserProvider) != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Invitación')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: switch (code) {
              null || '' => const _InvalidLink(),
              final code when !signedIn => _SignedOut(code),
              final code => _Preview(code),
            },
          ),
        ),
      ),
    );
  }
}

/// Without a session the event cannot be shown: `event_preview` is only for
/// signed-in users, so a link alone reveals nothing.
class _SignedOut extends StatelessWidget {
  const _SignedOut(this.code);

  final String code;

  @override
  Widget build(BuildContext context) {
    // Sign-in and sign-up come back here when done.
    final from = AppRoutes.inviteWithCode(code);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Te han invitado a una quedada en Rumbo',
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        if (canOpenInApp(isWeb: kIsWeb, platform: defaultTargetPlatform)) ...[
          FilledButton.icon(
            onPressed: () => launchUrl(
              appInviteUri(code),
              // Replace this page instead of opening a new tab.
              webOnlyWindowName: '_self',
            ),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Abrir en la app'),
          ),
          const SizedBox(height: 4),
          const Text(
            'Si tienes Rumbo instalada en este móvil.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
        ],
        const Text(
          'Inicia sesión para ver la quedada y unirte.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () =>
              context.go(AppRoutes.withFrom(AppRoutes.login, from)),
          child: const Text('Iniciar sesión'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () =>
              context.go(AppRoutes.withFrom(AppRoutes.register, from)),
          child: const Text('Crear cuenta'),
        ),
      ],
    );
  }
}

class _Preview extends ConsumerWidget {
  const _Preview(this.code);

  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(invitePreviewProvider(code))) {
      AsyncData(value: null) => const _InvalidLink(),
      AsyncData(:final value?) => _EventCard(code: code, preview: value),
      AsyncValue(hasError: true, :final error) => Column(
        children: [
          Text(
            error is EventFailure
                ? eventFailureMessage(error)
                : eventFailureMessage(EventFailure.unknown),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => ref.invalidate(invitePreviewProvider(code)),
            child: const Text('Reintentar'),
          ),
        ],
      ),
      _ => const CircularProgressIndicator(),
    };
  }
}

/// The event and the button to join it.
///
/// Stateful only for [_joining], to disable the button while the request is
/// on its way.
class _EventCard extends ConsumerStatefulWidget {
  const _EventCard({required this.code, required this.preview});

  final String code;
  final EventPreview preview;

  @override
  ConsumerState<_EventCard> createState() => _EventCardState();
}

class _EventCardState extends ConsumerState<_EventCard> {
  bool _joining = false;

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview;
    final placeName = preview.placeName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                ListTile(
                  title: Text(
                    preview.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  subtitle: Text('Organiza ${preview.organizerName}'),
                ),
                ListTile(
                  leading: const Icon(Icons.event),
                  title: Text(
                    formatEventDates(
                      preview.startsAt,
                      preview.endsAt,
                      DateTime.now(),
                      openEnded: preview.openEnded,
                    ),
                  ),
                ),
                if (placeName != null)
                  ListTile(
                    leading: const Icon(Icons.place),
                    title: Text(placeName),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        if (preview.isMember) ...[
          const Text('Ya estás en esta quedada.', textAlign: TextAlign.center),
          const SizedBox(height: 12),
        ],
        SubmitButton(
          label: preview.isMember ? 'Ver quedada' : 'Unirme',
          submitting: _joining,
          onPressed: _join,
        ),
      ],
    );
  }

  /// Joins and opens the event. For a member it only opens it: joining
  /// again changes nothing and returns the id, which the preview lacks.
  Future<void> _join() async {
    setState(() => _joining = true);
    final messenger = ScaffoldMessenger.of(context);
    final String eventId;
    try {
      eventId = await ref.read(eventsRepositoryProvider).joinEvent(widget.code);
    } on EventFailure catch (failure) {
      if (mounted) setState(() => _joining = false);
      messenger.showSnackBar(
        SnackBar(content: Text(eventFailureMessage(failure))),
      );
      return;
    }
    if (!mounted) return;
    ref.invalidate(myEventsProvider);
    if (!widget.preview.isMember) {
      setState(() => _joining = false);
      await offerNotifications(context, ref);
      messenger.showSnackBar(
        const SnackBar(content: Text('Te has unido a la quedada')),
      );
    }
    if (!mounted) return;
    // `go`, not `push`: "back" from the event leads home, not to the
    // invitation.
    context.go(AppRoutes.event(eventId));
  }
}

class _InvalidLink extends StatelessWidget {
  const _InvalidLink();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Text(
          'Este enlace ya no es válido. Puede que lo hayan cambiado: pide uno '
          'nuevo a quien te invitó.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => context.go(AppRoutes.home),
          child: const Text('Ir al inicio'),
        ),
      ],
    );
  }
}

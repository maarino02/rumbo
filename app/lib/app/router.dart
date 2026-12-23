import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:rumbo/app/auth_redirect.dart';
import 'package:rumbo/app/routes.dart';
import 'package:rumbo/core/presentation/not_found_screen.dart';
import 'package:rumbo/features/auth/data/auth_repository.dart';
import 'package:rumbo/features/auth/domain/auth_user.dart';
import 'package:rumbo/features/auth/presentation/auth_callback_screen.dart';
import 'package:rumbo/features/auth/presentation/auth_state_provider.dart';
import 'package:rumbo/features/auth/presentation/forgot_password_screen.dart';
import 'package:rumbo/features/auth/presentation/login_screen.dart';
import 'package:rumbo/features/auth/presentation/magic_link_screen.dart';
import 'package:rumbo/features/auth/presentation/new_password_screen.dart';
import 'package:rumbo/features/auth/presentation/register_screen.dart';
import 'package:rumbo/features/chat/presentation/chat_screen.dart';
import 'package:rumbo/features/events/presentation/edit_event_screen.dart';
import 'package:rumbo/features/events/presentation/event_detail_screen.dart';
import 'package:rumbo/features/events/presentation/event_form_screen.dart';
import 'package:rumbo/features/events/presentation/invite_screen.dart';
import 'package:rumbo/features/events/presentation/join_repeat_screen.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';
import 'package:rumbo/features/locations/presentation/live_map_screen.dart';
import 'package:rumbo/features/polls/domain/poll_kind.dart';
import 'package:rumbo/features/polls/presentation/new_poll_screen.dart';
import 'package:rumbo/features/profile/presentation/profile_screen.dart';

/// Navigation of the app: maps each URL path to a screen.
///
/// It is a provider rather than a global variable so that it can read other
/// providers (for example the session, to redirect to sign-in) and so that
/// every test gets a fresh router from its own ProviderScope.
final routerProvider = Provider<GoRouter>((ref) {
  // The session as a Listenable the router can observe. It starts with the
  // user restored by Supabase.initialize in main.dart (known synchronously),
  // so there is no loading state; the stream then brings every change.
  // ValueNotifier only notifies when the value changes (AuthUser has ==).
  final session = ValueNotifier<AuthUser?>(
    ref.watch(authRepositoryProvider).currentUser,
  );
  // ref.listen, not ref.watch: watching would build a new GoRouter on every
  // sign-in and sign-out, losing the navigation history.
  ref.listen(authStateProvider, (_, next) {
    if (next case AsyncData(:final value)) session.value = value;
  });

  final router = GoRouter(
    // Runs redirect again whenever the session changes.
    refreshListenable: session,
    redirect: (context, state) =>
        authRedirect(signedIn: session.value != null, location: state.uri),
    routes: [
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => const HomeScreen(),
        // Sub-routes are stacked on top of home: /profile shows a back button
        // to home, even when opened directly from a URL.
        routes: [
          GoRoute(
            // Relative to the parent: 'profile', not '/profile'.
            path: AppRoutes.profile.substring(1),
            builder: (context, state) => const ProfileScreen(),
          ),
          GoRoute(
            path: AppRoutes.newPassword.substring(1),
            builder: (context, state) => const NewPasswordScreen(),
          ),
          // Before events/:id, which would otherwise take "new" as an id:
          // routes are matched in order.
          GoRoute(
            path: AppRoutes.newEvent.substring(1),
            builder: (context, state) =>
                switch (state.uri.queryParameters['repeat']) {
                  final String eventId => RepeatEventScreen(eventId: eventId),
                  null => const EventFormScreen(),
                },
          ),
          GoRoute(
            path: 'join/:id',
            builder: (context, state) =>
                JoinRepeatScreen(eventId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'events/:id',
            builder: (context, state) =>
                EventDetailScreen(eventId: state.pathParameters['id']!),
            // A sub-route of the event: "back" from the form goes to it.
            routes: [
              GoRoute(
                path: 'edit',
                builder: (context, state) =>
                    EditEventScreen(eventId: state.pathParameters['id']!),
              ),
              GoRoute(
                path: 'live',
                builder: (context, state) =>
                    LiveMapScreen(eventId: state.pathParameters['id']!),
              ),
              GoRoute(
                path: 'chat',
                builder: (context, state) =>
                    ChatScreen(eventId: state.pathParameters['id']!),
              ),
              GoRoute(
                path: 'polls/new',
                // A kind the app does not know (a link written by hand):
                // there is nothing to show, so back to the event.
                redirect: (context, state) => _pollKind(state) == null
                    ? AppRoutes.event(state.pathParameters['id']!)
                    : null,
                builder: (context, state) => NewPollScreen(
                  eventId: state.pathParameters['id']!,
                  kind: _pollKind(state)!,
                ),
              ),
            ],
          ),
        ],
      ),
      // Top level, not under home: it is also shown without a session.
      GoRoute(
        path: AppRoutes.invite,
        builder: (context, state) =>
            InviteScreen(code: state.uri.queryParameters['code']),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) =>
            LoginScreen(from: state.uri.queryParameters['from']),
      ),
      GoRoute(
        path: AppRoutes.register,
        builder: (context, state) =>
            RegisterScreen(from: state.uri.queryParameters['from']),
      ),
      GoRoute(
        path: AppRoutes.magicLink,
        builder: (context, state) => MagicLinkScreen(
          from: state.uri.queryParameters['from'],
          // `extra` is untyped (Object?): take it only if it is a String.
          initialEmail: switch (state.extra) {
            final String email => email,
            _ => null,
          },
        ),
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        builder: (context, state) => ForgotPasswordScreen(
          initialEmail: switch (state.extra) {
            final String email => email,
            _ => null,
          },
        ),
      ),
      GoRoute(
        path: AppRoutes.authCallback,
        builder: (context, state) => AuthCallbackScreen(uri: state.uri),
      ),
    ],
    errorBuilder: (context, state) => const NotFoundScreen(),
  );
  ref.onDispose(() {
    router.dispose();
    session.dispose();
  });
  return router;
});

/// The kind of poll in the `kind` query parameter, or `null` if it is missing
/// or unknown.
PollKind? _pollKind(GoRouterState state) {
  final value = state.uri.queryParameters['kind'];
  return PollKind.values.where((kind) => kind.dbValue == value).firstOrNull;
}

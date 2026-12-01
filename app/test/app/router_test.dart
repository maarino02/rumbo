import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rumbo/app/app.dart';
import 'package:rumbo/app/router.dart';
import 'package:rumbo/core/presentation/not_found_screen.dart';
import 'package:rumbo/features/home/presentation/home_screen.dart';

void main() {
  testWidgets('shows the not found page for an unknown route and goes back '
      'home', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: RumboApp()));

    // Navigate as if the user had opened a URL that does not exist.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeScreen)),
    );
    container.read(routerProvider).go('/no-existe');
    await tester.pumpAndSettle();

    expect(find.byType(NotFoundScreen), findsOneWidget);
    expect(find.text('Página no encontrada'), findsOneWidget);

    await tester.tap(find.text('Volver al inicio'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
  });
}

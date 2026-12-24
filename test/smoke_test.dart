import 'package:allure_construction/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('démarrage', (tester) async {
    app.main();
    await tester.pump();
    expect(find.byType(Scaffold), findsOneWidget);
  });
}

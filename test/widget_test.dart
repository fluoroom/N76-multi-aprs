import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:n76_multi_aprs/app/app_controller.dart';
import 'package:n76_multi_aprs/app/theme.dart';
import 'package:n76_multi_aprs/ui/home_page.dart';

void main() {
  testWidgets('home screen renders the offline hero and mode picker', (
    tester,
  ) async {
    final controller = AppController()..initialized = true;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(controller: controller),
      ),
    );

    expect(find.text('N76 MULTI APRS'), findsOneWidget);
    expect(find.text('RADIO OFFLINE'), findsOneWidget);
    expect(find.text('Sequencing mode'), findsOneWidget);
    expect(find.text('Radio native'), findsOneWidget);

    controller.dispose();
  });
}

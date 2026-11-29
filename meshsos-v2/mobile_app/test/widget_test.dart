import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/main.dart';

void main() {
  testWidgets('renders the MeshSOS beacon screen', (tester) async {
    await tester.pumpWidget(const MeshSOSApp());

    expect(find.text('MeshSOS'), findsOneWidget);
    expect(find.text('PANIC SOS'), findsOneWidget);
  });
}

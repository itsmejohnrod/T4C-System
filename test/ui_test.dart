// Run in Chrome: flutter test --platform chrome
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:t4c_system/main.dart';
import 'package:t4c_system/api.dart';

class FakeApi extends Api {
  final List<JsonMap> calls = [];
  bool fail = false;
  @override
  Future<JsonMap> request(String method, String path, [JsonMap? data]) async {
    calls.add({'method': method, 'path': path, 'data': data});
    if (fail) throw ApiFailure('Incorrect username or password.', 401);
    return {'user': {'id': 1, 'username': 'admin', 'role': 'admin'}, 'csrf': 'test'};
  }
}
void main() {
  testWidgets('Login validates required fields before sending credentials', (tester) async {
    final api = FakeApi();
    await tester.pumpWidget(MaterialApp(home: Login(api: api, onLogin: (_) async {})));
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(find.text('Enter your username.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
    expect(api.calls, isEmpty);
    api.client.close();
  });
  testWidgets('Login reports server rejection and allows retry', (tester) async {
    final api = FakeApi()..fail = true;
    await tester.pumpWidget(MaterialApp(home: Login(api: api, onLogin: (_) async {})));
    await tester.enterText(find.byType(TextFormField).at(0), 'admin');
    await tester.enterText(find.byType(TextFormField).at(1), 'wrong password');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Incorrect username or password.'), findsOneWidget);
    expect(api.calls.single['path'], 'login');
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
    api.client.close();
  });
  testWidgets('Resource editor prevents invalid room capacity', (tester) async {
    final api = FakeApi();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ResourceEditor(table: 'rooms', api: api, onSaved: () async {}, onCancel: () {})))));
    await tester.enterText(find.byType(TextFormField).at(0), 'Lab A');
    await tester.enterText(find.byType(TextFormField).at(1), '-1');
    await tester.enterText(find.byType(TextFormField).at(2), 'Building A');
    await tester.tap(find.text('Save changes'));
    await tester.pump();
    expect(find.text('Enter a positive whole number.'), findsOneWidget);
    expect(api.calls, isEmpty);
    api.client.close();
  });
}

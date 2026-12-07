import 'package:donbug/data/app_scope.dart';
import 'package:donbug/data/app_store.dart';
import 'package:donbug/data/models.dart';
import 'package:donbug/screens/web/web_dashboard_screen.dart';
import 'package:donbug/screens/web/web_payroll_screen.dart';
import 'package:donbug/screens/web/web_schedules_screen.dart';
import 'package:donbug/screens/web/web_shell.dart';
import 'package:donbug/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 5, 14, 14, 30);

/// 엔진에 알린 주소(`routeInformationUpdated`)를 [urls] 에 모으며 [WebShell] 을 띄운다.
Future<List<String>> _pump(WidgetTester tester) async {
  final urls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (call) async {
    if (call.method == 'routeInformationUpdated') urls.add((call.arguments as Map)['uri'] as String);
    return null;
  });
  addTearDown(() =>
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, null));
  final store = AppStore.seeded(now: _now)..switchRole(Role.employer);
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(store: store, child: MaterialApp(theme: appTheme, home: const WebShell())));
  await tester.pumpAndSettle();
  return urls;
}

/// 브라우저(시스템) 뒤로가기. 앱이 처리했으면 true, 아니면 사이트를 나간다.
Future<bool> _back(WidgetTester tester) async {
  final handled = await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  return handled;
}

void main() {
  test('메뉴마다 경로가 하나씩 있다', () {
    expect(WebMenu.paths.length, 10);
    expect(WebMenu.paths.toSet().length, 10);
    expect(WebMenu.paths[WebMenu.dashboard], 'dashboard');
    expect(WebMenu.paths[WebMenu.schedule], 'schedule');
    expect(WebMenu.paths[WebMenu.settings], 'settings');
  });

  testWidgets('메뉴를 옮기면 주소가 바뀌고, 뒤로가기는 이전 메뉴로 간다', (tester) async {
    final urls = await _pump(tester);
    expect(urls.last, '/dashboard');

    await tester.tap(find.text('근무표').first);
    await tester.pumpAndSettle();
    expect(urls.last, '/schedule');
    await tester.tap(find.text('인건비').first);
    await tester.pumpAndSettle();
    expect(urls.last, '/payroll');
    expect(find.byType(WebPayrollScreen), findsOneWidget);

    expect(await _back(tester), isTrue);
    expect(find.byType(WebSchedulesScreen), findsOneWidget);
    expect(urls.last, '/schedule');
    expect(await _back(tester), isTrue);
    expect(find.byType(WebDashboardScreen), findsOneWidget);
    expect(urls.last, '/dashboard');
  });

  testWidgets('같은 메뉴를 다시 눌러도 기록이 쌓이지 않는다', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('근무표').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('근무표').first);
    await tester.pumpAndSettle();
    expect(await _back(tester), isTrue);
    expect(find.byType(WebDashboardScreen), findsOneWidget);
  });

  testWidgets('/payroll 로 들어오면 인건비부터 연다', (tester) async {
    initialWebPath = '/payroll';
    final urls = await _pump(tester);
    expect(find.byType(WebPayrollScreen), findsOneWidget);
    expect(urls.last, '/payroll');
    expect(initialWebPath, isNull);
  });

  testWidgets('모르는 경로는 대시보드', (tester) async {
    initialWebPath = '/nope';
    final urls = await _pump(tester);
    expect(find.byType(WebDashboardScreen), findsOneWidget);
    expect(urls.last, '/dashboard');
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:donbug/data/api_client.dart';
import 'package:donbug/data/app_scope.dart';
import 'package:donbug/data/app_store.dart';
import 'package:donbug/data/seed.dart';
import 'package:donbug/screens/web/web_pos_qr_screen.dart';
import 'package:donbug/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 5, 14, 14, 30);

void main() {
  // QR 토큰은 출근 한 번에만 쓰인다. 다른 기기의 출근은 롱 폴링 → reload 로 오므로, 그때 POS 가 새 토큰을 받아야 한다.
  testWidgets('POS 서버 모드: 상태가 바뀌면 QR 토큰을 다시 받는다(받는 중이면 끝난 뒤 한 번 더)', (tester) async {
    SharedPreferences.setMockInitialValues({'donbug.access': 't', 'donbug.refresh': 'r'});
    final prefs = await SharedPreferences.getInstance();
    final stateJson = jsonEncode(buildSeed(_now).toJson());
    var qrGets = 0;
    final firstGate = Completer<void>();
    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/qr-token')) {
        final n = ++qrGets;
        if (n == 1) await firstGate.future;
        return http.Response(
            jsonEncode({
              'token': 'tok-$n',
              'expiresAt': DateTime.now().toUtc().add(const Duration(seconds: 25)).toIso8601String(),
              'periodSeconds': 30,
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response.bytes(utf8.encode(stateJson), 200, headers: {'content-type': 'application/json'});
    });
    final store = AppStore(buildSeed(_now),
        now: () => _now, api: ApiClient(prefs: prefs, baseUrl: 'http://x', client: mock));

    await tester.pumpWidget(AppScope(
        store: store, child: MaterialApp(theme: appTheme, home: const WebPosQrScreen())));
    await tester.pump();
    expect(qrGets, 1);

    await store.reload(); // 첫 토큰을 받는 중에 상태 변경
    await tester.pump();
    expect(qrGets, 1, reason: '받는 중에는 겹쳐 요청하지 않는다');
    firstGate.complete();
    await tester.pump();
    expect(qrGets, 2, reason: '끝난 뒤 한 번 더 받는다');

    await store.reload();
    await tester.pump();
    expect(qrGets, 3);
    expect(find.byKey(const ValueKey('pos-qr')), findsOneWidget);

    await tester.pumpWidget(const SizedBox()); // 1초 타이머·리스너 정리
    await store.reload();
    expect(qrGets, 3, reason: '화면을 닫으면 리스너도 빠진다');
  });
}

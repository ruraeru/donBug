import 'dart:convert';

import 'package:donbug/data/api_client.dart';
import 'package:donbug/data/app_scope.dart';
import 'package:donbug/data/app_store.dart';
import 'package:donbug/data/seed.dart';
import 'package:donbug/screens/email_auth_screen.dart';
import 'package:donbug/screens/employee/login_screen.dart';
import 'package:donbug/screens/employee/role_select_screen.dart';
import 'package:donbug/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 5, 14, 14, 30);

/// 보낸 요청을 [sent] (경로 → 본문)에 모으는 가짜 서버로 로그인 화면을 띄우고 이메일 화면까지 들어간다.
/// /me/state 는 매장 없는 새 사용자 상태를 준다.
Future<ApiClient> _open(WidgetTester t, Map<String, Object?> sent, {int loginStatus = 200}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final fresh = buildSeed(_now);
  fresh.session
    ..employeeStoreId = ''
    ..ownerStoreId = '';
  final state = utf8.encode(jsonEncode(fresh.toJson()));
  const tokens = '{"accessToken":"a","refreshToken":"r"}';
  final api = ApiClient(
      prefs: prefs,
      baseUrl: 'http://x',
      client: MockClient((req) async {
        final path = req.url.path;
        if (!path.startsWith('/api/auth/email/')) return http.Response.bytes(state, 200);
        sent[path] = jsonDecode(req.body);
        if (path.endsWith('/code') || path.endsWith('/password')) return http.Response('', 204);
        if (path.endsWith('/login') && loginStatus != 200) {
          return http.Response.bytes(
              utf8.encode('{"code":"INVALID_CREDENTIALS","message":"이메일 또는 비밀번호가 맞지 않아요"}'), loginStatus,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        return http.Response(tokens, 200);
      }));
  final store = AppStore(buildSeed(_now), now: () => _now, api: api);
  await t.pumpWidget(AppScope(store: store, child: const MaterialApp(home: LoginScreen())));
  await t.tap(find.text('이메일로 시작하기'));
  await t.pumpAndSettle();
  expect(find.byType(EmailAuthScreen), findsOneWidget);
  return api;
}

Finder _field(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is LabeledField && w.label == label), matching: find.byType(TextField));

Future<void> _tap(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text));
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('이메일 로그인 → 토큰 저장 후 역할 선택', (t) async {
    final sent = <String, Object?>{};
    final api = await _open(t, sent);
    await t.enterText(_field('이메일'), ' me@x.kr ');
    await t.enterText(_field('비밀번호'), 'password1');
    await _tap(t, '로그인');
    expect(sent['/api/auth/email/login'], {'email': 'me@x.kr', 'password': 'password1'});
    expect(api.hasToken, isTrue);
    expect(find.byType(RoleSelectScreen), findsOneWidget);
  });

  testWidgets('틀린 비밀번호 → 서버 문구를 띄우고 화면에 남는다', (t) async {
    final api = await _open(t, {}, loginStatus: 401);
    await t.enterText(_field('이메일'), 'me@x.kr');
    await t.enterText(_field('비밀번호'), 'wrong-password');
    await _tap(t, '로그인');
    expect(find.text('이메일 또는 비밀번호가 맞지 않아요'), findsOneWidget);
    expect(api.hasToken, isFalse);
    expect(find.byType(EmailAuthScreen), findsOneWidget);
  });

  testWidgets('회원가입: 코드 요청 → 가입 → 역할 선택', (t) async {
    final sent = <String, Object?>{};
    final api = await _open(t, sent);
    await _tap(t, '회원가입');
    await t.enterText(_field('이름'), '김알바');
    await t.enterText(_field('이메일'), 'new@x.kr');
    await _tap(t, '인증 코드 받기');
    expect(sent['/api/auth/email/code'], {'email': 'new@x.kr', 'purpose': 'signup'});
    expect(find.text('인증 코드 다시 받기'), findsOneWidget);

    // 비밀번호가 짧으면 보내지 않는다.
    await t.enterText(_field('인증 코드'), '123456');
    await t.enterText(_field('비밀번호'), 'short');
    await _tap(t, '가입하기');
    expect(sent.containsKey('/api/auth/email/signup'), isFalse);

    // 비밀번호 확인이 다르면 보내지 않는다.
    await t.enterText(_field('비밀번호'), 'password1');
    await t.enterText(_field('비밀번호 확인'), 'password2');
    await _tap(t, '가입하기');
    expect(sent.containsKey('/api/auth/email/signup'), isFalse);
    expect(find.text('비밀번호 확인이 비밀번호와 달라요'), findsOneWidget);

    await t.enterText(_field('비밀번호 확인'), 'password1');
    await _tap(t, '가입하기');
    expect(sent['/api/auth/email/signup'],
        {'email': 'new@x.kr', 'code': '123456', 'password': 'password1', 'name': '김알바'});
    expect(api.hasToken, isTrue);
    expect(find.byType(RoleSelectScreen), findsOneWidget);
  });

  testWidgets('비밀번호 재설정 → 로그인 화면으로 돌아온다', (t) async {
    final sent = <String, Object?>{};
    await _open(t, sent);
    await _tap(t, '비밀번호를 잊었어요');
    await t.enterText(_field('이메일'), 'me@x.kr');
    await _tap(t, '인증 코드 받기');
    expect(sent['/api/auth/email/code'], {'email': 'me@x.kr', 'purpose': 'reset'});
    await t.enterText(_field('인증 코드'), '654321');
    await t.enterText(_field('새 비밀번호'), 'newpassword');
    await _tap(t, '비밀번호 바꾸기');
    expect(sent['/api/auth/email/password'], {'email': 'me@x.kr', 'code': '654321', 'password': 'newpassword'});
    expect(find.text('로그인'), findsOneWidget);
    expect(find.text('회원가입'), findsOneWidget);
  });
}

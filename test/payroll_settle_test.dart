// 인건비 정산 확정 · PDF 내보내기.
// PDF 를 눈으로 보려면 PDF_OUT=<폴더> 로 돌리면 그 폴더에 파일을 쓴다(커밋하지 않음).
import 'dart:convert';
import 'dart:io';

import 'package:donbug/data/api_client.dart';
import 'package:donbug/data/app_store.dart';
import 'package:donbug/data/models.dart';
import 'package:donbug/data/seed.dart';
import 'package:donbug/screens/web/web_payroll_pdf.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 5, 14, 14, 30);

AppStore _owner() => AppStore.seeded(now: _now)..switchRole(Role.employer);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('끝난 달만 확정, 확정 뒤 공제가 바뀌어도 금액 고정, 취소하면 실시간 값', () {
    final s = _owner();
    expect(s.monthOver(2026, 5), isFalse);
    expect(s.settlePayroll(2026, 5), isFalse, reason: '이번 달은 확정 못 함');
    expect(s.settlementOf(2026, 5), isNull);

    final before = s.payrollRows(2026, 4);
    final total = s.laborTotal(2026, 4);
    expect(before, isNotEmpty);
    expect(s.settlePayroll(2026, 4), isTrue);
    expect(s.settlePayroll(2026, 4), isFalse, reason: '같은 달 두 번 확정 안 됨');
    expect(s.settlementOf(2026, 4)!.confirmedAt, _now.toIso8601String());

    final staff = before.first.$1;
    final oldNet = before.first.$2.net;
    // 시급 변경은 오늘부터라 지난달에 안 닿는다. 공제는 그 달 계산에 바로 닿는다.
    s.updateStaff(staff.id, wage: staff.wage,
        deduction: staff.deduction == Deduction.none ? Deduction.insurance : Deduction.none);
    expect(s.payslip(staff.id, 2026, 4).net, isNot(oldNet), reason: '실시간 계산은 바뀐다');
    expect(s.payrollRows(2026, 4).first.$2.net, oldNet);
    expect(s.laborTotal(2026, 4), total);

    s.cancelPayrollSettlement(2026, 4);
    expect(s.settlementOf(2026, 4), isNull);
    expect(s.payrollRows(2026, 4).first.$2.net, s.payslip(staff.id, 2026, 4).net);
  });

  test('정산은 Store JSON 의 선택 필드: 왕복되고, 없는 응답(예전 서버)도 읽는다', () {
    final s = _owner()..settlePayroll(2026, 4);
    final j = s.store.toJson();
    final back = Store.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>);
    expect(back.settlements['2026-04']!.rows.length, s.settlementOf(2026, 4)!.rows.length);
    expect(back.settlements['2026-04']!.rows.first.toJson(), s.settlementOf(2026, 4)!.rows.first.toJson());

    final old = Map<String, dynamic>.of(j)..remove('settlements');
    expect(Store.fromJson(old).settlements, isEmpty);
    expect(AppState.version, 4);
  });

  test('서버 모드: POST 뒤 서버가 계산해 저장한 값으로 다시 읽는다, 취소는 DELETE', () async {
    SharedPreferences.setMockInitialValues({'donbug.access': 't', 'donbug.refresh': 'r'});
    final prefs = await SharedPreferences.getInstance();
    final served = buildSeed(_now);
    final cafe = served.stores.firstWhere((x) => x.id == 'st-cafe');
    final staffId = served.staff.firstWhere((x) => x.storeId == cafe.id && x.active).id;
    cafe.settlements['2026-04'] = PayrollSettlement(confirmedAt: '2026-05-01T09:30:00.123456', rows: [
      SettledPay(staffId: staffId, minutes: 600, base: 103200, weeklyHoliday: 0, premium: 0, deduction: 3405),
    ]);
    final stateJson = jsonEncode(served.toJson());
    final calls = <String>[];
    final api = ApiClient(
        prefs: prefs,
        baseUrl: 'http://x',
        client: MockClient((req) async {
          calls.add('${req.method} ${req.url.path}');
          if (req.url.path == '/api/v1/me/state') {
            return http.Response.bytes(utf8.encode(stateJson), 200, headers: {'content-type': 'application/json'});
          }
          return http.Response('', req.method == 'DELETE' ? 204 : 200);
        }));
    final s = AppStore(buildSeed(_now), now: () => _now, api: api)..login(Role.employer);
    calls.clear();

    expect(s.settlePayroll(2026, 4), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(calls.first, 'POST /api/v1/stores/st-cafe/payroll-settlements/2026-04');
    expect(calls.last, 'GET /api/v1/me/state');
    final rows = s.payrollRows(2026, 4);
    expect(rows.length, 1);
    expect(rows.single.$2.net, 103200 - 3405);
    expect(s.laborTotal(2026, 4), 103200);

    calls.clear();
    s.cancelPayrollSettlement(2026, 4);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(calls.first, 'DELETE /api/v1/stores/st-cafe/payroll-settlements/2026-04');
  });

  test('PDF: %PDF 로 시작하고, 화면과 같은 값으로 만든다', () async {
    final s = _owner()..settlePayroll(2026, 4);
    final font = await rootBundle.load(payrollPdfFont);
    Future<List<int>> make(int month) => payrollPdf(
          font: font,
          storeName: s.store.name,
          month: DateTime(2026, month),
          createdAt: _now,
          rows: [
            for (final (st, p) in s.payrollRows(2026, month, projected: month == 5))
              (s.personOf(st).fullName, st.kind.label, p),
          ],
          settledAt: s.settlementOf(2026, month)?.confirmedAt,
          projected: month == 5,
        );
    for (final month in [4, 5]) {
      final bytes = await make(month);
      expect(bytes.length, greaterThan(1000));
      expect(ascii.decode(bytes.sublist(0, 4)), '%PDF');
      final out = Platform.environment['PDF_OUT'];
      if (out != null) File('$out/인건비_2026-0$month.pdf').writeAsBytesSync(bytes);
    }
  });
}

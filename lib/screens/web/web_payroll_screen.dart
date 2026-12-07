import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/app_scope.dart';
import '../../data/format.dart';
import '../../data/models.dart';
import '../../theme.dart';
import '../../data/payroll.dart';
import '../../widgets/common.dart';
import 'web_common.dart';
import 'web_download.dart';
import 'web_payroll_pdf.dart';

/// W4 인건비·급여 정산 (콘텐츠 영역). 이번 달은 남은 예정 근무까지 포함한 예상치.
class WebPayrollScreen extends StatefulWidget {
  const WebPayrollScreen({super.key});

  @override
  State<WebPayrollScreen> createState() => _WebPayrollScreenState();
}

class _WebPayrollScreenState extends State<WebPayrollScreen> {
  DateTime? _month;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final t = store.today;
    final thisMonth = DateTime(t.year, t.month);
    final month = _month ?? thisMonth;
    final current = month == thisMonth;
    // 서버가 주는 근무 기록은 지난달부터라 그 이전 달은 계산할 수 없다.
    final earliest = DateTime(t.year, t.month - 1);
    final total = store.laborTotal(month.year, month.month, projected: current);
    final last = store.laborTotal(month.year, month.month - 1);
    final diff = last == 0 ? 0 : ((total - last) / last * 100).round();
    // 정산 확정한 달은 고정 금액. PDF 도 이 값을 그대로 쓴다.
    final settled = store.settlementOf(month.year, month.month);
    final rows = store.payrollRows(month.year, month.month, projected: current);
    final trend = [
      for (var i = 5; i >= 0; i--)
        if (!DateTime(month.year, month.month - i).isBefore(earliest))
          (
            DateTime(month.year, month.month - i),
            store.laborTotal(month.year, month.month - i, projected: current && i == 0),
          ),
    ];
    final missingClockOut = rows.fold(0, (n, r) => n + r.$2.missingClockOut);
    final maxTrend = trend.fold(1, (m, x) => x.$2 > m ? x.$2 : m);
    bool isLast(int i) => i == trend.length - 1;
    String stamp(String iso) {
      final t = DateTime.parse(iso);
      return '${dotDate(t)} ${clock(t)}';
    }

    Future<void> exportPdf() async {
      final bytes = await payrollPdf(
        font: await rootBundle.load(payrollPdfFont),
        storeName: store.store.name,
        month: month,
        createdAt: store.now,
        rows: [for (final (s, p) in rows) (store.personOf(s).fullName, s.kind.label, p)],
        settledAt: settled?.confirmedAt,
        projected: current,
      );
      if (!context.mounted) return;
      final ok = downloadBytes(bytes, '인건비_${store.store.name}_${ym(month)}.pdf', 'application/pdf');
      showToast(context, ok ? 'PDF 를 저장했어요' : 'PDF 저장은 웹에서만 돼요');
    }

    void settle() {
      if (!store.monthOver(month.year, month.month)) {
        showToast(context, '${month.month}월은 아직 끝나지 않아 정산을 확정할 수 없어요. 다음 달 1일부터 확정해 주세요');
        return;
      }
      if (store.settlePayroll(month.year, month.month)) showToast(context, '${month.month}월 정산을 확정했어요');
    }

    Future<void> cancelSettle() async {
      final ok = await showConfirmDialog(context,
          title: '${month.month}월 정산 확정을 취소할까요?',
          message: '고정한 금액이 지워지고 지금 근태 기록으로 다시 계산해요.',
          confirmLabel: '확정 취소',
          confirmVariant: AppButtonVariant.danger);
      if (!ok || !context.mounted) return;
      store.cancelPayrollSettlement(month.year, month.month);
      showToast(context, '${month.month}월 정산 확정을 취소했어요');
    }

    return WebPage(
      title: '인건비 · 급여 정산',
      subtitle: settled != null
          ? '${month.year}년 ${month.month}월 · 정산 확정 금액(확정 뒤 바뀐 근태는 반영하지 않아요)'
          : '${month.year}년 ${month.month}월 · 근태 기록 기준 자동 계산'
              '${current ? ' · 남은 근무는 예정대로 계산' : ''}',
      actions: [
        SizedBox(
          height: 42,
          child: MonthNav(month: month, max: thisMonth, min: earliest, onChanged: (m) => setState(() => _month = m)),
        ),
        WebButton('PDF 내보내기', style: WebButtonStyle.outline, onPressed: exportPdf),
        if (settled == null)
          WebButton('정산 확정', onPressed: settle)
        else ...[
          Pill('확정됨 · ${stamp(settled.confirmedAt)}'),
          WebButton('확정 취소', style: WebButtonStyle.outline, onPressed: cancelSettle),
        ],
      ],
      children: [
        if (missingClockOut > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('퇴근 기록 없는 근무 $missingClockOut건은 급여에서 빠져 있어요. 근태에서 퇴근 시각을 고쳐 주세요.',
                style: AppText.style(13, FontWeight.w500, AppColors.danger)),
          ),
        WebRow(children: [
          _Stat(current ? '이번 달 예상 인건비' : '${month.month}월 인건비', wonText(total)),
          _Stat('지급 대상', '${rows.length}명'),
          _Stat('지난달 대비', '${diff > 0 ? '+' : ''}$diff%',
              valueColor: diff > 0 ? AppColors.danger : AppColors.primary),
        ]),
        WebSplit(
          rightWidth: 300,
          gap: 20,
          left: AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('직원별 정산', style: AppText.style(16, FontWeight.w500)),
                const SizedBox(height: 14),
                LayoutBuilder(builder: (context, c) {
                  // 좁아서 가로 스크롤이 생기면 실수령 열을 이름 바로 뒤로 당긴다.
                  final narrow = c.maxWidth < 640;
                  List<T> order<T>(List<T> l) => narrow ? [l[0], l[6], ...l.sublist(1, 6)] : l;
                  return WebTable(
                    columns: order(const ['직원', '근무시간', '기본급', '주휴', '가산', '공제', '실수령']),
                    flex: order(const [130, 100, 120, 100, 100, 100, 120]),
                    numeric: const {1, 2, 3, 4, 5, 6},
                    onRowTap: (i) => _showDetail(context, rows[i].$1, rows[i].$2, month),
                    rows: [
                      for (final (s, p) in rows)
                        order([
                          webStaffCell(store, s),
                          webCellText(hours(p.minutes)),
                          webCellText(comma(p.base)),
                          webCellText(comma(p.weeklyHoliday)),
                          webCellText(comma(p.premium)),
                          webCellText(p.deduction == 0 ? '0' : '-${comma(p.deduction)}'),
                          webCellText(comma(p.net),
                              color: AppColors.textPrimary, weight: FontWeight.w500),
                        ]),
                    ],
                  );
                }),
                if (rows.isEmpty) const EmptyNote('정산할 직원이 없어요'),
              ],
            ),
          ),
          right: AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('월별 인건비 추이', style: AppText.style(16, FontWeight.w500)),
                const SizedBox(height: 14),
                SizedBox(
                  height: 260,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < trend.length; i++)
                        Expanded(
                          child: Tooltip(
                            message: wonText(trend[i].$2),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                // 만 원 단위 값. 이번 달만 강조색, 나머지는 회색.
                                Text('${comma((trend[i].$2 / 10000).round())}만',
                                    style: AppText.style(
                                        11,
                                        isLast(i) ? FontWeight.w500 : FontWeight.w400,
                                        isLast(i) ? AppColors.primary : AppColors.textTertiary)),
                                const SizedBox(height: 4),
                                Container(
                                  height: 200 * trend[i].$2 / maxTrend,
                                  margin: const EdgeInsets.symmetric(horizontal: 6),
                                  decoration: BoxDecoration(
                                    color: isLast(i) ? AppColors.primary : AppColors.border,
                                    borderRadius:
                                        const BorderRadius.vertical(top: Radius.circular(4)),
                                  ),
                                ),
                                const Divider(height: 1, thickness: 1, color: AppColors.border),
                                const SizedBox(height: 8),
                                Text('${trend[i].$1.month}월',
                                    style: AppText.style(11, FontWeight.w400,
                                        isLast(i) ? AppColors.textPrimary : AppColors.textSecondary)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {this.valueColor});

  final String label, value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: AppText.style(13, FontWeight.w400, AppColors.textSecondary)),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value,
                  style: AppText.style(28, FontWeight.w500, valueColor ?? AppColors.textPrimary)),
            ),
          ],
        ),
      );
}

/// 직원 한 명의 그 달 급여 내역 + 근무 기록.
Future<void> _showDetail(BuildContext context, Staff s, Payslip slip, DateTime month) {
  final store = AppScope.read(context);
  return showWebDialog<void>(
    context,
    title: '${store.personOf(s).fullName} · ${month.month}월 급여',
    width: 560,
    builder: (ctx, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PayBreakdown(slip: slip, staff: s),
      const SizedBox(height: 16),
      // 위 금액 카드 안쪽 글자와 같은 x 로 맞춘다.
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Text('근무 기록 ${slip.entries.length}건', style: AppText.style(14, FontWeight.w500)),
      ),
      const SizedBox(height: 8),
      for (final e in slip.entries)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(children: [
            Expanded(child: Text(md(e.day), style: AppText.style(13, FontWeight.w500))),
            Text('${clock(e.start)}–${clock(e.end)}${e.planned ? ' (예정)' : ''}',
                style: AppText.style(13, FontWeight.w400, AppColors.textSecondary)),
            const SizedBox(width: 16),
            SizedBox(
              width: 70,
              child: Text(hours(e.minutes),
                  textAlign: TextAlign.right, style: AppText.style(13, FontWeight.w500)),
            ),
          ]),
        ),
    ]),
  );
}

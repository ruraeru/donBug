import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../data/format.dart';
import '../../data/payroll.dart';
import '../../theme.dart';

/// PDF 전용 한글 폰트(TrueType). 번들 OTF 는 CFF 라 pdf 패키지가 못 쓴다.
const payrollPdfFont = 'assets/fonts/NotoSansKR-Regular.ttf';

/// W4 인건비 PDF. [rows] 는 화면 표와 같은 값(이름, 유형, 급여)을 그대로 받는다.
/// [settledAt] 이 있으면 "정산 확정" 일시를, [projected] 면 예상치임을 적는다.
Future<Uint8List> payrollPdf({
  required ByteData font,
  required String storeName,
  required DateTime month,
  required DateTime createdAt,
  required List<(String, String, Payslip)> rows,
  String? settledAt,
  bool projected = false,
}) {
  final f = pw.Font.ttf(font);
  PdfColor c(Color color) => PdfColor.fromInt(color.toARGB32());
  String stamp(DateTime t) => '${dotDate(t)} ${clock(t)}';
  int sum(int Function(Payslip p) of) => rows.fold(0, (s, r) => s + of(r.$3));
  String minus(int n) => n == 0 ? '0' : '-${comma(n)}';

  final doc = pw.Document(
    title: '$storeName ${month.year}년 ${month.month}월 인건비',
    theme: pw.ThemeData.withFont(base: f, bold: f, italic: f, boldItalic: f),
  );
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (_) => [
      pw.Text('인건비 · 급여 정산', style: pw.TextStyle(fontSize: 20, color: c(AppColors.textPrimary))),
      pw.SizedBox(height: 6),
      pw.Text('$storeName · ${month.year}년 ${month.month}월',
          style: pw.TextStyle(fontSize: 13, color: c(AppColors.textPrimary))),
      pw.SizedBox(height: 4),
      pw.Text(
        [
          '만든 날짜 ${stamp(createdAt)}',
          if (settledAt != null) '정산 확정 · ${stamp(DateTime.parse(settledAt))}',
          if (settledAt == null) projected ? '예상치(남은 근무는 예정대로 계산)' : '미확정',
        ].join('   '),
        style: pw.TextStyle(fontSize: 10, color: c(settledAt != null ? AppColors.primary : AppColors.textSecondary)),
      ),
      pw.SizedBox(height: 16),
      pw.TableHelper.fromTextArray(
        headers: const ['직원', '유형', '근무시간', '기본급', '주휴', '가산', '공제', '실수령'],
        data: [
          for (final (name, kind, p) in rows)
            [name, kind, hours(p.minutes), comma(p.base), comma(p.weeklyHoliday), comma(p.premium),
              minus(p.deduction), comma(p.net)],
          [
            '합계 ${rows.length}명', '', hours(sum((p) => p.minutes)), comma(sum((p) => p.base)),
            comma(sum((p) => p.weeklyHoliday)), comma(sum((p) => p.premium)), minus(sum((p) => p.deduction)),
            comma(sum((p) => p.net)),
          ],
        ],
        headerStyle: pw.TextStyle(fontSize: 9, color: c(AppColors.textSecondary)),
        headerDecoration: pw.BoxDecoration(color: c(AppColors.bg)),
        cellStyle: const pw.TextStyle(fontSize: 9),
        cellAlignments: {for (var i = 2; i < 8; i++) i: pw.Alignment.centerRight},
        headerAlignments: {for (var i = 0; i < 8; i++) i: i < 2 ? pw.Alignment.centerLeft : pw.Alignment.centerRight},
        columnWidths: const {0: pw.FlexColumnWidth(2.2), 1: pw.FlexColumnWidth(1.1)},
        defaultColumnWidth: const pw.FlexColumnWidth(1.4),
        border: pw.TableBorder(horizontalInside: pw.BorderSide(color: c(AppColors.border), width: 0.5)),
      ),
      pw.SizedBox(height: 10),
      pw.Text('세전 인건비 합계 ${wonText(sum((p) => p.gross))} · 실수령 합계 ${wonText(sum((p) => p.net))}',
          style: pw.TextStyle(fontSize: 11, color: c(AppColors.textPrimary))),
    ],
  ));
  return doc.save();
}

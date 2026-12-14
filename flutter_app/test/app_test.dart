import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledgerly/main.dart';
import 'package:ledgerly/parser.dart';
import 'package:ledgerly/pdf.dart' as pdf;
import 'package:ledgerly/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

Uint8List makePdf(String text, {String? password}) {
  final doc = PdfDocument();
  doc.pages.add().graphics.drawString(text, PdfStandardFont(PdfFontFamily.helvetica, 10));
  if (password != null) doc.security.userPassword = password;
  final bytes = Uint8List.fromList(doc.saveSync());
  doc.dispose();
  return bytes;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('offline parser', () {
    test('CSV lines with DR/CR', () {
      final r = parseStatementText('Date,Description,Amount,Type\n'
          '2026-06-25, Starbucks, 12.50, DR\n2026-06-26, Refund, 45.00, CR');
      expect(r.length, 2);
      expect([r[0].title, r[0].amount, r[0].type, r[0].category], ['Starbucks', 12.5, 'EXPENSE', 'Food']);
      expect(DateTime.fromMillisecondsSinceEpoch(r[0].date), DateTime(2026, 6, 25));
      expect([r[1].type, r[1].amount], ['INCOME', 45.0]);
    });

    test('unstructured line', () {
      final r = parseStatementText('Salary payment received: +2500.00').single;
      expect([r.amount, r.type, r.category], [2500.0, 'INCOME', 'Salary']);
    });

    test('negative amount is expense', () {
      expect(parseStatementText('05/01/2026; Uber trip; -23.40').single.type, 'EXPENSE');
    });
  });

  test('AI response parsing tolerates string amounts and bad dates', () {
    final r = parseAIResponse('{"transactions":[{"title":"Rent","amount":"1200","type":"EXPENSE","category":"Housing","dateString":"2026-05-01"},'
        '{"title":"X","amount":3,"type":"INCOME","dateString":"nope"}]}');
    expect([r[0].amount, r[0].category, r[1].amount, r[1].type], [1200.0, 'Housing', 3.0, 'INCOME']);
  });

  group('pdf', () {
    test('plain PDF', () async {
      final bytes = makePdf('2026-06-25, Starbucks, 12.50, DR');
      expect(pdf.isPdfEncrypted(bytes), isFalse);
      expect(await pdf.extractTextFromPdf(bytes, null), contains('Starbucks'));
    });

    test('password-protected PDF', () async {
      final bytes = makePdf('2026-06-25, Netflix, 15.99, DR', password: 'secret');
      expect(pdf.isPdfEncrypted(bytes), isTrue);
      await expectLater(pdf.extractTextFromPdf(bytes, null), throwsA(isA<pdf.PasswordRequiredException>()));
      await expectLater(pdf.extractTextFromPdf(bytes, 'wrong'), throwsA(isA<pdf.IncorrectPasswordException>()));
      expect(await pdf.extractTextFromPdf(bytes, 'secret'), contains('Netflix'));
    });
  });

  test('store: add, import, delete, clear', () async {
    final store = ExpenseStore(await openLedgerDb(inMemoryDatabasePath));
    final messages = <String>[];
    store.onMessage = messages.add;

    await store.addManualTransaction('  ', 10, 'EXPENSE', 'Food', 1000);
    expect(store.transactions.single.title, 'Manual Expense');

    await store.parseBankStatement('2026-06-25, Starbucks, 12.50, DR\n2026-06-26, Refund, 45.00, CR', false);
    expect(store.parsedPreview.length, 2);
    await store.saveImportedTransactions({1});
    expect(store.transactions.length, 2);
    expect(store.transactions.first.isBankImported, isTrue); // newest date first
    expect(messages.last, 'Saved 1 transactions to your ledger!');

    await store.deleteTransaction(store.transactions.first);
    expect(store.transactions.length, 1);
    await store.clearAllTransactions();
    expect(store.transactions, isEmpty);
  });

  testWidgets('app renders overview and switches tabs', (tester) async {
    final store = await tester.runAsync(() async => ExpenseStore(await openLedgerDb(inMemoryDatabasePath)));
    await tester.pumpWidget(LedgerlyApp(store: store!));
    expect(find.text('Your Ledger is Clean'), findsOneWidget);
    await tester.tap(find.text('Add Entry'));
    await tester.pumpAndSettle();
    expect(find.text('Manual Ledger Entry'), findsOneWidget);
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(find.text('Parse Statement PDF'), findsOneWidget);
  });
}

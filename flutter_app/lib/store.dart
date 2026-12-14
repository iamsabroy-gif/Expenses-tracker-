// Port of TransactionEntity + Room DB + ExpenseViewModel.
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'parser.dart';
import 'pdf.dart' as pdf;

class Txn {
  final int? id;
  final String title;
  final double amount;
  final String type; // "INCOME" or "EXPENSE"
  final String category;
  final int date; // epoch millis
  final bool isBankImported;
  final String? rawText;

  const Txn({this.id, required this.title, required this.amount, required this.type,
      required this.category, required this.date, this.isBankImported = false, this.rawText});

  bool get isIncome => type == 'INCOME';

  Map<String, Object?> toMap() => {
        'id': id, 'title': title, 'amount': amount, 'type': type, 'category': category,
        'date': date, 'isBankImported': isBankImported ? 1 : 0, 'rawText': rawText,
      };

  factory Txn.fromMap(Map<String, Object?> m) => Txn(
        id: m['id'] as int, title: m['title'] as String, amount: (m['amount'] as num).toDouble(),
        type: m['type'] as String, category: m['category'] as String, date: m['date'] as int,
        isBankImported: m['isBankImported'] == 1, rawText: m['rawText'] as String?,
      );
}

Future<Database> openLedgerDb([String? path]) async => openDatabase(
      path ?? p.join(await getDatabasesPath(), 'expense_tracker_db'),
      version: 1,
      onCreate: (db, _) => db.execute('''CREATE TABLE transactions(
        id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, amount REAL NOT NULL,
        type TEXT NOT NULL, category TEXT NOT NULL, date INTEGER NOT NULL,
        isBankImported INTEGER NOT NULL DEFAULT 0, rawText TEXT)'''),
    );

class ExpenseStore extends ChangeNotifier {
  ExpenseStore(this._db);
  final Database _db;

  List<Txn> transactions = [];

  // Import state
  bool isParsing = false;
  List<ParsedRecord> parsedPreview = [];
  Uint8List? pdfBytes;
  String? pdfFileName;
  bool isPdfEncrypted = false;

  /// Transient error/success messages, shown as snackbars by the UI.
  void Function(String message)? onMessage;

  Future<void> load() async {
    final rows = await _db.query('transactions', orderBy: 'date DESC, id DESC');
    transactions = rows.map(Txn.fromMap).toList();
    notifyListeners();
  }

  Future<void> addManualTransaction(String title, double amount, String type, String category, int date) async {
    final t = title.trim();
    await _db.insert('transactions', Txn(
      title: t.isNotEmpty ? t : (type == 'INCOME' ? 'Manual Income' : 'Manual Expense'),
      amount: amount, type: type, category: category, date: date,
    ).toMap());
    await load();
  }

  Future<void> deleteTransaction(Txn t) async {
    await _db.delete('transactions', where: 'id = ?', whereArgs: [t.id]);
    await load();
  }

  Future<void> clearAllTransactions() async {
    await _db.delete('transactions');
    await load();
  }

  void _setParsing() {
    isParsing = true;
    parsedPreview = [];
    notifyListeners();
  }

  void _finishParse(List<ParsedRecord> records, bool useAI, String source) {
    isParsing = false;
    if (records.isEmpty) {
      onMessage?.call(useAI
          ? 'AI could not find any transactions in this $source.'
          : 'Could not find any transactions in this format offline. Try switching to AI Smart Parse!');
    } else {
      parsedPreview = records;
      onMessage?.call('Successfully parsed ${records.length} transactions${source == 'text' ? '' : ' from PDF'}!');
    }
    notifyListeners();
  }

  void _fail(Object e, String fallback) {
    isParsing = false;
    onMessage?.call(e is Exception ? e.toString().replaceFirst('Exception: ', '') : fallback);
    notifyListeners();
  }

  Future<void> parseBankStatement(String text, bool useAI) async {
    if (text.trim().isEmpty) {
      onMessage?.call('Please paste some bank statement text first.');
      return;
    }
    _setParsing();
    try {
      _finishParse(useAI ? await parseWithAI(text) : parseStatementText(text), useAI, 'text');
    } catch (e) {
      _fail(e, 'An unexpected error occurred while parsing.');
    }
  }

  void setPdfFile(Uint8List? bytes, String? name) {
    pdfBytes = bytes;
    pdfFileName = bytes == null ? null : (name ?? 'statement.pdf');
    isPdfEncrypted = bytes != null && pdf.isPdfEncrypted(bytes);
    if (isPdfEncrypted) onMessage?.call('This statement PDF is encrypted. Please enter the password to decrypt it.');
    notifyListeners();
  }

  Future<void> parsePdfStatement(String? password, bool useAI) async {
    final bytes = pdfBytes;
    if (bytes == null) return;
    _setParsing();
    try {
      final text = await pdf.extractTextFromPdf(bytes, password);
      if (text.trim().isEmpty) {
        isParsing = false;
        onMessage?.call('The PDF file loaded but no text content could be extracted. It might be a scanned image PDF.');
        notifyListeners();
        return;
      }
      _finishParse(useAI ? await parseWithAI(text) : parseStatementText(text), useAI, "PDF's text");
    } on pdf.PasswordRequiredException {
      isPdfEncrypted = true;
      _fail(Exception('This PDF statement is password-protected. Please enter the password.'), '');
    } on pdf.IncorrectPasswordException {
      isPdfEncrypted = true;
      _fail(Exception('Incorrect password. Please verify and try again.'), '');
    } catch (e) {
      _fail(e, 'An unexpected error occurred while loading PDF.');
    }
  }

  void clearPreview() {
    parsedPreview = [];
    notifyListeners();
  }

  Future<void> saveImportedTransactions(Set<int> selected) async {
    if (parsedPreview.isEmpty || selected.isEmpty) return;
    final batch = _db.batch();
    for (final i in selected) {
      final r = parsedPreview[i];
      batch.insert('transactions', Txn(title: r.title, amount: r.amount, type: r.type, category: r.category,
          date: r.date, isBankImported: true, rawText: r.rawLine).toMap());
    }
    await batch.commit(noResult: true);
    parsedPreview = [];
    onMessage?.call('Saved ${selected.length} transactions to your ledger!');
    await load();
  }
}

// Port of BankStatementParser.kt + GeminiParser.kt.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

class ParsedRecord {
  final int date; // epoch millis
  final String title;
  final double amount;
  final String type; // "INCOME" or "EXPENSE"
  final String category;
  final String rawLine;
  const ParsedRecord(this.date, this.title, this.amount, this.type, this.category, this.rawLine);
}

int _now() => DateTime.now().millisecondsSinceEpoch;
final _nonNumber = RegExp(r'[^\d.\-]');
double? _num(String s) => double.tryParse(s.replaceAll(_nonNumber, ''));

List<ParsedRecord> parseStatementText(String text) {
  final out = <ParsedRecord>[];
  for (final line in text.split('\n').map((l) => l.trim())) {
    if (line.isEmpty || _isHeaderLine(line)) continue;
    try {
      final r = _parseSingleLine(line);
      if (r != null) out.add(r);
    } catch (_) {
      // Skip lines that fail to parse
    }
  }
  return out;
}

bool _isHeaderLine(String line) {
  final l = line.toLowerCase();
  return (l.contains('date') && l.contains('description') && l.contains('amount')) ||
      l.startsWith('date,') ||
      l.startsWith('id,');
}

ParsedRecord? _parseSingleLine(String line) {
  for (final sep in [',', ';', '\t', '|']) {
    if (line.contains(sep)) {
      final fields = line.split(sep).map((f) => f.trim()).toList();
      if (fields.length >= 3) return _parseFields(fields, line);
    }
  }
  return _parseUnstructuredLine(line);
}

String _resolveType(bool isCredit, bool isDebit, String title) {
  if (isCredit && !isDebit) return 'INCOME';
  if (isDebit && !isCredit) return 'EXPENSE';
  final l = title.toLowerCase();
  return l.contains('refund') || l.contains('salary') ? 'INCOME' : 'EXPENSE';
}

ParsedRecord? _parseFields(List<String> fields, String rawLine) {
  double? amount;
  var isCredit = false, isDebit = false;
  var date = _now();

  for (final field in fields) {
    final c = field.toLowerCase();
    if (c == 'cr' || c == 'c' || c == 'deposit' || c.contains('credit')) {
      isCredit = true;
    } else if (c == 'dr' || c == 'd' || c == 'withdrawal' || c.contains('debit')) {
      isDebit = true;
    }
    if (amount == null) {
      final v = _num(field);
      if (v != null && v != 0.0) {
        if (v < 0) {
          isDebit = true;
          amount = v.abs();
        } else {
          if (field.contains('+')) isCredit = true;
          amount = v;
        }
      }
    }
  }
  if (amount == null) return null;

  final titleParts = <String>[];
  for (final field in fields) {
    final ts = _tryParseDate(field);
    if (ts != null) {
      date = ts;
    } else if (_num(field) == null && !_isTypeKeyword(field) && field.isNotEmpty) {
      titleParts.add(field);
    }
  }
  var title = titleParts.join(' ').trim();
  if (title.isEmpty) title = 'Transaction';

  return ParsedRecord(date, title, amount, _resolveType(isCredit, isDebit, title), categoryForTitle(title), rawLine);
}

ParsedRecord? _parseUnstructuredLine(String line) {
  final lower = line.toLowerCase();
  var isCredit = lower.contains('cr') || lower.contains('credit') || lower.contains('deposit') || lower.contains('+');
  var isDebit = lower.contains('dr') || lower.contains('debit') || lower.contains('withdrawal') || lower.contains('-');

  final tokens = line.split(RegExp(r'\s+'));
  double? amount;
  for (final token in tokens) {
    final v = _num(token);
    if (v != null && !_looksLikeDateToken(token) && v != 0.0) {
      if (v < 0) {
        isDebit = true;
        amount = v.abs();
      } else if (token.contains('+')) {
        isCredit = true;
        amount = v;
      } else if (v < 1900 || v > 2100) {
        // Avoid selecting a year as the amount
        amount = v;
      }
    }
  }
  amount ??= double.tryParse((RegExp(r'\d+\.\d+').firstMatch(line) ?? RegExp(r'\d+').firstMatch(line))?.group(0) ?? '');
  if (amount == null) return null;

  var date = _now();
  for (final token in tokens) {
    final ts = _tryParseDate(token);
    if (ts != null) {
      date = ts;
      break;
    }
  }

  final titleTokens = tokens.where((t) {
    final c = t.toLowerCase();
    final isDate = _tryParseDate(t) != null || _looksLikeDateToken(t);
    return _num(t) == null && !_isTypeKeyword(t) && !isDate && c != 'cr' && c != 'dr';
  });
  var title = titleTokens.join(' ').trim();
  if (title.isEmpty) title = 'Bank Transaction';

  return ParsedRecord(date, title, amount, _resolveType(isCredit, isDebit, title), categoryForTitle(title), line);
}

bool _isTypeKeyword(String t) =>
    const {'cr', 'dr', 'credit', 'debit', 'deposit', 'withdrawal'}.contains(t.toLowerCase());

bool _looksLikeDateToken(String t) =>
    t.contains('/') || t.contains('-') && int.tryParse(t.replaceAll('-', '')) != null;

final _dateFormats = [
  'yyyy-MM-dd', 'dd/MM/yyyy', 'MM/dd/yyyy', 'dd-MM-yyyy', 'MM-dd-yyyy',
  'yyyy/MM/dd', 'dd.MM.yyyy', 'dd MMM yyyy', 'dd MMMM yyyy',
].map((f) => DateFormat(f, 'en_US')).toList();

int? _tryParseDate(String text) {
  final cleaned = text.trim().replaceAll(RegExp(r'[^a-zA-Z0-9\s/.\-]'), '');
  for (final f in _dateFormats) {
    try {
      final d = f.parseStrict(cleaned);
      if (d.year >= 1990 && d.year <= 2100) return d.millisecondsSinceEpoch;
    } catch (_) {}
  }
  return null;
}

const _categoryKeywords = {
  'Food': ['starbucks', 'mcdonald', 'cafe', 'restaurant', 'burger', 'pizza', 'food', 'kfc', 'eats', 'coffee', 'bakery', 'dine'],
  'Transportation': ['uber', 'lyft', 'gas', 'fuel', 'shell', 'chevron', 'exxon', 'train', 'metro', 'subway', 'bus', 'transit', 'cab', 'parking', 'toll'],
  'Shopping': ['amazon', 'walmart', 'target', 'ebay', 'costco', 'grocery', 'groceries', 'mall', 'apparel', 'clothing', 'store', 'supermarket', 'shop', 'nike', 'adidas'],
  'Entertainment': ['netflix', 'spotify', 'disney', 'hulu', 'steam', 'nintendo', 'cinema', 'theater', 'movie', 'game', 'concert', 'ticket', 'playstation', 'xbox'],
  'Utilities': ['electric', 'water', 'power', 'gas bill', 'internet', 'comcast', 'verizon', 'at&t', 'mobile', 'phone', 'utility', 'bill', 'subscription'],
  'Salary': ['salary', 'wage', 'dividend', 'interest', 'paycheck', 'employer', 'bonus', 'payroll', 'payout'],
  'Housing': ['rent', 'mortgage', 'landlord', 'apartment', 'housing'],
  'Health': ['medical', 'health', 'doctor', 'pharmacy', 'hospital', 'clinic', 'dental', 'insurance'],
};

String categoryForTitle(String title) {
  final l = title.toLowerCase();
  for (final e in _categoryKeywords.entries) {
    if (e.value.any(l.contains)) return e.key;
  }
  return 'Other';
}

// --- Gemini (AI Smart Parse) ---

// Passed at build time: flutter build apk --dart-define=GEMINI_API_KEY=...
const geminiApiKey = String.fromEnvironment('GEMINI_API_KEY');
bool get isApiKeyConfigured => geminiApiKey.isNotEmpty && geminiApiKey != 'MY_GEMINI_API_KEY';

Future<List<ParsedRecord>> parseWithAI(String statementText) async {
  if (!isApiKeyConfigured) {
    throw Exception('Gemini API key is not configured. Build with --dart-define=GEMINI_API_KEY=<key>.');
  }
  final prompt = '''
You are an expert bank statement parser. Parse the following bank statement text and extract all transactions.
Identify whether each transaction is a credit (CR, deposit, refund, salary -> INCOME) or debit (DR, expense, withdrawal -> EXPENSE).

Input Text:
$statementText

Return a JSON object containing a 'transactions' array.
Format of each transaction object in JSON:
{
  "title": "Cleaned description or merchant name",
  "amount": 12.34,
  "type": "INCOME" or "EXPENSE",
  "category": "Food", "Transportation", "Shopping", "Entertainment", "Utilities", "Salary", "Housing", "Health", or "Other",
  "dateString": "YYYY-MM-DD"
}''';

  final res = await http
      .post(
        Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash:generateContent'),
        headers: {'Content-Type': 'application/json', 'x-goog-api-key': geminiApiKey},
        body: jsonEncode({
          'contents': [
            {'parts': [{'text': prompt}]}
          ],
          'generationConfig': {'responseMimeType': 'application/json', 'temperature': 0.1},
        }),
      )
      .timeout(const Duration(seconds: 60));
  if (res.statusCode != 200) throw Exception('Gemini API error (Status ${res.statusCode})');

  final text = jsonDecode(res.body)['candidates'][0]['content']['parts'][0]['text'] as String;
  return parseAIResponse(text);
}

List<ParsedRecord> parseAIResponse(String json) {
  final list = (jsonDecode(json)['transactions'] as List?) ?? const [];
  return list.map((tx) {
    final title = '${tx['title'] ?? 'AI Transaction'}';
    final date = DateTime.tryParse('${tx['dateString'] ?? ''}')?.millisecondsSinceEpoch ?? _now();
    return ParsedRecord(
      date,
      title,
      double.tryParse('${tx['amount']}') ?? 0.0,
      tx['type'] == 'INCOME' ? 'INCOME' : 'EXPENSE',
      '${tx['category'] ?? 'Other'}',
      'AI parsed: $title',
    );
  }).toList();
}

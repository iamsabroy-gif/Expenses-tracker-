// Port of MainActivity.kt + MainScreen.kt.
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'parser.dart';
import 'store.dart';

const incomeFg = Color(0xFF2E7D32), incomeBg = Color(0xFFE8F5E9);
const expenseFg = Color(0xFFC62828), expenseBg = Color(0xFFFFEBEE);

final _currency = NumberFormat.simpleCurrency(locale: 'en_US');
String formatCurrency(double v) => _currency.format(v);
String formatDate(int millis) => DateFormat('MMM dd, yyyy', 'en_US').format(DateTime.fromMillisecondsSinceEpoch(millis));

IconData categoryIcon(String c) => switch (c) {
      'Food' => Icons.fastfood,
      'Transportation' => Icons.directions_car,
      'Shopping' => Icons.local_mall,
      'Entertainment' => Icons.tv,
      'Utilities' => Icons.electric_bolt,
      'Salary' => Icons.work,
      'Housing' => Icons.home_work,
      'Health' => Icons.local_hospital,
      _ => Icons.question_mark,
    };

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = ExpenseStore(await openLedgerDb());
  await store.load();
  runApp(LedgerlyApp(store: store));
}

class LedgerlyApp extends StatelessWidget {
  const LedgerlyApp({super.key, required this.store});
  final ExpenseStore store;

  @override
  Widget build(BuildContext context) {
    final messenger = GlobalKey<ScaffoldMessengerState>();
    store.onMessage = (m) => messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
    const seed = Color(0xFF6650A4);
    return MaterialApp(
      title: 'Ledgerly',
      scaffoldMessengerKey: messenger,
      theme: ThemeData(colorSchemeSeed: seed),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      home: ListenableBuilder(listenable: store, builder: (_, _) => MainScreen(store: store)),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key, required this.store});
  final ExpenseStore store;

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int tab = 0;

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Wipe ledger?'),
        content: const Text('This deletes every transaction and cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Wipe')),
        ],
      ),
    );
    if (ok == true) widget.store.clearAllTransactions();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Icon(Icons.account_balance_wallet, color: cs.primary, size: 28),
          const SizedBox(width: 10),
          const Text('Ledgerly', style: TextStyle(fontWeight: FontWeight.bold)),
        ]),
        actions: [
          if (store.transactions.isNotEmpty)
            IconButton(
              key: const Key('clear_all_button'),
              tooltip: 'Wipe Ledger',
              icon: Icon(Icons.clear_all, color: cs.error),
              onPressed: _confirmClear,
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.compare_arrows), label: 'Overview'),
          NavigationDestination(icon: Icon(Icons.post_add), label: 'Add Entry'),
          NavigationDestination(icon: Icon(Icons.receipt), label: 'Import'),
        ],
      ),
      body: switch (tab) {
        0 => OverviewScreen(store: store),
        1 => ManualEntryScreen(onSave: (title, amount, type, category, date) {
            store.addManualTransaction(title, amount, type, category, date);
            setState(() => tab = 0);
          }),
        _ => ImportScreen(store: store),
      },
    );
  }
}

// ---------------- Overview ----------------

class OverviewScreen extends StatefulWidget {
  const OverviewScreen({super.key, required this.store});
  final ExpenseStore store;

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  String typeFilter = 'All';
  String categoryFilter = 'All';

  @override
  Widget build(BuildContext context) {
    final txns = widget.store.transactions;
    final theme = Theme.of(context), cs = theme.colorScheme;
    final income = txns.where((t) => t.isIncome).fold(0.0, (s, t) => s + t.amount);
    final expense = txns.where((t) => !t.isIncome).fold(0.0, (s, t) => s + t.amount);
    final net = income - expense;
    final filtered = txns.where((t) {
      final typeOk = switch (typeFilter) { 'Income' => t.isIncome, 'Expenses' => !t.isIncome, _ => true };
      return typeOk && (categoryFilter == 'All' || t.category == categoryFilter);
    }).toList();
    final categories = ['All', ...({for (final t in txns) t.category}.toList()..sort())];

    Widget summary(String label, double v, bool isIncome) => Expanded(
          child: Row(children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: isIncome ? incomeBg : expenseBg,
              child: Icon(isIncome ? Icons.arrow_upward : Icons.arrow_downward,
                  size: 20, color: isIncome ? incomeFg : expenseFg),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: theme.textTheme.bodySmall?.copyWith(color: cs.onPrimaryContainer.withValues(alpha: .7))),
              Text(formatCurrency(v),
                  style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.bold, color: isIncome ? incomeFg : expenseFg)),
            ]),
          ]),
        );

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          key: const Key('total_balance_card'),
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [cs.primaryContainer, Color.alphaBlend(cs.secondaryContainer.withValues(alpha: .4), cs.primaryContainer)],
            ),
          ),
          child: Column(children: [
            Text('NET POSITION',
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.bold, color: cs.onPrimaryContainer.withValues(alpha: .7))),
            const SizedBox(height: 4),
            FittedBox(
              child: Text(formatCurrency(net),
                  style: theme.textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.w800, color: net >= 0 ? cs.onPrimaryContainer : cs.error)),
            ),
            const SizedBox(height: 20),
            Row(children: [summary('Credits', income, true), summary('Debits', expense, false)]),
          ]),
        ),
        Text('Ledger History', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final f in ['All', 'Income', 'Expenses'])
            FilterChip(
              label: Text(f),
              selected: typeFilter == f,
              onSelected: (_) => setState(() => typeFilter = f),
            ),
        ]),
        if (categories.length > 2)
          SizedBox(
            height: 48,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final c in categories)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(c),
                    selected: categoryFilter == c,
                    onSelected: (_) => setState(() => categoryFilter = c),
                  ),
                ),
            ]),
          ),
        const SizedBox(height: 8),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(32),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      CircleAvatar(
                        radius: 36,
                        backgroundColor: cs.surfaceContainerHighest,
                        child: Icon(Icons.category, size: 36, color: cs.onSurfaceVariant.withValues(alpha: .6)),
                      ),
                      const SizedBox(height: 16),
                      Text('Your Ledger is Clean', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Text('Add manual entries or import your bank statement text in the tabs below.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                    ]),
                  ),
                )
              : ListView.separated(
                  key: const Key('transaction_list'),
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => TransactionItem(
                    key: ValueKey(filtered[i].id),
                    txn: filtered[i],
                    onDelete: () => widget.store.deleteTransaction(filtered[i]),
                  ),
                ),
        ),
      ]),
    );
  }
}

class TransactionItem extends StatelessWidget {
  const TransactionItem({super.key, required this.txn, required this.onDelete});
  final Txn txn;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), cs = theme.colorScheme;
    final fg = txn.isIncome ? incomeFg : expenseFg;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: txn.isIncome ? incomeBg : expenseBg,
            child: Icon(categoryIcon(txn.category), size: 22, color: fg, semanticLabel: txn.category),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(txn.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                ),
                if (txn.isBankImported) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(4)),
                    child: Text('Imported',
                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: cs.onTertiaryContainer)),
                  ),
                ],
              ]),
              const SizedBox(height: 2),
              Text('${txn.category}  •  ${formatDate(txn.date)}', style: muted),
            ]),
          ),
          Text('${txn.isIncome ? '+' : '-'}${formatCurrency(txn.amount)}',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: fg)),
          IconButton(
            tooltip: 'Delete',
            icon: Icon(Icons.delete, size: 20, color: cs.error.withValues(alpha: .7)),
            onPressed: onDelete,
          ),
        ]),
      ),
    );
  }
}

// ---------------- Manual entry ----------------

typedef SaveEntry = void Function(String title, double amount, String type, String category, int date);

class ManualEntryScreen extends StatefulWidget {
  const ManualEntryScreen({super.key, required this.onSave});
  final SaveEntry onSave;

  @override
  State<ManualEntryScreen> createState() => _ManualEntryScreenState();
}

class _ManualEntryScreenState extends State<ManualEntryScreen> {
  static const incomeCats = ['Salary', 'Refund', 'Other'];
  static const expenseCats = ['Food', 'Transportation', 'Shopping', 'Entertainment', 'Utilities', 'Housing', 'Health', 'Other'];
  static final _amountPattern = RegExp(r'^\d*\.?\d{0,2}$');

  final title = TextEditingController();
  final amount = TextEditingController();
  bool isIncome = false;
  String category = 'Food';
  DateTime date = DateTime.now();

  double get _amount => double.tryParse(amount.text) ?? 0;

  void _setIncome(bool v) => setState(() {
        isIncome = v;
        if (v && !incomeCats.contains(category)) category = 'Salary';
        if (!v && (category == 'Salary' || category == 'Refund')) category = 'Food';
      });

  @override
  void dispose() {
    title.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), cs = theme.colorScheme;
    final fg = isIncome ? incomeFg : expenseFg, bg = isIncome ? incomeBg : expenseBg;
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(12));

    Widget typeButton(bool income, String label, IconData icon) {
      final selected = isIncome == income;
      return Expanded(
        child: FilledButton.icon(
          onPressed: () => _setIncome(income),
          icon: Icon(icon, size: 18),
          label: FittedBox(child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold))),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            backgroundColor: selected ? (income ? incomeBg : expenseBg) : cs.surfaceContainerHighest,
            foregroundColor: selected ? (income ? incomeFg : expenseFg) : cs.onSurfaceVariant,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: ListView(children: [
            Text('Manual Ledger Entry', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Row(children: [
              typeButton(false, 'Debit (Expense)', Icons.arrow_downward),
              const SizedBox(width: 12),
              typeButton(true, 'Credit (Income)', Icons.arrow_upward),
            ]),
            const SizedBox(height: 20),
            TextField(
              key: const Key('manual_amount_input'),
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                TextInputFormatter.withFunction((old, nu) => _amountPattern.hasMatch(nu.text) ? nu : old),
              ],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: 'Amount', hintText: '0.00', prefixText: '\$ ', border: border),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('manual_title_input'),
              controller: title,
              decoration: InputDecoration(labelText: 'Description / Payee', hintText: 'e.g. Starbucks Coffee', border: border),
            ),
            const SizedBox(height: 16),
            Material(
              color: cs.surfaceContainerHighest.withValues(alpha: .5),
              borderRadius: BorderRadius.circular(12),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: Icon(Icons.calendar_today, color: cs.primary),
                title: Text('Transaction Date', style: theme.textTheme.bodySmall),
                subtitle: Text(formatDate(date.millisecondsSinceEpoch),
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
                onTap: () async {
                  final d = await showDatePicker(
                      context: context, initialDate: date, firstDate: DateTime(1990), lastDate: DateTime(2100));
                  if (d != null) setState(() => date = d);
                },
              ),
            ),
            const SizedBox(height: 20),
            Text('Select Category', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in isIncome ? incomeCats : expenseCats)
                FilterChip(
                  avatar: Icon(categoryIcon(c), size: 16, color: category == c ? fg : null),
                  label: Text(c),
                  showCheckmark: false,
                  selected: category == c,
                  selectedColor: bg,
                  labelStyle: category == c ? TextStyle(color: fg) : null,
                  onSelected: (_) => setState(() => category = c),
                ),
            ]),
          ]),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('add_transaction_button'),
          onPressed: _amount > 0
              ? () => widget.onSave(title.text, _amount, isIncome ? 'INCOME' : 'EXPENSE', category, date.millisecondsSinceEpoch)
              : null,
          icon: const Icon(Icons.add),
          label: const Text('Save Entry', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
      ]),
    );
  }
}

// ---------------- Import ----------------

class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key, required this.store});
  final ExpenseStore store;

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  final rawText = TextEditingController();
  final pdfPassword = TextEditingController();
  int mode = 0; // 0 = PDF, 1 = paste text
  Set<int> selected = {};
  List<ParsedRecord>? _lastPreview;

  @override
  void dispose() {
    rawText.dispose();
    pdfPassword.dispose();
    super.dispose();
  }

  Future<void> _pickPdf() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    if (files.isEmpty) return;
    widget.store.setPdfFile(await files.single.readAsBytes(), files.single.name);
  }

  String? get _password => pdfPassword.text.isEmpty ? null : pdfPassword.text;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    // Auto-select every row whenever a new preview arrives.
    if (!identical(_lastPreview, store.parsedPreview)) {
      _lastPreview = store.parsedPreview;
      selected = {for (var i = 0; i < store.parsedPreview.length; i++) i};
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: store.parsedPreview.isEmpty ? _input(context) : _preview(context),
    );
  }

  Widget _parseButtons(String busyText, void Function(bool useAI) onParse, String prefix) {
    final cs = Theme.of(context).colorScheme;
    if (widget.store.isParsing) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(children: [
          const CircularProgressIndicator(strokeWidth: 3),
          const SizedBox(height: 12),
          Text(busyText, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w500)),
        ]),
      );
    }
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    return Row(children: [
      Expanded(
        flex: 5,
        child: OutlinedButton.icon(
          key: Key('${prefix}offline_parse_button'),
          onPressed: () => onParse(false),
          icon: const Icon(Icons.input, size: 18),
          label: const Text('Offline Parse', style: TextStyle(fontWeight: FontWeight.bold)),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: shape),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        flex: 6,
        child: FilledButton.icon(
          key: Key('${prefix}ai_parse_button'),
          onPressed: () => onParse(true),
          icon: const Icon(Icons.auto_awesome, size: 18),
          label: const Text('AI Smart Parse', style: TextStyle(fontWeight: FontWeight.bold)),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: shape),
        ),
      ),
    ]);
  }

  Widget _input(BuildContext context) {
    final store = widget.store;
    final theme = Theme.of(context), cs = theme.colorScheme;
    final h = theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SegmentedButton<int>(
        segments: const [
          ButtonSegment(value: 0, label: Text('Upload PDF Statement')),
          ButtonSegment(value: 1, label: Text('Paste Text Statement')),
        ],
        selected: {mode},
        showSelectedIcon: false,
        onSelectionChanged: (s) => setState(() => mode = s.first),
      ),
      const SizedBox(height: 16),
      if (mode == 0) ...[
        Text('Parse Statement PDF', style: h),
        const SizedBox(height: 6),
        Text('Upload bank statement PDF. Password-protected PDFs are supported; the system will detect and prompt for a password if required.',
            style: muted),
        const SizedBox(height: 24),
        if (store.pdfBytes == null)
          Expanded(
            child: Card(
              color: cs.surfaceContainerHighest.withValues(alpha: .3),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _pickPdf,
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    CircleAvatar(
                      radius: 32,
                      backgroundColor: cs.primaryContainer,
                      child: Icon(Icons.attach_file, size: 32, color: cs.primary, semanticLabel: 'Attach PDF'),
                    ),
                    const SizedBox(height: 16),
                    Text('Choose Statement PDF', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text('Supports encrypted e-statements from Chase, Wells Fargo, etc.',
                        textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  ]),
                ),
              ),
            ),
          )
        else ...[
          Card(
            color: cs.surfaceContainerHighest.withValues(alpha: .4),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              leading: Icon(Icons.attach_file, color: cs.primary),
              title: Text(store.pdfFileName ?? 'selected_statement.pdf',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(store.isPdfEncrypted ? 'Password protected' : 'Ready to parse',
                  style: TextStyle(color: store.isPdfEncrypted ? cs.error : cs.onSurfaceVariant)),
              trailing: IconButton(
                tooltip: 'Remove file',
                icon: Icon(Icons.delete, color: cs.error),
                onPressed: () {
                  pdfPassword.clear();
                  store.setPdfFile(null, null);
                },
              ),
            ),
          ),
          const SizedBox(height: 24),
          if (store.isPdfEncrypted)
            TextField(
              key: const Key('pdf_password_input'),
              controller: pdfPassword,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'PDF Password',
                hintText: 'Enter password to unlock',
                prefixIcon: Icon(Icons.lock, color: cs.primary),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          const Spacer(),
          _parseButtons('Extracting text from PDF and parsing ledger...',
              (ai) => store.parsePdfStatement(_password, ai), 'pdf_'),
        ],
      ] else ...[
        Text('Paste Text Statement', style: h),
        const SizedBox(height: 6),
        Text('Paste standard CSV format or arbitrary unstructured transaction paragraphs from your bank application statement. Debit (DR) is logged as expense, Credit (CR) as income.',
            style: muted),
        const SizedBox(height: 16),
        Expanded(
          child: TextField(
            key: const Key('import_text_input'),
            controller: rawText,
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            decoration: InputDecoration(
              labelText: 'Statement Content',
              alignLabelWithHint: true,
              hintText: 'Example:\n2026-06-25, Starbucks, 12.50, DR\n2026-06-26, Refund, 45.00, CR\nSalary payment received: +2500.00',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _parseButtons('Analyzing statement and building ledger preview...',
            (ai) => store.parseBankStatement(rawText.text, ai), ''),
      ],
      if (!isApiKeyConfigured) ...[
        const SizedBox(height: 8),
        Card(
          color: cs.errorContainer.withValues(alpha: .3),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Icon(Icons.info, size: 20, color: cs.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    'AI Smart Parse requires building with --dart-define=GEMINI_API_KEY=<key>. Regular offline parsing is fully active locally.',
                    style: theme.textTheme.bodySmall?.copyWith(color: cs.onErrorContainer)),
              ),
            ]),
          ),
        ),
      ],
    ]);
  }

  Widget _preview(BuildContext context) {
    final store = widget.store;
    final theme = Theme.of(context), cs = theme.colorScheme;
    final preview = store.parsedPreview;
    void toggle(int i) => setState(() => selected.contains(i) ? selected.remove(i) : selected.add(i));

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Extraction Preview', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            Text('${selected.length} of ${preview.length} selected',
                style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          ]),
        ),
        OutlinedButton(onPressed: store.clearPreview, child: const Text('Discard All')),
      ]),
      const SizedBox(height: 12),
      Expanded(
        child: ListView.separated(
          padding: const EdgeInsets.only(bottom: 16),
          itemCount: preview.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, i) {
            final r = preview[i], checked = selected.contains(i), income = r.type == 'INCOME';
            return Card(
              margin: EdgeInsets.zero,
              color: checked ? cs.surface : cs.surfaceContainerHighest.withValues(alpha: .4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: checked ? BorderSide(color: cs.primary, width: 2) : BorderSide.none,
              ),
              clipBehavior: Clip.antiAlias,
              child: CheckboxListTile(
                value: checked,
                onChanged: (_) => toggle(i),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${r.category}  •  ${formatDate(r.date)}'),
                secondary: Text('${income ? '+' : '-'}${formatCurrency(r.amount)}',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: income ? incomeFg : expenseFg)),
              ),
            );
          },
        ),
      ),
      FilledButton(
        key: const Key('save_imported_button'),
        onPressed: selected.isEmpty ? null : () => store.saveImportedTransactions({...selected}),
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: const Text('Post selected entries to ledger', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      ),
    ]);
  }
}

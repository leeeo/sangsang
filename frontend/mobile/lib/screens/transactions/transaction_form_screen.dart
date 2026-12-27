import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../data/backup_format.dart';
import '../../data/ledger_date.dart';
import '../../data/local_store.dart';
import '../../data/visible_text.dart';
import '../../models/transaction.dart';
import '../../providers/category_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../widgets/app_shell.dart';
import '../../widgets/form_exit_guard.dart';
import '../../widgets/delayed_spinner.dart';
import '../../widgets/record_direction_chip.dart';

typedef _FormValues = (
  String,
  String,
  String,
  bool,
  String,
  String?,
  String?,
  int,
  int,
  int,
);

class TransactionFormScreen extends StatefulWidget {
  final String? initialCounterpartyName;
  final String initialType;
  final Transaction? record;

  const TransactionFormScreen({
    super.key,
    this.initialCounterpartyName,
    this.initialType = 'expense',
    this.record,
  }) : assert(initialType == 'expense' || initialType == 'income');

  static Future<void> edit(
    BuildContext context,
    Transaction record,
    Future<void> Function() onSaved,
  ) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => TransactionFormScreen(record: record)),
    );
    if (saved == true && context.mounted) await onSaved();
  }

  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen> {
  var _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _counterpartyCtrl = TextEditingController();
  final _memoCtrl = TextEditingController();
  late String _type;
  String? _categoryId;
  String? _eventType;
  String? _saveError;
  bool _categoryError = false;
  bool _nameUnknown = false;
  final DateTime _initialDate = DateTime.now();
  late DateTime _date;
  bool _datePicked = false;
  bool _isSubmitting = false;
  bool _saved = false;

  late _FormValues _initialValues;
  late Transaction? _original;
  bool _conflict = false;
  bool get _hasChanges => !_saved && _values != _initialValues;
  bool get _editing => widget.record != null;

  _FormValues get _values => (
    _amountCtrl.text,
    _memoCtrl.text,
    _counterpartyCtrl.text,
    _nameUnknown,
    _type,
    _categoryId,
    _eventType,
    _date.year,
    _date.month,
    _date.day,
  );

  static const _eventTypes = transactionEvents;

  @override
  void initState() {
    super.initState();
    _fill(widget.record);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadCategories();
    });
  }

  void _fill(Transaction? record) {
    _original = record;
    _type = record?.type ?? widget.initialType;
    _date = record?.transactionDate ?? _initialDate;
    _datePicked = false;
    _counterpartyCtrl.text =
        record?.counterpartyName ?? widget.initialCounterpartyName ?? '';
    _nameUnknown =
        record != null && visibleText(_counterpartyCtrl.text).isEmpty;
    _categoryId = record?.categoryId;
    _eventType = record?.eventType == '' ? null : record?.eventType;
    _memoCtrl.text = record?.memo ?? '';
    if (record != null) {
      _amountCtrl.text = NumberFormat('#,###.##').format(record.amount);
    }
    _initialValues = _values;
  }

  Future<void> _loadLatest() async {
    final record = _original;
    if (record == null || _isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      final latest = await context.read<TransactionProvider>().readTransaction(
        record.id,
      );
      if (!mounted) return;
      if (latest == null) {
        setState(
          () => _saveError = '다른 곳에서 기록을 지웠어요. 불러올 기록이 없어요. 입력한 내용은 그대로예요.',
        );
      } else {
        final load = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('최신 기록을 불러올까요?'),
            content: const Text('지금 입력한 내용 대신 현재 장부의 내용이 표시돼요.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('불러오기'),
              ),
            ],
          ),
        );
        if (mounted && load == true) {
          setState(() {
            _fill(latest);
            _formKey = GlobalKey<FormState>();
            _conflict = false;
            _saveError = null;
          });
          await _loadCategories();
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _saveError = '최신 기록을 불러오지 못했어요. 입력한 내용은 그대로예요.');
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _loadCategories() async {
    setState(() => _categoryError = false);
    try {
      await context.read<CategoryProvider>().fetchCategories();
    } catch (_) {
      if (mounted) setState(() => _categoryError = true);
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _counterpartyCtrl.dispose();
    _memoCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final first = DateTime(2020);
    final last = DateTime(2100, 12, 31);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _date.isBefore(first) ? _date : first,
      lastDate: _date.isAfter(last) ? _date : last,
      locale: const Locale('ko', 'KR'),
    );
    if (mounted && picked != null) {
      setState(() {
        _date = picked;
        _datePicked = true;
      });
    }
  }

  String? _validatePerson(String? value) {
    if (_nameUnknown) return null;
    if (value?.contains('\u0000') == true) return '이름에 읽을 수 없는 문자가 있어요.';
    final length = visibleText(value ?? '').length;
    if (length == 0) return '이름을 입력하거나 ‘이름을 몰라요’를 선택해 주세요.';
    return length > 100 ? '이름은 100자 이내로 입력해 주세요.' : null;
  }

  String? _validateMemo(String? value) {
    final text = value ?? '';
    if (text == _initialValues.$2) return null;
    if (text.contains('\u0000')) return '메모에 읽을 수 없는 문자가 있어요.';
    if (text.length > BackupFormat.maxTextLength) {
      return '메모는 16,384자 이내로 입력해 주세요.';
    }
    return null;
  }

  String? _validateAmount(String? value) {
    final text = value?.trim() ?? '';
    // A legacy fractional amount can stay as-is when editing other fields.
    final original = _original;
    if (original != null && text == _initialValues.$1) return null;
    if (text.isEmpty) return '금액을 입력해 주세요.';
    if (!RegExp(r'^(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)$').hasMatch(text)) {
      return '원 단위 숫자로 입력해 주세요.';
    }
    final amount = double.tryParse(text.replaceAll(',', ''));
    if (amount == null || !amount.isFinite || amount > 999999999999) {
      return '999,999,999,999원 이하로 입력해 주세요.';
    }
    if (amount <= 0) return '1원 이상 입력해 주세요.';
    return null;
  }

  String get _amountHelp {
    if (_validateAmount(_amountCtrl.text) != null) {
      return '원 단위로 입력하거나 아래 금액을 선택하세요.';
    }
    final amount = double.parse(_amountCtrl.text.trim().replaceAll(',', ''));
    final won = NumberFormat('#,###.##').format(amount);
    return amount % 10000 == 0
        ? '${NumberFormat('#,###').format(amount ~/ 10000)}만 원 · $won원'
        : '$won원';
  }

  Future<void> _submit() async {
    if (_isSubmitting || _conflict) return;
    final invalid = _formKey.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      // The first missing field can be scrolled out of view above the button.
      await Scrollable.ensureVisible(invalid.first.context, alignment: 0.1);
      return;
    }
    setState(() {
      _isSubmitting = true;
      _saveError = null;
    });
    var saved = false;
    RecordEditConflict? conflict;
    try {
      final provider = context.read<TransactionProvider>();
      final record = _original;
      final amount =
          record != null && _amountCtrl.text.trim() == _initialValues.$1
          ? record.amount
          : double.parse(_amountCtrl.text.trim().replaceAll(',', ''));
      final originalDay = record?.transactionDate;
      final sameDay = originalDay != null &&
          (_date.year, _date.month, _date.day) ==
              (originalDay.year, originalDay.month, originalDay.day);
      final storedDate = record?.storedTransactionDate;
      final keepStoredDate = sameDay && storedDate != null &&
          (!_datePicked || hasValidLedgerDay(storedDate));
      final date = keepStoredDate ? storedDate : DateFormat('yyyy-MM-dd').format(_date);
      final name = _counterpartyCtrl.text.trim();
      final memo = _memoCtrl.text.trim();
      saved = record == null
          ? await provider.createTransaction(
              categoryId: _categoryId!,
              amount: amount,
              type: _type,
              transactionDate: date,
              counterpartyName: name,
              memo: memo,
              eventType: _eventType,
            )
          : await provider.updateTransaction(
              record.id,
              expected: record,
              categoryId: _categoryId!,
              amount: amount,
              type: _type,
              transactionDate: date,
              counterpartyName: name,
              memo: memo,
              eventType: _eventType,
            );
    } on RecordEditConflict catch (error) {
      conflict = error;
    } catch (_) {
      saved = false;
    }
    if (!mounted) return;
    setState(() {
      _isSubmitting = false;
      _saved = saved;
      if (conflict != null) {
        _conflict = true;
        _saveError = conflict.deleted
            ? '다른 곳에서 기록을 지웠어요. 입력한 내용은 그대로예요.'
            : '다른 곳에서 기록을 수정했어요. 입력한 내용은 그대로예요.';
      } else if (!saved) {
        _saveError = '기록을 저장하지 못했어요. 입력한 내용은 그대로 있으니 다시 저장해 주세요.';
      }
    });
    if (saved) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, true);
      messenger.showSnackBar(
        SnackBar(content: Text(_editing ? '기록을 수정했어요.' : '마음을 기록했어요.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.watch<CategoryProvider>();
    final categories = _type == 'expense'
        ? provider.expenseCategories
        : provider.incomeCategories;
    return FormExitGuard(
      hasChanges: _hasChanges,
      saving: _isSubmitting,
      child: Scaffold(
        appBar: AppBar(title: Text(_editing ? '기록 수정' : '경조사비 기록')),
        body: Column(
          children: [
            Expanded(
              child: SafeArea(
                bottom: false,
                child: PageBody(
                  maxWidth: 640,
                  child: Form(
                    key: _formKey,
                    onChanged: () => setState(() {}),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              for (final direction in const [
                                'expense',
                                'income',
                              ])
                                RecordDirectionChip(
                                  key: ValueKey('record-direction-$direction'),
                                  type: direction,
                                  selected: _type == direction,
                                  onSelected: _isSubmitting
                                      ? null
                                      : (selected) {
                                          if (selected && direction != _type) {
                                            setState(() {
                                              _type = direction;
                                              _categoryId = null;
                                            });
                                          }
                                        },
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          // Rebuilt on toggle, so an old error does not stay on a switched-off field.
                          KeyedSubtree(
                            key: ValueKey('person-unknown-$_nameUnknown'),
                            child: TextFormField(
                              key: const ValueKey('record-person'),
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              controller: _counterpartyCtrl,
                              enabled: !_isSubmitting && !_nameUnknown,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: _type == 'expense'
                                    ? '누구에게 보냈나요?'
                                    : '누구에게 받았나요?',
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.always,
                                hintText: '예: 김민수 (직장)',
                                errorMaxLines: 3,
                              ),
                              validator: _validatePerson,
                            ),
                          ),
                          CheckboxListTile(
                            key: const ValueKey('record-person-unknown'),
                            contentPadding: EdgeInsets.zero,
                            horizontalTitleGap: 4,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text('이름을 몰라요'),
                            value: _nameUnknown,
                            onChanged: _isSubmitting
                                ? null
                                : (value) => setState(() {
                                    _nameUnknown = value ?? false;
                                    if (_nameUnknown) _counterpartyCtrl.clear();
                                  }),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            key: const ValueKey('record-amount'),
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                            controller: _amountCtrl,
                            enabled: !_isSubmitting,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: '금액',
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.always,
                              hintText: '예: 50,000',
                              suffixText: '원',
                              helperText: _amountHelp,
                              helperMaxLines: 2,
                              errorMaxLines: 3,
                            ),
                            validator: _validateAmount,
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final amount in const [
                                30000,
                                50000,
                                100000,
                                200000,
                              ])
                                OutlinedButton(
                                  key: ValueKey('record-quick-$amount'),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    minimumSize: const Size(64, 48),
                                  ),
                                  onPressed: _isSubmitting
                                      ? null
                                      : () {
                                          final text = NumberFormat(
                                            '#,###',
                                          ).format(amount);
                                          setState(() {
                                            _amountCtrl.value =
                                                TextEditingValue(
                                                  text: text,
                                                  selection:
                                                      TextSelection.collapsed(
                                                        offset: text.length,
                                                      ),
                                                );
                                          });
                                        },
                                  child: Text('${amount ~/ 10000}만 원'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          KeyedSubtree(
                            key: ValueKey('category-direction-$_type'),
                            child: DropdownButtonFormField<String>(
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              key: const ValueKey('record-category'),
                              initialValue: _categoryId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: '장부 분류 (필수)',
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.always,
                                errorMaxLines: 3,
                              ),
                              hint: const Text('분류 선택'),
                              items: categories
                                  .map(
                                    (category) => DropdownMenuItem(
                                      value: category.id,
                                      child: Text(
                                        category.displayName,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .followedBy([
                                    if (_categoryId != null &&
                                        !categories.any(
                                          (c) => c.id == _categoryId,
                                        ))
                                      DropdownMenuItem(
                                        value: _categoryId,
                                        child: Text(
                                          provider.nameById(_categoryId!),
                                        ),
                                      ),
                                  ])
                                  .toList(),
                              onChanged: _isSubmitting || provider.isLoading
                                  ? null
                                  : (value) =>
                                        setState(() => _categoryId = value),
                              validator: (value) =>
                                  value == null ? '장부 분류를 선택해 주세요.' : null,
                            ),
                          ),
                          if (provider.isLoading) ...[
                            const SizedBox(height: 8),
                            const LinearProgressIndicator(),
                          ] else if (_categoryError || categories.isEmpty) ...[
                            const SizedBox(height: 8),
                            const Text('분류를 불러오지 못했어요. 다시 불러온 뒤 선택해 주세요.'),
                            TextButton.icon(
                              onPressed: _loadCategories,
                              icon: const Icon(Icons.refresh),
                              label: const Text('분류 다시 불러오기'),
                            ),
                          ],
                          const SizedBox(height: 16),
                          OutlinedButton.icon(
                            key: const ValueKey('record-date'),
                            onPressed: _isSubmitting ? null : _pickDate,
                            icon: const Icon(Icons.calendar_today_outlined),
                            label: Text(
                              '날짜  ${DateFormat('yyyy년 M월 d일').format(_date)}',
                            ),
                          ),
                          const SizedBox(height: 32),
                          Text(
                            '기억하고 싶은 이야기',
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          const Text('장부 분류와 별개로, 구체적인 행사나 메모를 남길 수 있어요.'),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<String>(
                            key: const ValueKey('record-event'),
                            initialValue: _eventType ?? '',
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: '행사 종류 (선택)',
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.always,
                            ),
                            items: _eventTypes.entries
                                .map(
                                  (event) => DropdownMenuItem(
                                    value: event.key,
                                    child: Text(event.value),
                                  ),
                                )
                                .followedBy([
                                  if (_eventType != null &&
                                      !_eventTypes.containsKey(_eventType))
                                    DropdownMenuItem(
                                      value: _eventType,
                                      child: Text(_eventType!),
                                    ),
                                ])
                                .toList(),
                            onChanged: _isSubmitting
                                ? null
                                : (value) {
                                    setState(
                                      () => _eventType =
                                          value == null || value.isEmpty
                                          ? null
                                          : value,
                                    );
                                  },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const ValueKey('record-memo'),
                            controller: _memoCtrl,
                            validator: _validateMemo,
                            enabled: !_isSubmitting,
                            minLines: 2,
                            maxLines: 4,
                            decoration: const InputDecoration(
                              labelText: '기억할 내용 (선택)',
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.always,
                              hintText: '예: 오랜만에 만나 반가웠던 날',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: PageBody(
                maxWidth: 640,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_saveError != null) ...[
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _saveError!,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (_conflict)
                        TextButton(
                          onPressed: _isSubmitting ? null : _loadLatest,
                          child: const Text('최신 기록 불러오기'),
                        ),
                      FilledButton.icon(
                        key: const ValueKey('record-save'),
                        onPressed: _isSubmitting || _conflict ? null : _submit,
                        icon: _isSubmitting
                            ? const DelayedSpinner()
                            : const Icon(Icons.check),
                        label: Text(
                          _isSubmitting
                              ? '저장하는 중'
                              : _editing
                              ? '수정 내용 저장'
                              : _type == 'expense'
                              ? '보낸 경조사비 저장'
                              : '받은 경조사비 저장',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

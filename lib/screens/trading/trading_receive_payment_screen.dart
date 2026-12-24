import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app_theme.dart';
import '../../models/sale_model.dart';
import '../../services/firestore_service.dart';
import '../../services/sales_service.dart';

/// One Trading balance money can be received against: a delivered sale, or
/// an open booking (where it becomes extra advance).
class TradingDue {
  const TradingDue({required this.sale, required this.label});

  final Sale sale;
  final String label;
}

/// Receive Payment for Trading. Same layout as the Palai screen, but
/// nothing here touches a Palai balance.
class TradingReceivePaymentScreen extends StatefulWidget {
  const TradingReceivePaymentScreen({
    super.key,
    required this.farmId,
    required this.customerName,
    required this.dues,
  }) : assert(dues.length > 0);

  final String farmId;
  final String customerName;
  final List<TradingDue> dues;

  @override
  State<TradingReceivePaymentScreen> createState() =>
      _TradingReceivePaymentScreenState();
}

class _TradingReceivePaymentScreenState
    extends State<TradingReceivePaymentScreen> {
  static final NumberFormat _money = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  static const List<String> _methods = [
    'Cash',
    'UPI',
    'Bank Transfer',
    'Cheque',
    'Other',
  ];

  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  late TradingDue _due = widget.dues.first;
  String _method = 'Cash';
  bool _saving = false;

  double get _amount => double.tryParse(_amountController.text.trim()) ?? 0;

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _save() async {
    final sale = _due.sale;

    if (_amount <= 0) {
      _message('Enter an amount greater than ₹0.');
      return;
    }
    if (_saving) return;
    setState(() => _saving = true);

    try {
      if (sale.isDelivered) {
        await SalesService.instance.receiveBalancePayment(
          farmId: widget.farmId,
          saleId: sale.id,
          amount: _amount,
          paymentMethod: _method,
          note: _noteController.text.trim(),
        );
      } else {
        await SalesService.instance.receiveBookingAdvance(
          farmId: widget.farmId,
          saleId: sale.id,
          amount: _amount,
          paymentMethod: _method,
          note: _noteController.text.trim(),
        );
      }

      if (!mounted) return;
      _message('Payment saved in Trading.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _message(FirestoreService.instance.describeError(e));
    }
  }

  Future<void> _pickDue() async {
    final picked = await showModalBottomSheet<TradingDue>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final d in widget.dues)
              ListTile(
                title: Text(d.label, style: AppTheme.heading(size: 14)),
                subtitle: Text('Due ${_money.format(d.sale.billBalanceDue)}'),
                onTap: () => Navigator.of(sheetContext).pop(d),
              ),
          ],
        ),
      ),
    );

    if (picked != null && mounted) setState(() => _due = picked);
  }

  Widget _surface({required Widget child, VoidCallback? onTap}) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(14), child: child),
      ),
    );
  }

  Widget _row(String label, double value, {bool total = false}) {
    final style = total
        ? AppTheme.heading(size: 15)
        : AppTheme.body(size: 13, color: AppColors.textDark);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(_money.format(value), style: style),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sale = _due.sale;
    final due = sale.billBalanceDue;
    final after = due > _amount ? due - _amount : 0.0;
    final several = widget.dues.length > 1;

    return Scaffold(
      backgroundColor: AppColors.paleGreen,
      appBar: AppBar(
        backgroundColor: AppColors.paleGreen,
        elevation: 0,
        foregroundColor: AppColors.textDark,
        title: Text('Receive Payment', style: AppTheme.heading(size: 17)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _surface(
            onTap: several && !_saving ? _pickDue : null,
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: AppColors.lightGreen,
                  child: const Icon(Icons.person, color: AppColors.darkGreen),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.customerName,
                          style: AppTheme.heading(size: 15)),
                      Text('${_due.label}   Due ${_money.format(due)}',
                          style: AppTheme.body(size: 12)),
                    ],
                  ),
                ),
                if (several)
                  const Icon(Icons.unfold_more_rounded,
                      color: AppColors.textGrey),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Amount received', style: AppTheme.body(size: 12)),
                TextField(
                  controller: _amountController,
                  enabled: !_saving,
                  keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                        RegExp(r'^\d*\.?\d{0,2}')),
                  ],
                  onChanged: (_) => setState(() {}),
                  style: AppTheme.heading(size: 34),
                  decoration: const InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    prefixText: '₹ ',
                    hintText: '0',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                  ),
                ),
                ActionChip(
                  label: Text('Full due ${_money.format(due)}'),
                  backgroundColor: AppColors.lightGreen,
                  side: BorderSide.none,
                  onPressed: _saving
                      ? null
                      : () => setState(() => _amountController.text =
                      due.toStringAsFixed(2).replaceAll('.00', '')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final m in _methods)
                ChoiceChip(
                  label: Text(m),
                  selected: _method == m,
                  showCheckmark: false,
                  side: BorderSide.none,
                  backgroundColor: Colors.white,
                  selectedColor: AppColors.darkGreen,
                  labelStyle: AppTheme.body(
                    size: 13,
                    color: _method == m ? Colors.white : AppColors.textDark,
                  ),
                  onSelected:
                  _saving ? null : (_) => setState(() => _method = m),
                ),
            ],
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _noteController,
            enabled: !_saving,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Note (optional)',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 18),
          _surface(
            child: Column(
              children: [
                _row('Due before', due),
                _row('Amount received', _amount),
                _row('Due after', after, total: true),
                if (!sale.isDelivered) ...[
                  const Divider(height: 22),
                  _row('Advance before', sale.billInitialPayment),
                  _row('Advance after', sale.billInitialPayment + _amount,
                      total: true),
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 54,
            child: ElevatedButton(
              onPressed: _saving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.darkGreen,
                foregroundColor: Colors.white,
              ),
              child: Text(
                _saving
                    ? 'Saving…'
                    : _amount > 0
                    ? 'Record ${_money.format(_amount)}'
                    : 'Record Payment',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
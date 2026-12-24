import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app_theme.dart';
import '../../models/palai_models.dart';
import '../../services/firestore_service.dart';
import '../../widgets/farm_not_linked_state.dart';

class ReceivePaymentScreen extends StatefulWidget {
  /// When opened after picking a customer from the "Select Customer"
  /// sheet (Home quick action, Palai quick action, customer profile,
  /// etc.), this pre-fills the customer field so the person doesn't have
  /// to pick the same customer again. The dropdown stays editable, so
  /// they can still change it before submitting.
  final PalaiCustomer? presetCustomer;

  const ReceivePaymentScreen({super.key, this.presetCustomer});

  @override
  State<ReceivePaymentScreen> createState() => _ReceivePaymentScreenState();
}

class _ReceivePaymentScreenState extends State<ReceivePaymentScreen> {
  String? _farmId;
  bool _loadingFarm = true;

  PalaiCustomer? _selectedCustomer;

  final TextEditingController _amountController = TextEditingController();

  final TextEditingController _noteController = TextEditingController();

  String _paymentMethod = 'Cash';

  bool _saving = false;

  @override
  void initState() {
    super.initState();

    _selectedCustomer = widget.presetCustomer;
    _loadFarm();
  }

  Future<void> _loadFarm() async {
    final farmId = await FirestoreService.instance.currentFarmId();

    if (!mounted) return;

    setState(() {
      _farmId = farmId;
      _loadingFarm = false;
    });
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();

    super.dispose();
  }

  double get _amount {
    return double.tryParse(_amountController.text.trim()) ?? 0;
  }

  double get _pendingBefore {
    return _selectedCustomer?.pendingAmount ?? 0;
  }

  double get _advanceBefore {
    return _selectedCustomer?.advanceAmount ?? 0;
  }

  double get _amountAppliedToPending {
    return _amount.clamp(0, _pendingBefore).toDouble();
  }

  double get _amountAfterPending {
    return (_amount - _amountAppliedToPending)
        .clamp(0, double.infinity)
        .toDouble();
  }

  double get _advanceAdded {
    return _amountAfterPending.clamp(0, double.infinity).toDouble();
  }

  double get _pendingAfter {
    return (_pendingBefore - _amount).clamp(0, double.infinity).toDouble();
  }

  double get _advanceAfter {
    return _advanceBefore + _advanceAdded;
  }

  bool get _isAdvance {
    return _advanceAdded > 0;
  }

  Future<void> _receivePayment() async {
    if (_selectedCustomer == null) {
      _showError('Please select a customer.');
      return;
    }

    if (_amount <= 0) {
      _showError('Enter an amount greater than ₹0.');
      return;
    }

    if (_farmId == null) {
      _showError('Farm information is not available.');
      return;
    }

    if (_saving) return;

    setState(() {
      _saving = true;
    });

    try {
      final result = await FirestoreService.instance.receivePalaiPayment(
        farmId: _farmId!,
        customerId: _selectedCustomer!.id,
        paidAmount: _amount,
        paymentMethod: _paymentMethod,
        note: _noteController.text.trim(),
      );

      if (!mounted) return;

      setState(() {
        _saving = false;
      });

      await _showSuccessDialog(result);

      if (!mounted) return;

      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _saving = false;
      });

      final message = FirestoreService.instance.describeError(e);

      _showError(message);
    }
  }

  Future<void> _showSuccessDialog(StandalonePaymentResult result) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Text('Payment Recorded'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.check_circle,
                size: 54,
                color: AppColors.primaryGreen,
              ),

              const SizedBox(height: 14),

              Text(
                'Payment ${result.paymentNumber}',
                style: AppTheme.heading(size: 15),
              ),

              const SizedBox(height: 16),

              _dialogRow('Amount Received', result.amountReceived),

              _dialogRow('Applied to Pending', result.amountAppliedToPending),

              _dialogRow('Pending After', result.pendingAfter),

              if (result.advanceAdded > 0) ...[
                const Divider(),

                _dialogRow('Advance Added', result.advanceAdded),

                _dialogRow('Total Advance', result.advanceAfter),
              ],

              const SizedBox(height: 8),

              Text(
                'Payment Method: ${result.paymentMethod}',
                style: AppTheme.body(size: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: const Text('Done'),
            ),
          ],
        );
      },
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.error),
    );
  }

  Widget _buildNotLinkedState() {
    return FarmNotLinkedState(
      buttonColor: AppColors.primaryGreen,
      onRetry: () {
        setState(() => _loadingFarm = true);
        _loadFarm();
      },
    );
  }

  static final NumberFormat _money = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  static const Map<String, IconData> _methods = {
    'Cash': Icons.payments_outlined,
    'UPI': Icons.qr_code_2_rounded,
    'Bank Transfer': Icons.account_balance_outlined,
    'Cheque': Icons.receipt_long_outlined,
    'Other': Icons.more_horiz_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paleGreen,
      appBar: AppBar(
        backgroundColor: AppColors.paleGreen,
        elevation: 0,
        foregroundColor: AppColors.textDark,
        title: Text('Receive Payment', style: AppTheme.heading(size: 17)),
      ),
      body: _loadingFarm
          ? const Center(
        child: CircularProgressIndicator(color: AppColors.primaryGreen),
      )
          : _farmId == null
          ? _buildNotLinkedState()
          : StreamBuilder<List<PalaiCustomer>>(
        stream: FirestoreService.instance.customersStream(_farmId!),
        builder: (context, snapshot) {
          final customers = snapshot.data ?? <PalaiCustomer>[];

          // Always work from the customer's live balances.
          for (final c in customers) {
            if (c.id == _selectedCustomer?.id) _selectedCustomer = c;
          }

          return Column(
            children: [
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                  ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    _customerCard(customers),
                    const SizedBox(height: 14),
                    _amountCard(),
                    const SizedBox(height: 18),
                    _methodPicker(),
                    const SizedBox(height: 18),
                    _noteField(),
                    if (_selectedCustomer != null) ...[
                      const SizedBox(height: 18),
                      _summary(),
                    ],
                  ],
                ),
              ),
              _submitBar(),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------- customer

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

  Widget _avatar(PalaiCustomer? customer) {
    final name = customer?.name.trim() ?? '';

    return CircleAvatar(
      radius: 22,
      backgroundColor: AppColors.lightGreen,
      child: name.isEmpty
          ? const Icon(Icons.person_add_alt_1, color: AppColors.darkGreen)
          : Text(
        name.characters.first.toUpperCase(),
        style: AppTheme.heading(size: 17, color: AppColors.darkGreen),
      ),
    );
  }

  Widget _balanceText(PalaiCustomer c) {
    return Text.rich(
      TextSpan(
        style: AppTheme.body(size: 12),
        children: [
          TextSpan(
            text: c.pendingAmount > 0
                ? 'Pending ${_money.format(c.pendingAmount)}'
                : 'Nothing pending',
            style: TextStyle(
              color: c.pendingAmount > 0 ? AppColors.error : null,
            ),
          ),
          if (c.advanceAmount > 0)
            TextSpan(
              text: '   Advance ${_money.format(c.advanceAmount)}',
              style: const TextStyle(color: AppColors.darkGreen),
            ),
        ],
      ),
    );
  }

  Widget _customerCard(List<PalaiCustomer> customers) {
    final customer = _selectedCustomer;

    return _surface(
      onTap: _saving ? null : () => _pickCustomer(customers),
      child: Row(
        children: [
          _avatar(customer),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  customer?.name ?? 'Select customer',
                  style: AppTheme.heading(size: 15),
                ),
                if (customer != null)
                  _balanceText(customer)
                else
                  Text('Tap to search', style: AppTheme.body(size: 12)),
              ],
            ),
          ),
          const Icon(Icons.unfold_more_rounded, color: AppColors.textGrey),
        ],
      ),
    );
  }

  Future<void> _pickCustomer(List<PalaiCustomer> customers) async {
    var query = '';

    final picked = await showModalBottomSheet<PalaiCustomer>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final found = customers
              .where((c) => c.name.toLowerCase().contains(query))
              .toList();

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
            ),
            child: SizedBox(
              height: MediaQuery.of(sheetContext).size.height * 0.6,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      decoration: _inputDecoration(
                        hint: 'Search customer name',
                        icon: Icons.search_rounded,
                        fill: AppColors.paleGreen,
                      ),
                      onChanged: (v) =>
                          setSheet(() => query = v.trim().toLowerCase()),
                    ),
                  ),
                  Expanded(
                    child: found.isEmpty
                        ? Center(
                      child: Text(
                        'No customer found',
                        style: AppTheme.body(size: 13),
                      ),
                    )
                        : ListView.builder(
                      itemCount: found.length,
                      itemBuilder: (_, i) => ListTile(
                        leading: _avatar(found[i]),
                        title: Text(
                          found[i].name,
                          style: AppTheme.heading(size: 14),
                        ),
                        subtitle: _balanceText(found[i]),
                        onTap: () =>
                            Navigator.of(sheetContext).pop(found[i]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (picked != null && mounted) {
      setState(() => _selectedCustomer = picked);
    }
  }

  // ------------------------------------------------------- amount and method

  Widget _amountCard() {
    final pending = _pendingBefore;

    return _surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Amount received', style: AppTheme.body(size: 12)),
          TextField(
            controller: _amountController,
            enabled: !_saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            onChanged: (_) => setState(() {}),
            style: AppTheme.heading(size: 34),
            decoration: InputDecoration(
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              prefixText: '₹ ',
              prefixStyle: AppTheme.heading(
                size: 34,
                color: AppColors.textGrey,
              ),
              hintText: '0',
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
          ),
          if (pending > 0)
            ActionChip(
              label: Text('Full pending ${_money.format(pending)}'),
              backgroundColor: AppColors.lightGreen,
              side: BorderSide.none,
              onPressed: _saving
                  ? null
                  : () => setState(() {
                _amountController.text = pending
                    .toStringAsFixed(2)
                    .replaceAll('.00', '');
              }),
            ),
        ],
      ),
    );
  }

  Widget _methodPicker() {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final method in _methods.entries)
          ChoiceChip(
            avatar: Icon(
              method.value,
              size: 18,
              color: _paymentMethod == method.key
                  ? Colors.white
                  : AppColors.darkGreen,
            ),
            label: Text(method.key),
            labelStyle: AppTheme.body(
              size: 13,
              color: _paymentMethod == method.key
                  ? Colors.white
                  : AppColors.textDark,
            ),
            selected: _paymentMethod == method.key,
            selectedColor: AppColors.darkGreen,
            backgroundColor: Colors.white,
            side: BorderSide.none,
            showCheckmark: false,
            onSelected: _saving
                ? null
                : (_) => setState(() => _paymentMethod = method.key),
          ),
      ],
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
    Color fill = Colors.white,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    );

    return InputDecoration(
      hintText: hint,
      prefixIcon: Icon(icon, color: AppColors.textGrey),
      filled: true,
      fillColor: fill,
      border: border,
      enabledBorder: border,
      disabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: AppColors.primaryGreen),
      ),
    );
  }

  Widget _noteField() {
    return TextField(
      controller: _noteController,
      enabled: !_saving,
      minLines: 1,
      maxLines: 3,
      style: AppTheme.body(size: 13, color: AppColors.textDark),
      decoration: _inputDecoration(
        hint: 'Note (optional)',
        icon: Icons.edit_note_rounded,
      ),
    );
  }

  // ------------------------------------------------------------- calculation

  Widget _summary() {
    return _surface(
      child: Column(
        children: [
          _summaryRow('Pending before', _pendingBefore),
          _summaryRow('Amount received', _amount),
          _summaryRow('Applied to pending', _amountAppliedToPending),
          _summaryRow(
            'Pending after',
            _pendingAfter,
            total: true,
            color: _pendingAfter > 0 ? AppColors.error : AppColors.darkGreen,
          ),
          const Divider(height: 22),
          _summaryRow('Advance before', _advanceBefore),
          _summaryRow('Advance added', _advanceAdded),
          _summaryRow(
            'Advance after',
            _advanceAfter,
            total: true,
            color: AppColors.darkGreen,
          ),
          if (_isAdvance)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '${_money.format(_advanceAdded)} will be stored as '
                    'customer advance.',
                style: AppTheme.body(size: 12, color: AppColors.darkGreen),
              ),
            ),
        ],
      ),
    );
  }

  Widget _summaryRow(
      String label,
      double value, {
        bool total = false,
        Color? color,
      }) {
    final style = total
        ? AppTheme.heading(size: 15, color: color ?? AppColors.textDark)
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

  Widget _submitBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton(
            onPressed: _saving ? null : _receivePayment,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.darkGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: _saving
                ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
                : Text(
              _amount > 0
                  ? 'Record ${_money.format(_amount)}'
                  : 'Record Payment',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dialogRow(String label, double value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),

      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,

        children: [
          Text(label, style: AppTheme.body(size: 12)),

          Text(
            '₹${value.toStringAsFixed(0)}',
            style: AppTheme.heading(size: 12),
          ),
        ],
      ),
    );
  }
}
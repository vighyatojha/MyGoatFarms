import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_theme.dart';
import '../services/firestore_service.dart';
import '../utils/farm_validators.dart';
import 'farm_approval_pending_screen.dart';
import 'login_screen.dart';

/// Shown after login when the account exists in Firebase Auth but has no
/// farm (registration was interrupted before the farm was created).
/// Collects the missing details and creates the farm.
class CompleteFarmSetupScreen extends StatefulWidget {
  const CompleteFarmSetupScreen({super.key});

  @override
  State<CompleteFarmSetupScreen> createState() =>
      _CompleteFarmSetupScreenState();
}

class _CompleteFarmSetupScreenState extends State<CompleteFarmSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _farmName = TextEditingController();
  final _ownerName = TextEditingController();
  final _mobile = TextEditingController();
  final _address = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ownerName.text = FirebaseAuth.instance.currentUser?.displayName ?? '';
  }

  @override
  void dispose() {
    _farmName.dispose();
    _ownerName.dispose();
    _mobile.dispose();
    _address.dispose();
    super.dispose();
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() => _saving = true);
    final fs = FirestoreService.instance;
    try {
      // Re-check so a double tap / slow network can't create two farms.
      var farm = await fs.getFarmByAuthUid(user.uid);
      farm ??= await fs
          .createFarm(
        authUid: user.uid,
        farmName: FarmValidators.clean(_farmName.text),
        ownerName: FarmValidators.clean(_ownerName.text),
        address: FarmValidators.clean(_address.text),
        mobileNumber: _mobile.text.trim(),
        email: (user.email ?? '').toLowerCase(),
      )
          .timeout(FirestoreService.timeout);
      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => FarmApprovalPendingScreen(
            farmId: farm!.id,
            farmName: farm.farmName,
            ownerName: farm.ownerName,
          ),
        ),
            (route) => false,
      );
    } on TimeoutException {
      _snack('This is taking too long. Please try again.');
    } on FirebaseException catch (e) {
      _snack(fs.describeError(e));
    } catch (_) {
      _snack('Farm setup failed. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paleGreen,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 24),
                Text('Complete your farm setup',
                    textAlign: TextAlign.center,
                    style: AppTheme.heading(size: 22, color: AppColors.darkGreen)),
                const SizedBox(height: 8),
                Text(
                  'Your account is ready, but your farm details were not saved. '
                      'Please fill them in once to continue.',
                  textAlign: TextAlign.center,
                  style: AppTheme.body(size: 13, color: AppColors.textGrey),
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _farmName,
                  decoration: const InputDecoration(labelText: 'Farm name'),
                  textCapitalization: TextCapitalization.words,
                  validator: FarmValidators.farmName,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _ownerName,
                  decoration: const InputDecoration(labelText: 'Owner name'),
                  textCapitalization: TextCapitalization.words,
                  validator: FarmValidators.ownerName,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _mobile,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Mobile number'),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  validator: FarmValidators.mobile,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _address,
                  keyboardType: TextInputType.streetAddress,
                  textCapitalization: TextCapitalization.words,
                  minLines: 2,
                  maxLines: 3,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(
                        FarmValidators.addressMax),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Farm address',
                    hintText: 'Village / area, city, state, PIN code',
                  ),
                  validator: FarmValidators.address,
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryGreen,
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: _saving ? null : _submit,
                  child: _saving
                      ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                      : const Text('Continue',
                      style: TextStyle(color: Colors.white)),
                ),
                TextButton(onPressed: _logout, child: const Text('Log out')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;

import '../app_theme.dart';
import '../services/firestore_service.dart';
import '../services/auth_routing.dart';
import '../services/google_auth_service.dart';
import '../widgets/auth_widgets.dart';
import 'register_screen.dart';

/// Login screen for farm owners and partners. Signs in with email +
/// password through Firebase Auth. (Mobile-number login was removed — it
/// needed a Cloud Function to look up the email for a number.)
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _rememberMe = false;
  bool _isLoading = false;

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  String? _validateIdentifier(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter your email';
    if (!RegExp(r'^[\w\.\-]+@[\w\-]+\.[\w\-\.]+$').hasMatch(v)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) return 'Enter your password';
    if (value.length < 6) return 'Password must be at least 6 characters';
    return null;
  }

  Future<void> _google() async {
    setState(() => _isLoading = true);
    try {
      if (await signInWithGoogle() && mounted) {
        await routeSignedInUser(context, _showSnack);
      }
    } catch (e) {
      debugPrint('Google sign-in failed: $e');
      _showSnack(googleErrorMessage(e));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    final email = _identifierController.text.trim();
    final password = _passwordController.text;
    final firestore = FirestoreService.instance;

    try {
      await FirebaseAuth.instance
          .signInWithEmailAndPassword(email: email, password: password)
          .timeout(FirestoreService.timeout);

      if (!mounted) return;

      await routeSignedInUser(context, _showSnack);
    } on TimeoutException {
      _showSnack(
        'This is taking too long. Check your connection and try again.',
      );
    } on FirebaseAuthException catch (e) {
      _showSnack(_mapAuthError(e.code));
    } on FirebaseException catch (e) {
      _showSnack(firestore.describeError(e));
    } catch (_) {
      _showSnack('Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Turns a FirebaseAuthException code into a user-facing message.
  String _mapAuthError(String code) {
    switch (code) {
      case 'user-not-found':
        return 'No account found with these details';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect password. Please try again';
      case 'invalid-email':
        return 'Invalid email address';
      case 'too-many-requests':
        return 'Too many attempts. Try again later';
      default:
        return 'Login failed. Please check your details';
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.darkGreen),
    );
  }

  Future<void> _showForgotPasswordDialog() async {
    final emailController = TextEditingController();
    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Reset Password', style: AppTheme.heading(size: 18)),
        content: TextField(
          controller: emailController,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            hintText: 'Enter your registered email',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('Cancel', style: AppTheme.body(size: 14)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: authGreen),
            onPressed: () async {
              final email = emailController.text.trim();
              if (email.isEmpty) return;
              try {
                await FirebaseAuth.instance.sendPasswordResetEmail(
                  email: email,
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                _showSnack('Password reset link sent to $email');
              } catch (_) {
                _showSnack('Could not send reset link. Check the email');
              }
            },
            child: const Text(
              'Send Link',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Welcome back\nto your farm',
      subtitle:
      'Access your herd records, milk yield, and daily tasks in one place.',
      isSignIn: true,
      onSwitch: _isLoading
          ? null
          : () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const RegisterScreen()),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GoogleSection(
              label: 'Continue with Google',
              onPressed: _isLoading ? null : _google,
            ),
            AuthField(
              label: 'Email address',
              hint: 'owner@greenvalleyfarm.com',
              icon: Icons.mail_outline,
              controller: _identifierController,
              autofill: AutofillHints.email,
              validator: _validateIdentifier,
              keyboard: TextInputType.emailAddress,
            ),
            AuthField(
              label: 'Password',
              hint: 'Enter your password',
              icon: Icons.lock_outline,
              controller: _passwordController,
              autofill: AutofillHints.password,
              validator: _validatePassword,
              password: true,
            ),
            Row(
              children: [
                Checkbox(
                  value: _rememberMe,
                  activeColor: authGreen,
                  visualDensity: VisualDensity.compact,
                  onChanged: (v) => setState(() => _rememberMe = v ?? false),
                ),
                Expanded(child: Text('Remember me', style: authText(13))),
                TextButton(
                  onPressed: _showForgotPasswordDialog,
                  child: Text(
                    'Forgot password?',
                    style: authText(13, FontWeight.w700, authGreen),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            AuthButton(
              label: 'Sign in to farm',
              loading: _isLoading,
              onPressed: _login,
            ),
          ],
        ),
      ),
    );
  }
}
import 'package:animate_do/animate_do.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

const authGreen = Color(0xFF00531A);
const authBg = Color(0xFFF8FAF2);
const authFill = Color(0xFFF1F4EB);
const authLine = Color(0xFFC5CABD);

TextStyle authText(
    double size, [
      FontWeight weight = FontWeight.w400,
      Color color = const Color(0xFF3F473C),
    ]) => GoogleFonts.sourceSans3(fontSize: size, fontWeight: weight, color: color);

OutlineInputBorder _border(Color c, [double width = 1]) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(16),
  borderSide: BorderSide(color: c, width: width),
);

class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.isSignIn,
    required this.onSwitch,
    required this.child,
  });
  final String title, subtitle;
  final bool isSignIn;
  final VoidCallback? onSwitch;
  final Widget child;

  Widget _tab(String label, bool active) => Expanded(
    child: SizedBox(
      height: 44,
      child: TextButton(
        onPressed: active ? null : onSwitch,
        style: TextButton.styleFrom(
          backgroundColor: active ? authGreen : null,
          disabledBackgroundColor: active ? authGreen : null,
          shape: const StadiumBorder(),
        ),
        child: Text(
          label,
          style: authText(
            14,
            FontWeight.w700,
            active ? Colors.white : const Color(0xFF3F473C),
          ),
        ),
      ),
    ),
  );

  BoxDecoration _box(double r, Color c) => BoxDecoration(
    color: c,
    borderRadius: BorderRadius.circular(r),
    border: Border.all(color: authLine),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: authBg,
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            children: [
              Row(
                children: [
                  ClipOval(
                    child: Image.asset(
                      'assets/icon/app_icon.png',
                      width: 46,
                      height: 46,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'My Goat Farms',
                        style: authText(17, FontWeight.w700, authGreen),
                      ),
                      Text('Herd & Dairy Management', style: authText(12)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                title,
                style: GoogleFonts.sourceSerif4(
                  fontSize: 30,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(subtitle, style: authText(14)),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: _box(30, const Color(0xFFECEFE6)),
                child: Row(
                  children: [
                    _tab('Sign in', isSignIn),
                    _tab('Create account', !isSignIn),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              FadeInUp(
                duration: const Duration(milliseconds: 250),
                from: 16,
                child: AbsorbPointer(
                  absorbing: onSwitch == null,
                  child: Container(
                    padding: const EdgeInsets.all(24),
                    decoration: _box(28, Colors.white),
                    child: AutofillGroup(child: child),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Protected farm ledger · Offline sync ready',
                textAlign: TextAlign.center,
                style: authText(13),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Google button followed by the "or use email" divider.
class GoogleSection extends StatelessWidget {
  const GoogleSection({
    super.key,
    required this.label,
    required this.onPressed,
  });
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OutlinedButton.icon(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          side: const BorderSide(color: authLine),
          shape: const StadiumBorder(),
        ),
        icon: Image.asset(
          'assets/images/google_logo.png',
          width: 20,
          height: 20,
          errorBuilder: (_, __, ___) =>
          const Icon(Icons.account_circle_outlined, color: authGreen),
        ),
        label: Text(
          label,
          style: authText(15, FontWeight.w700, Colors.black87),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          children: [
            const Expanded(child: Divider(color: authLine)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text('or use email', style: authText(12)),
            ),
            const Expanded(child: Divider(color: authLine)),
          ],
        ),
      ),
    ],
  );
}

class AuthField extends StatefulWidget {
  const AuthField({
    super.key,
    required this.label,
    required this.hint,
    required this.icon,
    required this.controller,
    required this.validator,
    this.keyboard,
    this.password = false,
    this.maxLength,
    this.autofill,
    this.digitsOnly = false,
    this.onSubmitted,
    this.capitalization = TextCapitalization.none,
    this.helper,
  });
  final String label, hint;
  final String? helper;
  final IconData icon;
  final TextEditingController controller;
  final FormFieldValidator<String> validator;
  final TextInputType? keyboard;
  final bool password;
  final int? maxLength;
  final String? autofill;
  final bool digitsOnly;
  final VoidCallback? onSubmitted;
  final TextCapitalization capitalization;

  @override
  State<AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<AuthField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: authText(13, FontWeight.w700, Colors.black87),
        ),
        const SizedBox(height: 4),
        TextFormField(
          controller: widget.controller,
          validator: widget.validator,
          keyboardType: widget.keyboard,
          obscureText: widget.password && _hidden,
          autocorrect: false,
          maxLength: widget.maxLength,
          autofillHints: widget.autofill == null ? null : [widget.autofill!],
          inputFormatters: widget.digitsOnly
              ? [FilteringTextInputFormatter.digitsOnly]
              : null,
          textCapitalization: widget.capitalization,
          textInputAction: widget.onSubmitted == null
              ? TextInputAction.next
              : TextInputAction.done,
          onFieldSubmitted: (_) => widget.onSubmitted?.call(),
          style: authText(15, FontWeight.w400, Colors.black87),
          decoration: InputDecoration(
            hintText: widget.hint,
            hintStyle: authText(14, FontWeight.w400, const Color(0xFF7A8174)),
            helperText: widget.helper,
            counterText: '',
            helperMaxLines: 2,
            filled: true,
            fillColor: authFill,
            prefixIcon: Icon(widget.icon, color: authGreen, size: 20),
            suffixIcon: widget.password
                ? IconButton(
              tooltip: _hidden ? 'Show password' : 'Hide password',
              icon: Icon(
                _hidden
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: () => setState(() => _hidden = !_hidden),
            )
                : null,
            enabledBorder: _border(authLine),
            focusedBorder: _border(authGreen, 1.6),
            errorBorder: _border(Colors.red.shade400),
            focusedErrorBorder: _border(Colors.red.shade700, 1.6),
          ),
        ),
      ],
    ),
  );
}

class AuthButton extends StatelessWidget {
  const AuthButton({
    super.key,
    required this.label,
    required this.loading,
    required this.onPressed,
    this.icon,
  });
  final String label;
  final bool loading;
  final VoidCallback onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: loading ? null : onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: authGreen,
      minimumSize: const Size.fromHeight(50),
      shape: const StadiumBorder(),
    ),
    child: loading
        ? const SizedBox(
      width: 22,
      height: 22,
      child: CircularProgressIndicator(strokeWidth: 2.5),
    )
        : Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: authText(15, FontWeight.w700, Colors.white)),
        if (icon != null) ...[
          const SizedBox(width: 8),
          Icon(icon, size: 20, color: Colors.white),
        ],
      ],
    ),
  );
}
import 'package:flutter/material.dart';

import '../config.dart';
import '../services/session_service.dart';
import 'customer_join_screen.dart';
import 'expert_home_screen.dart';

/// First screen of the app: experts sign in or create an account; a
/// customer who was given a code can join from here too.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _submit() => _run(() async {
        if (_register) {
          if (_name.text.trim().isEmpty) {
            throw Exception('Please enter your name.');
          }
          if (_password.text.length < 8) {
            throw Exception('Password must be at least 8 characters.');
          }
          await SessionService.expertRegister(
              _name.text, _email.text, _password.text);
          setState(() {
            _register = false;
            _password.clear();
            _info = 'Account created. Open the email we sent to '
                '${_email.text.trim()}, tap the link, then sign in here.';
          });
        } else {
          await SessionService.expertSignIn(_email.text, _password.text);
          if (!mounted) return;
          Navigator.pushReplacement(context,
              MaterialPageRoute(builder: (_) => const ExpertHomeScreen()));
        }
      });

  void _forgot() => _run(() async {
        if (_email.text.trim().isEmpty) {
          throw Exception('Enter your email first.');
        }
        await SessionService.resetPassword(_email.text);
        setState(() =>
            _info = 'Password reset link sent to ${_email.text.trim()}.');
      });

  Widget _step(String n, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: const Color(0xFFFFF1E8),
            child: Text(n,
                style: const TextStyle(
                    color: AppConfig.orange,
                    fontWeight: FontWeight.w700,
                    fontSize: 14)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 15))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AutofillGroup(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Image.asset('assets/logo.png', width: 200),
              ),
              const SizedBox(height: 24),
              const Text('See the problem.\nGuide the fix.',
                  style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                      color: AppConfig.navy)),
              const SizedBox(height: 12),
              const Text(
                'Live camera help for any field service team. Your customer '
                'just taps a link — nothing to install.',
                style: TextStyle(fontSize: 16, color: Color(0xFF4A5565)),
              ),
              const SizedBox(height: 20),
              Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: Color(0xFFE2E5EA))),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(children: [
                    _step('1', 'Send your customer a link or code'),
                    _step('2', 'They point their phone camera at the problem'),
                    _step('3',
                        'You guide them with arrows, voice and translated chat'),
                  ]),
                ),
              ),
              const SizedBox(height: 24),
              if (_register) ...[
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.name],
                  decoration: const InputDecoration(
                    labelText: 'Your name (shown to customers)',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(
                  labelText: 'Work email',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: !_showPassword,
                autofillHints: [
                  _register ? AutofillHints.newPassword : AutofillHints.password
                ],
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Password',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: _showPassword ? 'Hide password' : 'Show password',
                    icon: Icon(_showPassword
                        ? Icons.visibility_off
                        : Icons.visibility),
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword),
                  ),
                ),
              ),
              if (!_register)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _busy ? null : _forgot,
                    child: const Text('Forgot password?'),
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Color(0xFFB42318))),
              ],
              if (_info != null) ...[
                const SizedBox(height: 8),
                Text(_info!, style: const TextStyle(color: Color(0xFF15803D))),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : Text(_register ? 'Create free account' : 'Sign in'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                          _register = !_register;
                          _error = null;
                          _info = null;
                        }),
                child: Text(_register
                    ? 'Already have an account? Sign in'
                    : 'New to HelpLivoo? Create a free account'),
              ),
              const Divider(height: 32),
              OutlinedButton.icon(
                icon: const Icon(Icons.pin_outlined),
                label: const Text('I am a customer with a support code'),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CustomerJoinScreen()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

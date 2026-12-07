import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../app/design_system.dart';
import '../app/providers.dart';
import '../app/strings.dart';

class AuthPage extends ConsumerStatefulWidget {
  const AuthPage({super.key, this.registration = false});
  final bool registration;

  @override
  ConsumerState<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends ConsumerState<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _showPassword = false;
  bool _register = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _register = widget.registration;
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _error = null);
    try {
      final auth = ref.read(authProvider.notifier);
      if (_register) {
        await auth.register(_email.text.trim(), _password.text);
      } else {
        await auth.login(_email.text.trim(), _password.text);
      }
      if (mounted) {
        context.go('/dashboard');
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = friendlyApiError(
            error,
            ukrainian: ref.read(localeProvider),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(ref.watch(localeProvider));
    final loading = ref.watch(authProvider).loading;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(GuardianSpace.xl),
            child: SurfaceCard(
              accent: GuardianColors.cyan,
              padding: const EdgeInsets.all(GuardianSpace.xl),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.shield_rounded,
                      size: 52,
                      color: GuardianColors.cyan,
                    ),
                    const SizedBox(height: GuardianSpace.md),
                    Text(
                      strings.authWelcome,
                      style: Theme.of(context).textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: GuardianSpace.xs),
                    Text(
                      _register ? strings.signUp : strings.signIn,
                      style: Theme.of(context).textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: GuardianSpace.xl),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: InputDecoration(labelText: strings.email),
                      validator: (value) =>
                          value == null || !value.contains('@')
                          ? strings.authEmailRequired
                          : null,
                    ),
                    const SizedBox(height: GuardianSpace.md),
                    TextFormField(
                      controller: _password,
                      obscureText: !_showPassword,
                      autofillHints: _register
                          ? const [AutofillHints.newPassword]
                          : const [AutofillHints.password],
                      decoration: InputDecoration(
                        labelText: strings.authPassword,
                        suffixIcon: IconButton(
                          onPressed: () =>
                              setState(() => _showPassword = !_showPassword),
                          icon: Icon(
                            _showPassword
                                ? Icons.visibility_off
                                : Icons.visibility,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return strings.authPasswordRequired;
                        }
                        if (_register && value.length < 12) {
                          return strings.authPasswordShort;
                        }
                        return null;
                      },
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: GuardianSpace.md),
                      SurfaceCard(
                        accent: GuardianColors.danger,
                        child: Text(_error!),
                      ),
                    ],
                    const SizedBox(height: GuardianSpace.lg),
                    FilledButton(
                      onPressed: loading ? null : _submit,
                      child: loading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_register ? strings.signUp : strings.signIn),
                    ),
                    const SizedBox(height: GuardianSpace.sm),
                    TextButton(
                      onPressed: loading
                          ? null
                          : () => setState(() {
                              _register = !_register;
                              _error = null;
                            }),
                      child: Text(
                        _register
                            ? strings.authSwitchToLogin
                            : strings.authSwitchToRegister,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

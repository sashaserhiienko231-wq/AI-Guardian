import 'package:ai_guardian/app/auth_redirect.dart';
import 'package:ai_guardian/app/providers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('unauthenticated routes redirect to login and preserve destination', () {
    expect(
      authRedirect(
        AuthStatus.unauthenticated,
        Uri.parse('/history?sort=recent'),
      ),
      '/login?from=%2Fhistory%3Fsort%3Drecent',
    );
    expect(
      authRedirect(AuthStatus.error, Uri.parse('/assistant')),
      '/login?from=%2Fassistant',
    );
  });

  test('login is public and successful auth restores a valid destination', () {
    expect(
      authRedirect(AuthStatus.unauthenticated, Uri.parse('/login')),
      isNull,
    );
    expect(
      authRedirect(
        AuthStatus.authenticated,
        Uri.parse('/login?from=%2Fhistory%3Fsort%3Drecent'),
      ),
      '/history?sort=recent',
    );
  });

  test(
    'authenticated routes stay in place and invalid destinations are safe',
    () {
      expect(
        authRedirect(AuthStatus.authenticated, Uri.parse('/assistant')),
        isNull,
      );
      expect(
        authRedirect(
          AuthStatus.authenticated,
          Uri.parse('/login?from=https%3A%2F%2Fexample.com'),
        ),
        '/dashboard',
      );
      expect(
        authRedirect(
          AuthStatus.authenticated,
          Uri.parse('/login?from=%2Fnot-a-route'),
        ),
        '/dashboard',
      );
    },
  );
}

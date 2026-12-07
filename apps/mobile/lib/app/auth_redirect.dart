import 'package:ai_guardian/app/providers.dart';

const _applicationRoutes = {
  '/dashboard',
  '/link',
  '/email',
  '/qr',
  '/password',
  '/assistant',
  '/history',
  '/learning',
  '/settings',
  '/processes',
};

String? authRedirect(AuthStatus status, Uri uri) {
  final isLogin = uri.path == '/login';
  if (status != AuthStatus.authenticated && !isLogin) {
    return Uri(
      path: '/login',
      queryParameters: {'from': uri.toString()},
    ).toString();
  }

  if (status == AuthStatus.authenticated && isLogin) {
    final requested = uri.queryParameters['from'];
    final destination = requested == null ? null : Uri.tryParse(requested);
    if (destination != null &&
        !destination.hasAuthority &&
        _applicationRoutes.contains(destination.path)) {
      return destination.toString();
    }
    return '/dashboard';
  }

  return null;
}

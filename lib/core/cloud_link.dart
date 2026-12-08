abstract final class CloudLink {
  static const host = String.fromEnvironment('MIYORI_APP_LINK_HOST');
  static final _token = RegExp(r'^[a-f0-9]{32}$');

  static Uri get auth => host.isEmpty
      ? Uri(scheme: 'miyori', host: 'auth', path: '/callback')
      : Uri.https(host, '/auth/callback');

  static Uri invitation(String code) => host.isEmpty
      ? Uri(scheme: 'miyori', host: 'invite', path: '/v3/$code')
      : Uri.https(host, '/invite/v3/$code');

  static bool authCallback(Uri uri) =>
      uri.scheme == auth.scheme &&
      uri.host == auth.host &&
      uri.path == auth.path &&
      uri.userInfo.isEmpty &&
      !uri.hasPort &&
      !uri.hasFragment &&
      uri.queryParametersAll['code']?.length == 1;

  static String? inviteCode(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    final code = uri.pathSegments.lastOrNull;
    if (code == null || !_token.hasMatch(code)) return null;
    final isAppLink =
        host.isNotEmpty &&
        uri.scheme == 'https' &&
        uri.host == host &&
        uri.path == '/invite/v3/$code';
    final isNative =
        uri.scheme == 'miyori' &&
        uri.host == 'invite' &&
        uri.path == '/v3/$code';
    return isAppLink || isNative ? code : null;
  }
}

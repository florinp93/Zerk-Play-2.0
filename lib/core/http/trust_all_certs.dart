import 'dart:io';

var _acceptInvalidCertificates = false;

void setAcceptInvalidCertificates(bool accept) {
  _acceptInvalidCertificates = accept;
  HttpOverrides.global = _CertificatePolicy();
}

final class _CertificatePolicy extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..badCertificateCallback = (_, _, _) => _acceptInvalidCertificates;
}

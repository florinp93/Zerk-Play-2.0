import 'package:web/web.dart' as web;

String systemLanguageCode() => web.window.navigator.language.split('-').first.toLowerCase();

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<void> openPdfBytesInWebBrowser(Uint8List bytes, {String? fileName}) async {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'application/pdf'),
  );
  final url = web.URL.createObjectURL(blob);
  final opened = web.window.open(url, '_blank');
  if (opened == null) {
    // Fallback to a download link if a popup blocker prevented opening a new tab.
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = (fileName?.trim().isNotEmpty ?? false) ? fileName!.trim() : 'instructions.pdf'
      ..style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
  }
  Future<void>.delayed(const Duration(minutes: 2), () => web.URL.revokeObjectURL(url));
}

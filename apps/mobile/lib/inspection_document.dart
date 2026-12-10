import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'inspection_document_share.dart'
    if (dart.library.js_interop) 'inspection_document_web.dart';

Future<void> exportInspectionDocument({
  required String id,
  required int version,
  required String service,
  required String visit,
  required String result,
  required String summary,
  required List<Map> checklist,
  required Rect shareOrigin,
}) async {
  const escape = HtmlEscape();
  final rows = checklist.map((item) {
    final status = switch (item['result']) {
      'pass' => 'Критерий выполнен',
      'fail' => 'Есть замечание',
      _ => 'Критерий не проверен',
    };
    final note = escape.convert(item['note']?.toString() ?? '');
    return '<li><strong>$status.</strong> $note</li>';
  }).join();
  final document = '''
<!doctype html>
<html lang="ru">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>МастерЧек · Отчёт о качестве</title>
<style>
body { max-width: 48rem; margin: 2rem auto; padding: 0 1rem; font: 1rem/1.55 system-ui; color: #282623; }
h1, h2 { color: #984d45; }
li { margin: .5rem 0; }
.summary { white-space: pre-wrap; overflow-wrap: anywhere; }
</style>
<h1>Отчёт о качестве</h1>
<p>МастерЧек · ${escape.convert(service)}</p>
<p>Отчёт ${escape.convert(id)} · версия $version</p>
<p>${escape.convert(visit)}</p>
<h2>${escape.convert(result)}</h2>
<p class="summary">${escape.convert(summary)}</p>
<ul>$rows</ul>
<p>Отчёт не означает приёмку и не запускает выплату.</p>
</html>
''';
  await saveInspectionDocument(
    'MasterCheck-report-$id.html',
    Uint8List.fromList(utf8.encode(document)),
    shareOrigin,
  );
}

import 'dart:io';

/// Copies the curated word pools from the app's assets into data/, which the
/// function bundles (run before deploying and before trying prompts).
void main() {
  const from = '../../lexichroma/assets/words';
  Directory('data').createSync();
  for (final f in Directory(from).listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
    f.copySync('data/${f.uri.pathSegments.last}');
    stdout.writeln('copied ${f.uri.pathSegments.last}');
  }
}

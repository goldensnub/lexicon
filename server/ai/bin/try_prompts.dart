import 'dart:io';

import 'package:lexichroma_ai/lexichroma_ai.dart';

/// Runs the daily exercises and the sentence grader on real words and writes
/// a Markdown report to read by eye.
///
///   dart run bin/try_prompts.dart [--lang en|fr|both] [--n 10] [--model id] [--words a,b]
///
/// The Groq key comes from GROQ_API_KEY or the git-ignored file .groq_key.
/// The grader is checked against labels we already know: the theme's model
/// sentence should pass, the generated misuse should fail on meaning.
Future<void> main(List<String> args) async {
  String? opt(String name) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final key = Platform.environment['GROQ_API_KEY'] ??
      (File('.groq_key').existsSync() ? File('.groq_key').readAsStringSync().trim() : null);
  if (key == null || key.isEmpty) {
    stderr.writeln('No Groq key: set GROQ_API_KEY or put the key in server/ai/.groq_key');
    exit(64);
  }
  final model = opt('model') ?? 'openai/gpt-oss-120b';
  final n = int.parse(opt('n') ?? '10');
  final langs = switch (opt('lang') ?? 'both') { 'both' => ['en', 'fr'], final l => [l] };
  final only = opt('words')?.split(',');

  final llm = OpenAiCompatibleClient.groq(apiKey: key, model: model);
  final service = ExerciseService(llm);
  final out = StringBuffer('# Prompt trial · $model · ${DateTime.now().toIso8601String().substring(0, 16)}\n\n');
  var generated = 0, failed = 0, graderAgree = 0, graderTotal = 0;
  final timings = <int>[];

  for (final lang in langs) {
    final bank = WordBank.load('data', lang);
    if (bank.daily.isEmpty) {
      stderr.writeln('No data for $lang: run `dart run bin/sync_words.dart` first');
      exit(66);
    }
    // An even spread over the calendar (tiers are mixed through it).
    final step = bank.daily.length ~/ n;
    final words = only != null
        ? [for (final w in only) ?bank[w]]
        : [for (var i = 0; i < n; i++) bank.daily[i * step]];
    out.writeln('## ${lang.toUpperCase()}\n');

    for (final w in words) {
      stdout.writeln('${w.lang} ${w.word}…');
      out.writeln('### ${w.word}\n\n${w.describe().split('\n').map((l) => '> $l').join('\n')}\n');
      final clock = Stopwatch()..start();
      DailyExercises ex;
      try {
        ex = await service.daily(w);
        generated++;
      } on Exception catch (e) {
        failed++;
        out.writeln('**Generation failed:** $e\n');
        continue;
      }
      timings.add(clock.elapsedMilliseconds);

      out.writeln('**Spot the misuse**\n');
      for (final (i, s) in ex.misuse.sentences.indexed) {
        out.writeln('- ${i == ex.misuse.answer ? '✗ **misuse** ' : ''}$s');
      }
      out.writeln('\n_${ex.misuse.why}_\n\n**Odd one out**\n');
      for (final (i, o) in ex.oddOneOut.options.indexed) {
        out.writeln('- ${i == ex.oddOneOut.answer ? '✗ **impostor** ' : ''}$o');
      }
      out.writeln('\n_${ex.oddOneOut.why}_\n');
      out.writeln('**Theme:** ${ex.theme.theme}  \n_Model sentence:_ ${ex.theme.example}\n');

      // Grader sanity checks against known labels.
      final misuse = ex.misuse.sentences[ex.misuse.answer];
      final good = await service.grade(w, ex.theme.theme, ex.theme.example);
      final bad = await service.grade(w, ex.theme.theme, misuse);
      graderTotal += 2;
      if (good.passed) graderAgree++;
      if (bad.checks['meaning'] == false) graderAgree++;
      out.writeln('**Grader**\n');
      out.writeln('- model sentence → ${good.passed ? 'pass ✓' : 'retry ✗ (expected pass)'}: _${good.note}_');
      out.writeln('- misuse sentence → ${bad.checks['meaning'] == true ? 'meaning ok ✗ (expected wrong)' : 'meaning wrong ✓'}: _${bad.note}_\n');
    }
  }

  timings.sort();
  final summary = 'Generated $generated, failed $failed · grader agreed $graderAgree/$graderTotal'
      '${timings.isEmpty ? '' : ' · daily set median ${timings[timings.length ~/ 2]} ms'}';
  out.writeln('---\n\n$summary');
  Directory('reports').createSync();
  final file = File('reports/${model.replaceAll('/', '_')}_${langs.join('-')}.md')..writeAsStringSync('$out');
  stdout.writeln('$summary\n→ ${file.path}');
  llm.close();
}

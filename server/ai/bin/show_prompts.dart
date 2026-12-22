import 'package:lexichroma_ai/lexichroma_ai.dart';

/// Prints exactly what a model receives for each task: dart run bin/show_prompts.dart [en|fr] [word]
void main(List<String> args) {
  final lang = args.isNotEmpty ? args[0] : 'en';
  final bank = WordBank.load('data', lang);
  final w = args.length > 1 ? bank[args[1]]! : bank.daily.first;
  final tasks = <(Task, Object)>[
    (ExerciseService.misuseTask, w),
    (ExerciseService.oddTask, OddInput(w, w.synonyms.take(1).toList())),
    (ExerciseService.themeTask, w),
    (ExerciseService.gradeTask, GradeInput(w, 'a late train', '<the user’s sentence>')),
  ];
  for (final (t, input) in tasks) {
    print('════ ${t.name} · system ════\n${t.system(w)}\n──── user ────\n${(t as dynamic).user(input)}');
  }
}

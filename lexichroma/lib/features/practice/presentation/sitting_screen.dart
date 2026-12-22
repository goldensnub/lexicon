import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/l10n.dart';
import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../words/domain/word_entry.dart';
import '../application/practice_providers.dart';
import '../data/exercise_api.dart';
import '../domain/exercises.dart';
import 'choice_card.dart';

/// The daily sitting on one word: spot the misuse → odd one out → a sentence
/// on a theme. All three are required; finishing paints today.
class SittingScreen extends ConsumerWidget {
  const SittingScreen({super.key, required this.lang, required this.word});
  final WordLang lang;
  final String word;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = ref.watch(poolsProvider(lang)).value?.lookup(word);
    final exercises = entry == null ? null : ref.watch(dailyExercisesProvider(entry));
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          icon: const Icon(Icons.close),
          onPressed: () => context.pop(),
        ),
        title: Text(L10n.of(context).sittingTitle,
            style: LexiText.ui(Palette.of(context).ink, size: 16, weight: FontWeight.w600)),
      ),
      body: switch ((entry, exercises)) {
        (final WordEntry e, AsyncData(:final value)) => _Sitting(entry: e, exercises: value),
        (_, AsyncError(:final error)) => _LoadError(
            busy: error is ExerciseApiException && error.busy,
            onRetry: () => ref.invalidate(dailyExercisesProvider(entry!)),
          ),
        _ => const Center(child: CircularProgressIndicator.adaptive()),
      },
    );
  }
}

class _Sitting extends ConsumerStatefulWidget {
  const _Sitting({required this.entry, required this.exercises});
  final WordEntry entry;
  final DailyExercises exercises;

  @override
  ConsumerState<_Sitting> createState() => _SittingState();
}

class _SittingState extends ConsumerState<_Sitting> {
  static const _steps = 3;
  int _step = 0;
  bool _finished = false;

  // Multiple-choice state for the current step.
  final Set<int> _wrong = {};
  bool _solved = false;

  // The sentence step.
  final _sentence = TextEditingController();
  Grade? _grade;
  bool _checking = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // A word without a usable misuse exercise (offline stand-in only) skips it.
    if (widget.exercises.misuse.answer < 0) _step = 1;
  }

  @override
  void dispose() {
    _sentence.dispose();
    super.dispose();
  }

  void _next() => setState(() {
        _step++;
        _wrong.clear();
        _solved = false;
      });

  void _pick(int i, int answer) {
    if (_solved) return;
    setState(() => i == answer ? _solved = true : _wrong.add(i));
  }

  Future<void> _check() async {
    final text = _sentence.text.trim();
    if (text.isEmpty || _checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    final t = L10n.of(context);
    try {
      final grade = await ref
          .read(exerciseApiProvider)
          .grade(widget.entry, theme: widget.exercises.theme.theme, sentence: text);
      if (!mounted) return;
      setState(() => _grade = grade);
      if (grade.passed) {
        await completeSitting(ref, widget.entry, theme: widget.exercises.theme.theme, sentence: text);
        if (mounted) setState(() => _finished = true);
      }
    } on ExerciseApiException catch (e) {
      if (mounted) setState(() => _error = e.busy ? t.aiBusy : t.exercisesError);
    } catch (_) {
      if (mounted) setState(() => _error = t.exercisesError);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    if (_finished) return _Done(grade: _grade!, entry: widget.entry, sentence: _sentence.text.trim());

    final live = ref.watch(exerciseApiProvider).live;
    final ex = widget.exercises;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 40),
      children: [
        Row(
          children: [
            Expanded(child: Text(t.stepOf(_step + 1, _steps).toUpperCase(), style: LexiText.label(p.muted))),
            StepDots(count: _steps, done: _step + (_solved ? 1 : 0)),
          ],
        ),
        const SizedBox(height: 8),
        Text(widget.entry.word, style: LexiText.headword(p.ink, size: 40)),
        const SizedBox(height: 18),
        ...switch (_step) {
          0 => _choiceStep(
              question: t.misuseQuestion(widget.entry.word),
              options: ex.misuse.sentences,
              answer: ex.misuse.answer,
              why: ex.misuse.why,
              wrongHint: t.misuseWrongPick,
              rightLabel: t.misusedLabel,
              serif: true,
            ),
          1 => _choiceStep(
              question: t.oddQuestion(widget.entry.word),
              options: ex.oddOneOut.options,
              answer: ex.oddOneOut.answer,
              why: ex.oddOneOut.why,
              wrongHint: t.oddWrongPick,
              rightLabel: t.impostorLabel,
              serif: false,
            ),
          _ => _sentenceStep(),
        },
        if (!live) ...[
          const SizedBox(height: 28),
          Text(t.offlinePractice, style: LexiText.ui(p.muted, size: 12)),
        ],
      ],
    );
  }

  List<Widget> _choiceStep({
    required String question,
    required List<String> options,
    required int answer,
    required String why,
    required String wrongHint,
    required String rightLabel,
    required bool serif,
  }) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    return [
      Text(question, style: LexiText.title(p.ink, size: 24)),
      const SizedBox(height: 16),
      for (var i = 0; i < options.length; i++) ...[
        ChoiceCard(
          text: options[i],
          serif: serif,
          label: rightLabel,
          state: _solved && i == answer
              ? ChoiceState.right
              : _wrong.contains(i)
                  ? ChoiceState.wrong
                  : ChoiceState.idle,
          onTap: _solved || _wrong.contains(i) ? null : () => _pick(i, answer),
        ),
        const SizedBox(height: 10),
      ],
      if (_wrong.isNotEmpty && !_solved) Text(wrongHint, style: LexiText.quote(p.sepia, size: 17)),
      if (_solved) ...[
        if (why.isNotEmpty) ...[const SizedBox(height: 4), WhyNote(why)],
        const SizedBox(height: 20),
        FilledButton(onPressed: _next, child: Text(t.continueLabel)),
      ],
    ];
  }

  List<Widget> _sentenceStep() {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final theme = widget.exercises.theme;
    final grade = _grade;
    return [
      Text(t.sentencePrompt(widget.entry.word), style: LexiText.title(p.ink, size: 24)),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: p.ochre.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Text('${t.themeLabel.toUpperCase()}  ', style: LexiText.label(p.sepia, size: 11)),
            Expanded(child: Text(theme.theme, style: LexiText.quote(p.ink, size: 18))),
          ],
        ),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _sentence,
        minLines: 3,
        maxLines: 6,
        maxLength: 280,
        textCapitalization: TextCapitalization.sentences,
        style: LexiText.definition(p.ink, size: 19),
        decoration: InputDecoration(
          hintText: t.sentenceHint,
          filled: true,
          fillColor: p.card,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.border)),
          enabledBorder:
              OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.border)),
        ),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: _sentence.text.trim().isEmpty || _checking ? null : _check,
        child: _checking
            ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(t.check),
      ),
      if (_error != null) ...[
        const SizedBox(height: 12),
        WhyNote(_error!, icon: Icons.cloud_off_outlined),
      ],
      if (grade != null && !grade.passed) ...[
        const SizedBox(height: 16),
        _Checks(grade: grade),
        const SizedBox(height: 10),
        WhyNote(grade.note, icon: Icons.edit_outlined),
        const SizedBox(height: 8),
        Text(t.tryAgainSentence, style: LexiText.ui(p.muted, size: 13)),
        // After a first attempt, a model sentence (the server refuses it back).
        if (theme.example.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(t.oneWayToSay.toUpperCase(), style: LexiText.label(p.muted, size: 11)),
          const SizedBox(height: 6),
          Text(theme.example, style: LexiText.quote(p.inkSoft, size: 17)),
        ],
      ],
    ];
  }
}

class _Checks extends StatelessWidget {
  const _Checks({required this.grade});
  final Grade grade;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    // Without the word nothing else was judged: show only that.
    final checks = grade.checks['word'] == false ? {'word': false} : grade.checks;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final MapEntry(:key, :value) in checks.entries)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: value ? p.viridian.withValues(alpha: 0.10) : p.vermilion.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(value ? Icons.check : Icons.close, size: 15, color: value ? p.viridian : p.vermilion),
                const SizedBox(width: 4),
                Text(t.checkName(key), style: LexiText.ui(p.ink, size: 13)),
              ],
            ),
          ),
      ],
    );
  }
}

class _Done extends StatelessWidget {
  const _Done({required this.grade, required this.entry, required this.sentence});
  final Grade grade;
  final WordEntry entry;
  final String sentence;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
      children: [
        Icon(Icons.brush_outlined, size: 40, color: p.ultramarine),
        const SizedBox(height: 16),
        Text(t.sittingDone, style: LexiText.title(p.ink, size: 34)),
        const SizedBox(height: 6),
        Text(t.sittingDoneBody, style: LexiText.definition(p.inkSoft, size: 19)),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('“$sentence”', style: LexiText.quote(p.ink, size: 19)),
              const SizedBox(height: 10),
              Text(grade.note, style: LexiText.ui(p.inkSoft, size: 14)),
            ],
          ),
        ),
        const SizedBox(height: 28),
        FilledButton.icon(
          onPressed: () => context.go('/atelier'),
          icon: const Icon(Icons.brush_outlined, size: 20),
          label: Text(t.seeItBrushIn),
        ),
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.busy, required this.onRetry});
  final bool busy;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(busy ? t.aiBusy : t.exercisesError, style: LexiText.definition(p.ink), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onRetry, child: Text(t.retry)),
        ],
      ),
    );
  }
}

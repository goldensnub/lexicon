import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/l10n.dart';
import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../../core/day_key.dart';
import '../../atelier/application/hub_stats.dart';
import '../../painting/application/gallery.dart';
import '../../painting/presentation/painting_canvas.dart';
import '../../painting/presentation/painting_card.dart';
import '../../words/domain/word_entry.dart';
import '../application/practice_providers.dart';
import '../data/exercise_api.dart';
import '../data/practice_repository.dart';
import '../domain/exercises.dart';
import '../domain/quiz.dart';
import 'choice_card.dart';

/// The weekly quiz of the week starting [week]: rounds on the week's words,
/// then a caption for the painting; passing reveals who painted it.
class QuizScreen extends ConsumerWidget {
  const QuizScreen({super.key, required this.week});
  final DayKey week;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final entry = ref.watch(galleryProvider).value?.where((w) => w.weekStart == week).firstOrNull;
    final langs = {for (final s in entry?.sittings ?? const <Sitting>[]) s.lang};
    final pools = {for (final l in langs) l: ref.watch(poolsProvider(l)).value};

    Widget body;
    if (entry == null || pools.values.any((v) => v == null)) {
      body = const Center(child: CircularProgressIndicator.adaptive());
    } else {
      final seen = <String>{};
      final words = [
        for (final s in entry.sittings)
          if (seen.add('${s.lang.name}:${s.word}'))
            if (pools[s.lang]!.lookup(s.word) case final e?) QuizWord(e, s.sentence),
      ];
      body = _Quiz(week: entry, words: words);
    }
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          icon: const Icon(Icons.close),
          onPressed: () => context.pop(),
        ),
        title: Text(t.quizTitle, style: LexiText.ui(p.ink, size: 16, weight: FontWeight.w600)),
      ),
      body: body,
    );
  }
}

enum _Phase { intro, rounds, caption, reveal }

class _Quiz extends ConsumerStatefulWidget {
  const _Quiz({required this.week, required this.words});
  final GalleryWeek week;
  final List<QuizWord> words;

  @override
  ConsumerState<_Quiz> createState() => _QuizState();
}

class _QuizState extends ConsumerState<_Quiz> {
  late _Phase _phase = widget.week.signed ? _Phase.reveal : _Phase.intro;
  int _seed = 0;
  late Quiz _quiz = buildQuiz(widget.words, seed: _seed);
  int _round = 0;

  // Fill rounds.
  int _question = 0;
  final Set<int> _wrong = {};
  bool _solved = false;
  int _mistakes = 0;
  bool _failed = false;

  // Match round.
  int? _selectedWord;
  final Map<int, int> _matched = {}; // word → definition
  int? _flash; // definition just picked wrongly

  // Caption.
  final _caption = TextEditingController();
  Grade? _grade;
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  List<QuizRoundKind> get _rounds => _quiz.rounds;

  void _resetRound() {
    _question = 0;
    _wrong.clear();
    _solved = false;
    _mistakes = 0;
    _failed = false;
    _selectedWord = null;
    _matched.clear();
    _flash = null;
  }

  void _endRound() => setState(() {
        if (_mistakes > maxMistakesPerRound) {
          _failed = true;
          return;
        }
        _resetRound();
        if (++_round >= _rounds.length) _phase = _Phase.caption;
      });

  void _retryRound() => setState(() {
        _quiz = buildQuiz(widget.words, seed: ++_seed);
        _resetRound();
      });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final steps = _rounds.length + 1;
    final children = switch (_phase) {
      _Phase.intro => _intro(),
      _Phase.rounds => _failed ? _failedRound() : _roundBody(_rounds[_round]),
      _Phase.caption => _captionBody(),
      _Phase.reveal => _reveal(),
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 40),
      children: [
        if (_phase == _Phase.rounds || _phase == _Phase.caption) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  '${t.roundOf(_phase == _Phase.caption ? steps : _round + 1, steps)} · '
                          '${t.quizRound(_phase == _Phase.caption ? 'caption' : _rounds[_round].name)}'
                      .toUpperCase(),
                  style: LexiText.label(p.muted),
                ),
              ),
              StepDots(count: steps, done: _phase == _Phase.caption ? steps - 1 : _round),
            ],
          ),
          const SizedBox(height: 16),
        ],
        ...children,
      ],
    );
  }

  List<Widget> _intro() {
    final p = Palette.of(context);
    final t = L10n.of(context);
    return [
      PaintingSheet(child: PaintingCanvas(painting: widget.week.painting, painted: widget.week.painted)),
      const SizedBox(height: 20),
      Text(t.quizTitle, style: LexiText.title(p.ink, size: 34)),
      const SizedBox(height: 8),
      Text(t.quizIntro, style: LexiText.definition(p.inkSoft, size: 19)),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final w in widget.words)
            Chip(label: Text(w.entry.word, style: LexiText.ui(p.ink, size: 14, weight: FontWeight.w600))),
        ],
      ),
      const SizedBox(height: 24),
      FilledButton(onPressed: () => setState(() => _phase = _Phase.rounds), child: Text(t.begin)),
    ];
  }

  List<Widget> _failedRound() {
    final p = Palette.of(context);
    final t = L10n.of(context);
    return [
      Text(t.roundFailed, style: LexiText.title(p.ink, size: 24)),
      const SizedBox(height: 20),
      FilledButton(onPressed: _retryRound, child: Text(t.retry)),
    ];
  }

  List<Widget> _roundBody(QuizRoundKind kind) => switch (kind) {
        QuizRoundKind.quote => _fill(_quiz.quotes),
        QuizRoundKind.yours => _fill(_quiz.yours),
        QuizRoundKind.match => _match(_quiz.match),
      };

  List<Widget> _fill(List<FillQuestion> questions) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final q = questions[_question];
    return [
      Text(t.fillPrompt, style: LexiText.label(p.muted)),
      const SizedBox(height: 10),
      Text(q.prompt, style: LexiText.quote(p.ink, size: 21)),
      if (q.source != null) ...[
        const SizedBox(height: 6),
        Text('— ${q.source}', style: LexiText.ui(p.muted, size: 12)),
      ],
      const SizedBox(height: 18),
      for (var i = 0; i < q.options.length; i++) ...[
        ChoiceCard(
          text: q.options[i],
          serif: false,
          state: _solved && i == q.answer
              ? ChoiceState.right
              : _wrong.contains(i)
                  ? ChoiceState.wrong
                  : ChoiceState.idle,
          onTap: _solved || _wrong.contains(i)
              ? null
              : () => setState(() {
                    if (i == q.answer) {
                      _solved = true;
                    } else {
                      _wrong.add(i);
                      _mistakes++;
                    }
                  }),
        ),
        const SizedBox(height: 10),
      ],
      if (_solved) ...[
        const SizedBox(height: 10),
        FilledButton(
          onPressed: () {
            if (_question + 1 < questions.length) {
              setState(() {
                _question++;
                _wrong.clear();
                _solved = false;
              });
            } else {
              _endRound();
            }
          },
          child: Text(t.continueLabel),
        ),
      ],
    ];
  }

  List<Widget> _match(MatchRound m) {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final done = _matched.length == m.words.length;
    return [
      Text(t.matchPrompt, style: LexiText.title(p.ink, size: 22)),
      const SizedBox(height: 14),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < m.words.length; i++)
            ChoiceChip(
              label: Text(m.words[i]),
              selected: _selectedWord == i,
              onSelected: _matched.containsKey(i) ? null : (on) => setState(() => _selectedWord = on ? i : null),
              avatar: _matched.containsKey(i) ? Icon(Icons.check, size: 16, color: p.viridian) : null,
            ),
        ],
      ),
      const SizedBox(height: 16),
      for (var d = 0; d < m.definitions.length; d++) ...[
        ChoiceCard(
          text: m.definitions[d],
          serif: false,
          label: _matched.entries.where((e) => e.value == d).map((e) => m.words[e.key]).firstOrNull,
          state: _matched.containsValue(d)
              ? ChoiceState.right
              : _flash == d
                  ? ChoiceState.wrong
                  : ChoiceState.idle,
          onTap: _matched.containsValue(d) || _selectedWord == null
              ? null
              : () => setState(() {
                    final w = _selectedWord!;
                    if (m.pairs[w] == d) {
                      _matched[w] = d;
                      _selectedWord = null;
                      _flash = null;
                    } else {
                      _flash = d;
                      _mistakes++;
                    }
                  }),
        ),
        const SizedBox(height: 10),
      ],
      if (done) ...[
        const SizedBox(height: 10),
        FilledButton(onPressed: _endRound, child: Text(t.continueLabel)),
      ],
    ];
  }

  List<Widget> _captionBody() {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final grade = _grade;
    return [
      PaintingSheet(child: PaintingCanvas(painting: widget.week.painting, painted: widget.week.painted)),
      const SizedBox(height: 18),
      Text(t.captionPrompt, style: LexiText.title(p.ink, size: 22)),
      const SizedBox(height: 12),
      TextField(
        controller: _caption,
        minLines: 2,
        maxLines: 4,
        maxLength: 280,
        textCapitalization: TextCapitalization.sentences,
        style: LexiText.quote(p.ink, size: 19),
        decoration: InputDecoration(
          hintText: t.captionHint,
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
        onPressed: _caption.text.trim().isEmpty || _checking ? null : _checkCaption,
        child: _checking
            ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(t.signThePainting),
      ),
      if (_error != null) ...[const SizedBox(height: 12), WhyNote(_error!, icon: Icons.cloud_off_outlined)],
      if (grade != null && !grade.passed) ...[const SizedBox(height: 12), WhyNote(grade.note, icon: Icons.edit_outlined)],
    ];
  }

  Future<void> _checkCaption() async {
    final t = L10n.of(context);
    // Grade in the language most of the week's words belong to.
    final counts = <WordLang, int>{};
    for (final w in widget.words) {
      counts[w.entry.lang] = (counts[w.entry.lang] ?? 0) + 1;
    }
    final lang = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    final words = [for (final w in widget.words) if (w.entry.lang == lang) w.entry.word];
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final grade = await ref.read(exerciseApiProvider).caption(lang, words,
          paintingTitle: widget.week.painting.title, medium: widget.week.painting.medium, caption: _caption.text.trim());
      if (!mounted) return;
      setState(() => _grade = grade);
      if (grade.passed) {
        await ref.read(practiceRepositoryProvider).sign(Signature(
              weekStart: widget.week.weekStart,
              word: grade.word ?? words.first,
              caption: _caption.text.trim(),
            ));
        ref.invalidate(activityRevisionProvider);
        if (mounted) setState(() => _phase = _Phase.reveal);
      }
    } on ExerciseApiException catch (e) {
      if (mounted) setState(() => _error = e.busy ? t.aiBusy : t.exercisesError);
    } catch (_) {
      if (mounted) setState(() => _error = t.exercisesError);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  List<Widget> _reveal() {
    final p = Palette.of(context);
    final t = L10n.of(context);
    final painting = widget.week.painting;
    final caption = widget.week.signature?.caption ?? _caption.text.trim();
    return [
      PaintingSheet(child: PaintingCanvas(painting: painting, painted: widget.week.painted)),
      const SizedBox(height: 20),
      Text(t.revealTitle.toUpperCase(), style: LexiText.label(p.gold)),
      const SizedBox(height: 10),
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 1400),
        curve: Curves.easeOut,
        builder: (context, v, child) => Opacity(
          opacity: v,
          child: Transform.translate(offset: Offset(0, 8 * (1 - v)), child: child),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(painting.title, style: LexiText.quote(p.ink, size: 28)),
            const SizedBox(height: 4),
            Text([painting.artist, if (painting.date.isNotEmpty) painting.date].join(' · '),
                style: LexiText.ui(p.inkSoft, size: 15)),
            const SizedBox(height: 16),
            if (caption.isNotEmpty) ...[
              Text(t.yourCaption.toUpperCase(), style: LexiText.label(p.muted, size: 11)),
              const SizedBox(height: 4),
              Text('“$caption”', style: LexiText.quote(p.inkSoft, size: 18)),
              const SizedBox(height: 16),
            ],
            Text(painting.credit, style: LexiText.ui(p.muted, size: 12)),
          ],
        ),
      ),
      const SizedBox(height: 28),
      FilledButton(onPressed: () => context.pop(), child: Text(t.done)),
    ];
  }
}

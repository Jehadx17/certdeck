import 'package:certdeck/cards.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:certdeck/api.dart' show budgetMessage;
import 'package:certdeck/logic.dart';
import 'package:certdeck/study.dart' show Session;
import 'package:certdeck/widgets.dart' show clozeBack, clozeFront, isolateRuns;
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('unseen cards keep a share of the session even with a long backlog', () {
    final due = [for (var i = 0; i < 100; i++) {'id': 'd$i', 'fsrs': {'state': 2}}];
    final fresh = [for (var i = 0; i < 20; i++) {'id': 'n$i'}];
    final q = mixByTime(due, fresh, 10, 30); // 600 s: 50% = 300 s -> 5 new cards (60 s each), then 10 reviews
    expect(q.where(isNew).length, 5);
    expect(q.length, 5 + 10);
    expect(q.take(6).map(isNew), [true, true, false, true, true, false]); // two new, then a review
    expect(mixByTime(due.take(2).toList(), fresh, 10, 30).where(isNew).length, 9); // few reviews: the time goes to new cards
    expect(mixByTime(due, [], 10, 30).length, 20);
    expect(mixByTime([], fresh, 10, 30).length, 10); // nothing due: new cards get the whole session
  });

  test('a session is capped to its minutes, new cards cost double, at least one card always fits', () {
    final old = {'id': 'o', 'fsrs': {'state': 2}};
    final fresh = {'id': 'n'}; // no fsrs: new
    final q = [old, old, fresh, old, old];
    expect(capByTime(q, 1, 30).length, 2); // 30 + 30 = 60 s
    expect(capByTime([fresh, old], 1, 30).length, 1); // the new card costs 60 s
    expect(capByTime([fresh], 1, 600).length, 1);
    expect(capByTime(q, 60, 30).length, 5);
  });

  test('calibration counts Sure answers and the right ones', () {
    final s = sureStats([(Conf.sure, true), (Conf.sure, false), (Conf.guess, true), (Conf.sure, true)]);
    expect((s.sure, s.sureRight), (3, 2));
  });

  test('goal shifts retention, new learners study new cards first', () {
    expect(goalRetentionAdj('pass'), lessThan(0));
    expect(goalRetentionAdj('top'), greaterThan(0));
    expect(goalRetentionAdj(null), 0);
    App.settings = {...defaultSettings, 'expertise': 'new'};
    expect(studyFirst({'id': 'n'}), isTrue);
    expect(studyFirst({'id': 'o', 'fsrs': {'state': 2}}), isFalse);
    App.settings = {...defaultSettings, 'expertise': 'know'};
    expect(studyFirst({'id': 'n'}), isFalse);
    App.settings = {...defaultSettings};
  });

  test('the student pick beats the autopilot until its next update', () {
    App.role = 'student';
    App.settings = {...defaultSettings, 'session_minutes': 10};
    App.autopilot = {'session_minutes': 5, 'updated_at': 2000};
    expect(App.sessionMinutes, 5);
    App.settings['session_minutes_set_at'] = 3000;
    expect(App.sessionMinutes, 10);
    App.autopilot = {'session_minutes': 15, 'updated_at': 4000};
    expect(App.sessionMinutes, 15);
    App.role = 'owner';
    App.autopilot = {};
    App.settings = {...defaultSettings};
  });

  test('confidence → FSRS rating', () {
    expect(ratingFor(Conf.sure, false), fsrs.Rating.again);
    expect(ratingFor(Conf.guess, true), fsrs.Rating.hard);
    expect(ratingFor(Conf.unsure, true), fsrs.Rating.hard);
    expect(ratingFor(Conf.sure, true), fsrs.Rating.good);
    expect(ratingFor(Conf.sure, true), fsrs.Rating.good);
    expect(ratingFor(Conf.unsure, true, learning: true), fsrs.Rating.good);
    expect(ratingFor(Conf.guess, false, learning: true), fsrs.Rating.again);
    expect(ratingFor(Conf.sure, true, mastered: true), fsrs.Rating.easy);
    expect(ratingFor(Conf.sure, true, learning: true, mastered: true), fsrs.Rating.good);
    expect(ratingFor(Conf.unsure, true, mastered: true), fsrs.Rating.hard);
    expect(ratingFor(Conf.sure, false, mastered: true), fsrs.Rating.again);
  });

  test('lenient typed matching', () {
    expect(lenientMatch('AWS STS assume_role', ['aws sts assume-role']), isTrue);
    expect(lenientMatch('`kubectl get pods`.', ['kubectl get pods']), isTrue);
    expect(lenientMatch('kubectl get pod', ['kubectl get pods']), isTrue); // 1 typo
    expect(lenientMatch('generate data key without plaintext', ['GenerateDataKeyWithoutPlaintext']), isTrue);
    expect(lenientMatch('s4', ['s3']), isFalse); // short answers must be exact
    expect(lenientMatch('dynamodb', ['aws sts assume-role']), isFalse);
  });

  test('weighted new-card interleave follows exam weights', () {
    final cert = {
      'id': 'X',
      'domains': [
        {'id': '1', 'weight': .75},
        {'id': '2', 'weight': .25}
      ]
    };
    final cards = [
      for (var i = 0; i < 40; i++)
        {
          'id': '$i',
          'created_at': i,
          'certs': {'X': i.isEven ? '1' : '2'}
        }
    ];
    final firstEight = orderNew(cards, cert).take(8).map((c) => (c['certs'] as Map)['X']).toList();
    expect(firstEight.where((d) => d == '1').length, 6);
  });

  test('cards of topics studied today come first, most important first, and none go missing', () {
    final cert = {
      'id': 'X',
      'domains': [
        {'id': '1', 'weight': 1}
      ]
    };
    final cards = [
      for (var i = 0; i < 10; i++)
        {
          'id': '$i',
          'created_at': i,
          'certs': {'X': '1'},
          'tags': [i < 3 ? 's3' : 'vpc']
        }
    ];
    final q = orderNew(cards, cert, studied: {'s3'}, importance: {'2': 9, '0': 7});
    expect(q.take(3).map((c) => c['id']), ['2', '0', '1']);
    expect(q.map((c) => c['id']).toSet().length, 10);
    expect(orderNew(cards, cert).first['id'], '0'); // nothing studied: the old order
  });

  test('today\'s topics take turns; unseen cards of other topics go most important first', () {
    final cert = {
      'id': 'X',
      'domains': [
        {'id': '1', 'weight': 1}
      ]
    };
    Map<String, dynamic> card(String id, String tag) => {'id': id, 'created_at': int.parse(id), 'certs': {'X': '1'}, 'tags': [tag]};
    final cards = [card('1', 's3'), card('2', 's3'), card('3', 's3'), card('4', 'sqs'), card('5', 'sqs'), card('6', 'vpc'), card('7', 'vpc')];
    final q = orderNew(cards, cert, studied: {'s3', 'sqs'}, importance: {'3': 9, '5': 8, '7': 9});
    expect(q.take(5).map((c) => c['id']), ['3', '5', '1', '4', '2']); // s3, sqs, s3, sqs, s3: most important first in each
    expect(q.skip(5).map((c) => c['id']), ['7', '6']); // not studied: importance beats age
  });

  test('cards added since yesterday come first without picking a topic', () {
    final cert = {
      'id': 'X',
      'domains': [
        {'id': '1', 'weight': 1}
      ]
    };
    final cards = [
      {'id': 'old', 'created_at': 1, 'certs': {'X': '1'}, 'tags': ['s3']},
      {'id': 'yesterday', 'created_at': startOfToday() - 3600000, 'certs': {'X': '1'}, 'tags': ['ecs']},
    ];
    expect(orderNew(cards, cert, importance: {'old': 9}).map((c) => c['id']), ['yesterday', 'old']);
    expect(studiedToday(cards[0], {}), false);
  });

  test('a miss raises priority up to 2; Sure+correct twice in a row lowers it down to 0', () {
    expect(priorityAfter(0, correct: false, sureStreak: 0), 1);
    expect(priorityAfter(2, correct: false, sureStreak: 0), 2);
    expect(priorityAfter(2, correct: true, sureStreak: 1), 2); // one right answer is not enough
    expect(priorityAfter(2, correct: true, sureStreak: 2), 1);
    expect(priorityAfter(0, correct: true, sureStreak: 5), 0);
    expect(priorityAfter(-2, correct: true, sureStreak: 5), -2); // the coach's demotion stays
  });

  test('list titles: LaTeX as readable text, cloze answers, no Markdown marks', () {
    expect(plain(r'Evaluate $\int\frac{e^x}{1+e^{2x}}\,dx$.'), 'Evaluate ∫eˣ/(1+e²ˣ) dx.');
    expect(plain(r'$$\int_0^3 x^2\,dx$$'), '∫₀³ x² dx');
    expect(plain('The **default** {{constructor::kind}}'), 'The default constructor');
    expect(plain('my_var stays'), 'my_var stays');
  });

  test('mixed Arabic/English: runs of the other script are isolated, code and math untouched', () {
    const lri = '\u2066', rli = '\u2067', pdi = '\u2069';
    final ar = isolateRuns('المتغيرات الثابتة (static) مشتركة — one copy per class.', rtl: true);
    expect(ar, contains('(${lri}static$pdi)')); // brackets stay outside the isolate and pair up
    expect(ar, contains('${lri}one copy per class$pdi.'));
    final en = isolateRuns('`count` is **static** (المتغير الثابت مشترك بين جميع الكائنات), see \$x^2\$.', rtl: false);
    expect(en, startsWith('`count` is **static** ('));
    expect(en, contains('($rliالمتغير الثابت مشترك بين جميع الكائنات$pdi)'));
    expect(en, contains('\$x^2\$')); // math unchanged in an LTR paragraph
    expect(isolateRuns('ارجع إلى [الرابط](https://example.com/a_b)', rtl: true), contains('$lri[الرابط](https://example.com/a_b)$pdi'));
    // A cloze inside the English phrase stays inside the same unit; a fully wrapped term keeps its markers outside.
    final cloze = isolateRuns('المتغيرات الثابتة (‹**static**›) بين الكائنات — one copy per ‹**class**›.', rtl: true);
    expect(cloze, contains('${lri}one copy per ‹**class**›$pdi.'));
    expect(cloze, contains('(‹**${lri}static$pdi**›)'));
    expect(isolateRuns('يُعتنى بـ[**shared / separate?**]', rtl: true), contains('[**${lri}shared / separate?$pdi**]'));
    // Still valid Markdown: the bold survives the isolates.
    expect(md.markdownToHtml(isolateRuns('**قراءة الالتقاط (Scanning)**', rtl: true)), contains('<strong>'));
  });

  test('cloze blanks inside inline code', () {
    expect(clozeBack('set `{{WaitTimeSeconds}}` to {{20}}'), 'set ‹`WaitTimeSeconds`› to ‹20›');
    expect(clozeFront('set `{{WaitTimeSeconds::param}}`'), 'set ‹param›');
    expect(clozeFront('from {{0}} up'), matches(RegExp('^from ‹\u2007+› up\$')));
  });

  test('the budget refusal reads in Arabic with its amounts', () {
    const server = r'Monthly AI budget reached: $0.12 of $8.55 left, this needs about $0.25. Studying still works.';
    App.settings['lang'] = 'ar';
    final ar = budgetMessage(server);
    expect(ar, contains('\u20680.12\u2069'));
    expect(ar, contains('\u20688.55\u2069'));
    expect(ar, contains('\u20680.25\u2069'));
    expect(ar, isNot(contains('Monthly')));
    App.settings['lang'] = 'en';
    expect(budgetMessage(server), 'Monthly AI budget reached: \$\u20680.12\u2069 of \$\u20688.55\u2069 left. This needs about \$\u20680.25\u2069. Studying still works.');
    expect(budgetMessage('something else'), 'something else');
  });

  test('card versions take turns, scheduling fields stay on the original', () {
    final card = {'id': 'c1', 'type': 'cloze', 'question': 'orig', 'fsrs': {'due': 5}, 'option_explanations': ['x'], 'answer_images': ['i']};
    final vs = [{'type': 'mcq', 'question': 'v2', 'options': ['a', 'b'], 'correct': [1]}, {'type': 'mcq', 'question': 'v3'}];
    final seen = <String>[];
    for (var n = 0; n < 4; n++) {
      final (i, shown) = pickVersion(card, vs);
      seen.add(shown['question'] as String);
      expect(shown['id'], 'c1');
      expect(shown['fsrs'], {'due': 5});
      if (i > 0) expect([shown['option_explanations'], shown['answer_images']], [null, null]);
      card['ver'] = i;
    }
    expect(seen, ['orig', 'v2', 'v3', 'orig']);
    expect(pickVersion({'id': 'x', 'ver': 2}, []).$2['id'], 'x');
  });

  test('rewriteOnly skips the original, and falls back to it with no versions', () {
    final card = {'id': 'a', 'ver': 2, 'question': 'orig'};
    final vs = [{'question': 'v1'}, {'question': 'v2'}];
    expect(pickVersion(card, vs, rewriteOnly: true).$1, 1);
    expect(pickVersion({'id': 'a', 'ver': 0}, vs, rewriteOnly: true).$1, 1);
    expect(pickVersion(card, const [], rewriteOnly: true).$1, 0);
  });

  test('stats count answering time per day, per confidence and per session', () {
    final today = DateTime(2026, 10, 24).millisecondsSinceEpoch, h = 3600000;
    Map<String, dynamic> r(int ts, int ms, String conf, bool ok) => {'card_id': 'c', 'ts': ts, 'duration_ms': ms, 'confidence': conf, 'correct': ok};
    final reviews = [
      r(today + h, 30000, 'sure', true),
      r(today + h + 60000, 50000, 'sure', true),
      r(today + h + 120000, 1000, 'guess', false), // under 2 s: no time, still a card in the session
      r(today - 20 * h, 60000, 'guess', false), // yesterday
    ];
    final sessions = [
      {'started_at': today + h - 1000, 'ended_at': today + h + 200000},
      {'started_at': today - 21 * h, 'ended_at': today - 19 * h},
      {'started_at': today + 5 * h, 'ended_at': today + 6 * h}, // no answers of this cert: dropped
    ];
    final s = studyStats(reviews, sessions, today: today, days: 3);
    expect(s.todayMs, 80000);
    expect(s.todayCards, 2);
    expect(s.todayAnswered, 3);
    expect(s.perDayMs, [0, 60000, 80000]);
    expect(s.avgMsByConf, {('sure', true): 40000, ('guess', false): 60000});
    expect([for (final x in s.sessions) (x.ms, x.cards)], [(80000, 3), (60000, 1)]);
  });

  test('new cards rank by importance plus topic miss rate, unseen only', () {
    Map<String, dynamic> card(String id, String tag, {bool seen = false, bool suspended = false}) => {
          'id': id,
          'tags': [tag],
          'created_at': int.parse(id),
          if (seen) 'fsrs': {'state': 2, 'due': 0},
          'suspended': suspended,
        };
    Map<String, dynamic> answer(String id, bool ok) => {'card_id': id, 'correct': ok};
    final cards = [
      card('1', 'iam'), // 8, never missed: 8
      card('2', 's3'), // 7, s3 missed 2 of 4: 7 + 1.5
      card('3', 'vpc'), // 7, vpc missed 3 of 3, under 4 answers: 7
      card('4', 'other'), // unrated: 5
      card('5', 'other'), // same score, created later
      card('6', 's3', seen: true),
      card('7', 'vpc', seen: true),
      card('8', 'iam', seen: true),
      card('9', 's3', suspended: true),
    ];
    final q = rankNew(cards, [
      answer('6', false), answer('6', false), answer('6', true), answer('6', true),
      answer('7', false), answer('7', false), answer('7', false),
      answer('8', true), answer('8', true), answer('8', true), answer('8', true),
    ], {'1': 8, '2': 7, '3': 7});
    expect(q.map((c) => c['id']), ['2', '1', '3', '4', '5']);
  });

  test('new-cards-only session brings a card back only when wrong or not Sure', () {
    Map<String, dynamic> card(String id) => {'id': id};
    final s = Session([card('right-sure'), card('wrong'), card('right-unsure'), card('right-guess')], unsureOnly: true);
    final answers = {
      'right-sure': (1.0, Conf.sure), // right + Sure → gone this session
      'wrong': (0.0, Conf.sure), // mistaken → comes back
      'right-unsure': (1.0, Conf.unsure), // right but not Sure → comes back
      'right-guess': (1.0, Conf.guess), // right but guessing → comes back
    };
    final seenOnce = <String>{}, cameBack = <String>{};
    for (var c = s.next(); c != null; c = s.next()) {
      final id = c['id'] as String;
      if (!seenOnce.add(id)) {
        cameBack.add(id); // already answered once; this is the in-session re-queue
        continue;
      }
      final (score, conf) = answers[id]!;
      s.answered(c, score, conf: conf);
    }
    expect(cameBack, {'wrong', 'right-unsure', 'right-guess'});
  });

  test('right + Sure in new cards only skips the learning step: straight to review, not today', () {
    final s = fsrs.Scheduler(desiredRetention: .9, enableFuzzing: false);
    final now = DateTime.now().toUtc();
    final fresh = fsrs.Card(cardId: 0, due: now);
    final normal = s.reviewCard(fresh, fsrs.Rating.good, reviewDateTime: now).card;
    expect(normal.state, fsrs.State.learning); // the 10-min step the button now skips
    final skipped = withoutSteps(s).reviewCard(fresh, fsrs.Rating.good, reviewDateTime: now).card;
    expect(skipped.state, fsrs.State.review);
    expect(skipped.due.difference(now).inHours, greaterThanOrEqualTo(24));
    // Missed first, then right + Sure when it came back: also leaves learning.
    final missed = s.reviewCard(fresh, fsrs.Rating.again, reviewDateTime: now).card;
    final later = now.add(const Duration(minutes: 2));
    final back = withoutSteps(s).reviewCard(missed, fsrs.Rating.good, reviewDateTime: later).card;
    expect(back.state, fsrs.State.review);
    // ignore: avoid_print
    print('right+Sure: ${skipped.due.difference(now).inHours} h; missed then right+Sure: ${back.due.difference(later).inHours} h');
  });
}

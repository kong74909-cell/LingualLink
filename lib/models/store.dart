part of '../demo.dart';

enum PageId {
  welcome,
  login,
  setup,
  home,
  match,
  learn,
  progress,
  profile,
  preferences,
  search,
  found,
  call,
  mission,
  summary,
  adminLogin,
  overview,
  users,
  missions,
  reports,
  settings,
}

const learnerTabs = [
  PageId.home,
  PageId.match,
  PageId.learn,
  PageId.progress,
  PageId.profile,
];
const adminTabs = [
  PageId.overview,
  PageId.users,
  PageId.missions,
  PageId.reports,
];
const languages = [
  'Japanese',
  'Korean',
  'Spanish',
  'French',
  'Mandarin',
  'German',
];
const levels = ['Beginner', 'Intermediate', 'Advanced'];
const exchanges = ['One-way practice', 'Mutual exchange', 'Fellow learner'];
const friends = ['Haruto', 'Yui', 'Kenji'];

class Member {
  String name, email, language, role;
  bool suspended;
  Member(
    this.name,
    this.email,
    this.language, [
    this.role = 'Learner',
    this.suspended = false,
  ]);
}

class Report {
  final String title, details, priority;
  Report(this.title, this.details, this.priority);
}

typedef Word = (String, String, String);
const food = [
  ('注文', 'chūmon', 'order'),
  ('おすすめ', 'osusume', 'recommendation'),
  ('お会計', 'okaikei', 'the bill'),
  ('美味しい', 'oishii', 'delicious'),
];
const travel = [
  ('駅', 'eki', 'station'),
  ('右', 'migi', 'right'),
  ('左', 'hidari', 'left'),
];

class Mission {
  String title, level;
  int minutes;
  bool published, deck;
  List<String> goals, questions;
  List<Word> words;
  final checked = <int>{};
  bool goalsEdited = false;
  Mission(
    this.title,
    this.minutes,
    this.goals,
    this.questions,
    this.words, {
    this.level = 'Beginner',
    this.published = true,
    this.deck = false,
  });
}

class Store extends ChangeNotifier {
  Offset gazeDirection = Offset.zero;
  final pointer = ValueNotifier(Offset.zero);
  PageId page = PageId.welcome,
      setupFrom = PageId.welcome,
      missionFrom = PageId.learn,
      matchFrom = PageId.match;
  bool get admin => page.index >= PageId.adminLogin.index;
  PageId? get backPage => switch (page) {
    PageId.welcome => null,
    PageId.login || PageId.adminLogin || PageId.home => PageId.welcome,
    PageId.setup => setupFrom,
    PageId.preferences => PageId.match,
    PageId.search || PageId.found => matchFrom,
    PageId.mission => missionFrom,
    PageId.call => PageId.summary,
    PageId.overview => PageId.adminLogin,
    _ => admin ? PageId.overview : PageId.home,
  };
  void go(PageId p) {
    if (inCall && p != PageId.call && p != PageId.mission) watch.stop();
    if (p == PageId.summary) completed.add(current);
    page = p;
    update();
  }

  void back() {
    if (page == PageId.call) {
      endCall();
    } else if (backPage != null) {
      go(backPage!);
    }
  }

  String language = 'Japanese',
      level = 'Beginner',
      partnerLevel = 'Fluent',
      exchange = exchanges[1],
      partner = 'Haruto',
      name = 'Aina',
      email = 'aina@university.edu';
  final fluent = {'English', 'Malay'},
      interests = {'Travel', 'Anime', 'Food'},
      topics = {'Food', 'Travel'};
  final invites = <String>{},
      blocked = <String>{},
      completed = <Mission>{},
      saved = <Word>{
        food[1],
        food[3],
        travel.first,
        ('週末', 'shūmatsu', 'weekend'),
      };
  final revealed = <Word>{};
  bool vocabulary = false,
      discoverable = true,
      captions = false,
      mutedMic = false,
      camera = true;
  final messages = <String>[];
  int rating = 0, minutes = 342;
  final history = [
    'Haruto · Today · 10 min',
    'Yui · 2 days ago · 15 min',
    'Kenji · Last week · 8 min',
  ];
  final missions = [
    Mission(
      'Ordering Food at a Restaurant',
      10,
      [
        'Ask for a recommendation',
        'Order one dish and one drink',
        'Ask for the bill',
      ],
      [
        'What would you like to order?',
        'Do you have any recommendations?',
        'How much does this cost?',
      ],
      food,
    ),
    Mission(
      'Asking for Directions',
      8,
      ['Ask where the station is', 'Check the direction', 'Thank your partner'],
      [
        'Where is the station?',
        'Should I turn right?',
        'How long does it take?',
      ],
      travel,
    ),
    Mission(
      'Weekend Plans',
      8,
      ['Describe a hobby', 'Make a plan'],
      ['What do you do on weekends?', 'When are you free?'],
      [('週末', 'shūmatsu', 'weekend')],
      level: 'Intermediate',
    ),
    Mission('Restaurant essentials', 5, [], [], food, deck: true),
    Mission('Getting around', 5, [], [], travel, deck: true, published: false),
  ];
  late Mission current = missions.first;
  Iterable<Mission> get live => missions.where((m) => m.published && !m.deck);
  void openMission(Mission m) {
    missionFrom = page;
    current = m;
    go(PageId.mission);
  }

  final sessionWords = <Word>{};
  final watch = Stopwatch();
  bool english = false;
  bool get inCall => watch.isRunning;
  void startCall() {
    watch
      ..reset()
      ..start();
    english = false;
    mutedMic = false;
    camera = true;
    captions = false;
    rating = 0;
    messages.clear();
    // The reference starts mid-session, with progress on the default mission.
    sessionWords.clear();
    if (current.words == food) {
      sessionWords.addAll([food[1], food[3], ('水', 'mizu', 'water')]);
      saved.addAll(sessionWords);
      if (!current.goalsEdited) current.checked.addAll([0, 1]);
    }
    go(PageId.call);
  }

  void endCall() {
    watch.stop();
    minutes += 10;
    history.insert(0, '$partner · Just now · 10 min');
    go(PageId.summary);
  }

  final settings = {
    'Auto-Matching': true,
    '18+ Verification': true,
    'Call Recording Safety': false,
  };
  final members = [
    Member('Aina Lee', 'aina@university.edu', 'Japanese'),
    Member('Mina Park', 'mina@example.com', 'Korean'),
    Member('Leo Tan', 'leo@example.com', 'Japanese', 'Tutor'),
    Member('Sofia Ruiz', 'sofia@example.com', 'French', 'Learner', true),
    Member('Jin Kim', 'jin@example.com', 'Korean', 'Tutor'),
    Member('Emma Wong', 'emma@example.com', 'Mandarin'),
  ];
  final reports = [
    Report(
      'Unwanted messages',
      'A learner received repeated messages after declining a call.',
      'High',
    ),
    Report(
      'Tutor review',
      'Review flagged for inappropriate language.',
      'Medium',
    ),
    Report(
      'Off-topic promotion',
      'A member shared advertising links during practice.',
      'Medium',
    ),
  ];
  final activity = [
    'Aina completed a mission',
    'Leo Tan joined a call',
    'Mina Park signed up',
  ];
  void update([String? message]) {
    if (message != null) activity.insert(0, message);
    notifyListeners();
  }
}


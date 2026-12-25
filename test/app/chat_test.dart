import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/app/app.dart';
import 'package:lingual_link/core/language/language.dart';
import 'package:lingual_link/core/theme/theme_cubit.dart';
import 'package:lingual_link/core/widgets/brand.dart';
import 'package:lingual_link/features/chat/friend_chat.dart';
import 'package:lingual_link/features/chat/friend_chat_page.dart';
import 'package:lingual_link/features/learn/learn_cubit.dart';
import 'package:lingual_link/features/notifications/push_notifications.dart';
import 'package:lingual_link/features/profile/view/friends_page.dart';
import 'package:lingual_link/features/safety/safety_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_fakes.dart';
import 'fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;
import 'push_test.dart' show FakePushChannel, FakePushRepository;

void main() {
  late FakeChats chats;
  late FriendsSafety safety;
  late FakeLearnRepository learn;
  late FakePushChannel channel;

  // The real font: the test one is far wider than any phone's.
  setUpAll(() {
    final font = File('assets/Inter.ttf').readAsBytesSync();
    return (FontLoader(
      'Inter',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    chats = FakeChats();
    safety = FriendsSafety();
    learn = FakeLearnRepository();
    channel = FakePushChannel();
    safety.api.rows.add(friendRow('f1', 'Naomi Sato', 'Nao'));
  });

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> pumpApp(
    WidgetTester t, {
    Size size = const Size(390, 844),
    PushMessage? launch,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    if (launch != null) channel = FakePushChannel(launch: launch);
    await t.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<LearnRepository>.value(value: learn),
          RepositoryProvider<SafetyRepository>.value(value: safety),
          RepositoryProvider<FriendChatRepository>.value(value: chats),
        ],
        child: LinguaLinkApp(
          auth: FakeAuthRepository(signedInAs: 'user-1'),
          profiles: FakeProfileRepository(profile: completedProfile()),
          theme: ThemeCubit(),
          language: LanguageCubit(),
          push: PushNotifications(channel, FakePushRepository()),
        ),
      ),
    );
    await settle(t);
    // Timers of the pages stop with them.
    addTearDown(() => t.pumpWidget(const SizedBox()));
  }

  Future<void> openFriends(WidgetTester t) async {
    await tapAndSettle(t, key('tab-Profile'));
    await tapAndSettle(t, find.text('Friends & requests'));
  }

  Future<void> openChat(
    WidgetTester t, {
    Size size = const Size(390, 844),
  }) async {
    await pumpApp(t, size: size);
    await openFriends(t);
    await tapAndSettle(t, key('friend-f1'));
    expect(find.byType(FriendChatPage), findsOneWidget);
  }

  Future<void> write(WidgetTester t, String text) async {
    await t.enterText(find.byType(TextField), text);
    await tapAndSettle(t, find.byTooltip('Send'));
  }

  testWidgets('friends show their last message, the newest first', (t) async {
    final now = DateTime.now();
    safety.api.rows
      ..clear()
      ..addAll([
        friendRow('f1', 'Naomi Sato', 'Nao'),
        friendRow(
          'f2',
          'Kenji Ito',
          'Ken',
          text: 'See you!',
          mine: true,
          at: now.subtract(const Duration(days: 400)),
        ),
        friendRow(
          'f3',
          'Aina Rahman',
          'Mochi',
          text: 'Selamat pagi',
          unread: 2,
          at: now,
        ),
        friendRow(
          'f4',
          'Sol Kim',
          'Sol',
          at: now.subtract(const Duration(days: 401)),
        ),
        {'id': 'r', 'state': 'received', 'nickname': 'Mei'},
      ]);
    chats.count = 2;
    await pumpApp(t);
    // On the tab, and beside the friends in Profile.
    expect(find.byType(CountBadge), findsOneWidget);
    expect(
      find.bySemanticsLabel('Profile, tab 5 of 5, 2 unread'),
      findsOneWidget,
    );
    expect(t.getSize(find.byType(CountBadge)).width, lessThan(24));
    await openFriends(t);
    expect(find.text('Selamat pagi'), findsOneWidget);
    expect(find.text('You: See you!'), findsOneWidget);
    expect(find.text('Tap to start chatting'), findsOneWidget);
    expect(find.text("This message can't be read any more."), findsOneWidget);
    double top(String id) => t.getTopLeft(key('friend-$id')).dy;
    expect(top('f3'), lessThan(top('f2')));
    expect(top('f2'), lessThan(top('f4')));
    expect(top('f4'), lessThan(top('f1')));

    // Removing a friend is behind a menu, and says what goes with it.
    await tapAndSettle(
      t,
      find.descendant(of: key('friend-f3'), matching: find.byTooltip('More')),
    );
    await tapAndSettle(t, find.text('Remove friend'));
    expect(find.textContaining('messages will be deleted'), findsOneWidget);
    expect(find.textContaining('You and Aina Rahman'), findsOneWidget);
    // Even while the list is being read again, and with a sign of progress.
    final hold = safety.api.hold = Completer<void>();
    chats.count = 5;
    channel.incoming.add(const PushMessage('friend_message', chat: 'f3'));
    await settle(t);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tapAndSettle(t, find.text('Remove'));
    safety.api.hold = Completer<void>();
    hold.complete();
    await settle(t);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(safety.api.actions, isEmpty);
    final second = safety.api.hold!;
    safety.api.hold = null;
    second.complete();
    await settle(t);
    expect(safety.api.actions, ['friends/f3 remove']);
    expect(find.text('Selamat pagi'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  group('friend requests', () {
    const asked = PushMessage(
      'friend_request',
      title: 'New friend request',
      body: 'Someone you practised with wants to be friends.',
    );
    const accepted = PushMessage(
      'friend_accepted',
      title: 'Friend request accepted',
      body: 'You have a new friend. Say hello!',
    );
    final mei = {
      'id': 'r1',
      'state': 'received',
      'nickname': 'Mei',
      'at': '2026-12-03T10:00:00Z',
    };

    testWidgets('one that arrives is offered, counted and answered', (t) async {
      await pumpApp(t);
      expect(find.byType(CountBadge), findsNothing);
      safety.api.rows.add({...mei});
      chats.requests = 1;
      channel.incoming.add(asked);
      await settle(t);
      expect(find.text('New friend request'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Profile, tab 5 of 5, 1 unread'),
        findsOneWidget,
      );
      await tapAndSettle(t, find.text('View'));
      expect(find.text('Requests · 1'), findsOneWidget);
      expect(find.text('Wants to be friends · 3\u00a0Dec'), findsOneWidget);
      expect(find.textContaining('Mei Lin'), findsNothing);

      chats.requests = 0;
      await tapAndSettle(t, find.text('Accept'));
      expect(find.textContaining('each other’s real names'), findsOneWidget);
      // The friend is there at once, before the list has been read again.
      await t.tap(find.widgetWithText(FilledButton, 'Accept').last);
      final hold = Completer<void>();
      await t.pump();
      safety.api.hold = hold;
      await settle(t);
      expect(safety.api.actions, ['friends/r1 accept']);
      expect(find.text('Requests · 1'), findsNothing);
      expect(find.text('Friends · 2'), findsOneWidget);
      safety.api.hold = null;
      hold.complete();
      await settle(t);
      expect(find.textContaining('Mei Lin'), findsOneWidget);
      await tapAndSettle(t, find.byTooltip('Back'));
      expect(find.byType(CountBadge), findsNothing);
    });

    testWidgets('a rejected one is gone without a question', (t) async {
      safety.api.rows.add({...mei});
      chats.requests = 1;
      await pumpApp(t);
      await tapAndSettle(t, key('tab-Profile'));
      expect(find.text('Requests to answer: 1'), findsOneWidget);
      await tapAndSettle(t, find.text('Friends & requests'));
      await tapAndSettle(t, find.text('Reject'));
      expect(safety.api.actions, ['friends/r1 reject']);
      expect(find.text('Mei'), findsNothing);
      expect(find.text('Friends · 1'), findsOneWidget);
    });

    testWidgets('the member hears that theirs was accepted', (t) async {
      safety.api.rows.add({...mei, 'state': 'sent'});
      await pumpApp(t);
      await openFriends(t);
      expect(find.text('Sent requests · 1'), findsOneWidget);
      expect(find.textContaining('Waiting for an answer'), findsOneWidget);
      expect(find.textContaining('They can see your request'), findsOneWidget);

      // The open page follows, without a banner over it.
      safety.api.rows.last.addAll({
        'state': 'friends',
        'name': 'Mei Lin',
        'new': true,
      });
      chats.accepted = 1;
      channel.incoming.add(accepted);
      await settle(t);
      expect(find.text('Friend request accepted'), findsNothing);
      expect(find.text('Accepted your request. Say hello!'), findsOneWidget);
      expect(key('new-r1'), findsOneWidget);
      expect(find.textContaining('Sent requests'), findsNothing);
      // Newer than the friend without a message.
      expect(
        t.getTopLeft(key('friend-r1')).dy,
        lessThan(t.getTopLeft(key('friend-f1')).dy),
      );
      // Seen, so the badge can go. The mark stays while the page is open.
      expect(safety.api.actions, ['friends/r1 seen']);
      chats.accepted = 0;
      await tapAndSettle(t, find.byTooltip('Refresh'));
      expect(key('new-r1'), findsOneWidget);
      await tapAndSettle(t, find.byTooltip('Back'));
      await tapAndSettle(t, find.text('Friends & requests'));
      expect(key('new-r1'), findsNothing);
      expect(safety.api.actions, hasLength(1));
    });

    testWidgets('a tapped notification opens the friends', (t) async {
      chats.accepted = 1;
      await pumpApp(t, launch: accepted);
      expect(find.byType(FriendsPage), findsOneWidget);
      await tapAndSettle(t, find.byTooltip('Back'));
      await tapAndSettle(t, key('tab-Profile'));
      expect(find.text('Your friend request was accepted'), findsOneWidget);
      channel.taps.add(asked);
      await settle(t);
      expect(find.byType(FriendsPage), findsOneWidget);
    });

    testWidgets('the list stays when it cannot be read again', (t) async {
      safety.api.rows.add({...mei});
      await pumpApp(t);
      await openFriends(t);
      safety.api.down = chatOffline;
      await tapAndSettle(t, find.byTooltip('Refresh'));
      expect(find.text("Can't reach us."), findsOneWidget);
      expect(find.text('Friends · 1'), findsOneWidget);
      await tapAndSettle(t, find.text('Reject'));
      expect(find.text('Requests · 1'), findsOneWidget);
      safety.api.down = null;
      await tapAndSettle(t, find.text('Retry'));
      expect(find.text("Can't reach us."), findsNothing);

      // And it is there at once when the page opens again.
      await tapAndSettle(t, find.byTooltip('Back'));
      final hold = safety.api.hold = Completer<void>();
      await tapAndSettle(t, find.text('Friends & requests'));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Requests · 1'), findsOneWidget);
      hold.complete();
      await settle(t);
    });

    testWidgets('a long list can be searched, an empty one explains', (
      t,
    ) async {
      safety.api.rows.addAll([
        for (var i = 2; i < 9; i++) friendRow('f$i', 'Friend $i', 'Nick $i'),
      ]);
      await pumpApp(t);
      await openFriends(t);
      await t.enterText(find.byType(TextField), ' nAo ');
      await settle(t);
      expect(key('friend-f1'), findsOneWidget);
      expect(key('friend-f2'), findsNothing);
      expect(find.text('Friends · 8'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'zz');
      await settle(t);
      expect(find.text('Nobody by that name.'), findsOneWidget);

      safety.api.rows.clear();
      await tapAndSettle(t, find.byTooltip('Refresh'));
      expect(find.byType(TextField), findsNothing);
      expect(find.text('No friends yet'), findsOneWidget);
      expect(find.textContaining('tap Add friend'), findsOneWidget);
    });
  });

  testWidgets('two friends write to each other', (t) async {
    await openChat(t);
    expect(chats.opened, 'f1');
    expect(find.text('Naomi Sato'), findsOneWidget);
    expect(find.textContaining('Say hello to Naomi Sato!'), findsOneWidget);

    await write(t, '   ');
    expect(chats.sent, isEmpty);
    await write(t, '  Hello Nao!  ');
    expect(chats.sent.single.text, 'Hello Nao!');
    expect(
      chats.sent.single.id,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
    expect(find.text('Hello Nao!'), findsOneWidget);
    expect(find.text('Sending…'), findsNothing);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '');

    chats.add('こんにちは');
    await settle(t);
    expect(find.text('こんにちは'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    // Theirs on the left, below the one of the member on the right.
    final mine = t.getRect(find.text('Hello Nao!'));
    final theirs = t.getRect(find.text('こんにちは'));
    expect(theirs.left, lessThan(mine.left));
    expect(theirs.top, greaterThan(mine.bottom));
    // Everything on the screen was reported as read.
    expect(chats.followed.last, 2);
  });

  testWidgets('a message that fails is sent again under the same id', (
    t,
  ) async {
    await openChat(t);
    chats.down = chatOffline;
    await write(t, 'First');
    await write(t, 'Second');
    expect(find.text('Not sent. Tap to try again.'), findsNWidgets(2));
    expect(chats.talk, isEmpty);
    chats.down = null;
    await tapAndSettle(t, find.text('First'));
    expect(find.text('Not sent. Tap to try again.'), findsOneWidget);
    expect(chats.talk.single.text, 'First');

    // Saved, but the answer got lost: the chat itself brings it back.
    chats.loseAnswers = true;
    await tapAndSettle(t, find.text('Second'));
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('Not sent. Tap to try again.'), findsNothing);
    expect(chats.talk.length, 2);
  });

  testWidgets('a lost connection is shown and comes back by itself', (t) async {
    await openChat(t);
    chats.drop(chatOffline);
    await settle(t);
    expect(find.textContaining('Trying again'), findsOneWidget);
    // It says so at once, also when nobody wrote anything.
    chats.down = null;
    await t.pump(const Duration(seconds: 4));
    await settle(t);
    expect(find.textContaining('Trying again'), findsNothing);
    chats.add('Are you there?');
    await settle(t);
    expect(find.text('Are you there?'), findsOneWidget);

    // A message that gets through ends the waiting as well.
    chats.drop(chatOffline);
    await settle(t);
    expect(find.textContaining('Trying again'), findsOneWidget);
    chats.down = null;
    await write(t, 'Yes!');
    expect(find.textContaining('Trying again'), findsNothing);
  });

  testWidgets('a chat that cannot be opened can be tried again', (t) async {
    await pumpApp(t);
    await openFriends(t);
    chats.down = chatOffline;
    await tapAndSettle(t, key('friend-f1'));
    expect(find.text("Can't reach us."), findsOneWidget);
    chats.down = null;
    await tapAndSettle(t, find.text('Try again'));
    expect(find.textContaining('Say hello'), findsOneWidget);
  });

  testWidgets('a chat ends when the friendship does', (t) async {
    chats.add('Bye');
    await openChat(t);
    chats.drop(chatGone);
    await settle(t);
    expect(find.textContaining('no longer available'), findsOneWidget);
    expect(find.text('Bye'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('More'), findsNothing);
    await t.pageBack();
    await settle(t);
    // Opened again, there is nothing to try.
    await tapAndSettle(t, key('friend-f1'));
    expect(find.textContaining('no longer available'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('older messages load while scrolling up, day by day', (t) async {
    final now = DateTime.now();
    for (var i = 0; i < 120; i++) {
      chats.add(
        'Message $i',
        mine: i.isEven,
        at: now.subtract(Duration(days: (119 - i) ~/ 40)),
      );
    }
    await openChat(t);
    expect(find.text('Message 119'), findsOneWidget);
    for (var i = 0; i < 40 && find.text('Message 0').evaluate().isEmpty; i++) {
      await t.drag(find.byType(ListView), const Offset(0, 500));
      await t.pump(const Duration(milliseconds: 50));
    }
    await settle(t);
    expect(find.text('Message 0'), findsOneWidget);
    expect(find.textContaining('encrypted on our server'), findsOneWidget);
    expect(find.text('Yesterday'), findsNothing);
    await t.scrollUntilVisible(
      find.text('Yesterday'),
      -300,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Message 40'), findsOneWidget);
  });

  testWidgets('nothing counts as read while the app is in the background', (
    t,
  ) async {
    chats.add('One');
    await openChat(t);
    expect(chats.followed, [1]);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    chats.add('Two');
    await settle(t);
    expect(chats.followed, [1]);
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(t);
    expect(find.text('Two'), findsOneWidget);
    expect(chats.followed, [1, 1, 2]);
  });

  testWidgets('a long pressed message becomes a word to learn', (t) async {
    chats
      ..add('注文')
      ..add(null);
    await openChat(t);
    await t.longPress(find.text("This message can't be read any more."));
    await settle(t);
    expect(find.text('Word or phrase'), findsNothing);
    await t.longPress(find.text('注文'));
    await settle(t);
    expect(find.text('Word or phrase'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextFormField, 'Meaning'), 'order');
    await tapAndSettle(t, find.text('Save'));
    expect(learn.data['words'].last['term'], '注文');
  });

  testWidgets('a friend can be reported and blocked from the chat', (t) async {
    await openChat(t);
    await tapAndSettle(t, find.byTooltip('More'));
    await tapAndSettle(t, find.text('Report'));
    expect(find.textContaining("doesn't see your messages"), findsOneWidget);
    await tapAndSettle(t, find.text('Spam or scam'));
    await tapAndSettle(t, find.textContaining('Also block'));
    await tapAndSettle(t, find.text('Send report'));
    expect(safety.reports.single['sessionId'], 'call-1');
    expect(safety.reports.single['block'], false);
    expect(find.byType(FriendChatPage), findsOneWidget);

    await tapAndSettle(t, find.byTooltip('More'));
    await tapAndSettle(t, find.text('Block'));
    expect(find.textContaining('messages are deleted'), findsOneWidget);
    await tapAndSettle(t, find.widgetWithText(TextButton, 'Block'));
    expect(safety.blockedSessions, ['call-1']);
    expect(find.byType(FriendChatPage), findsNothing);
    expect(find.byType(FriendsPage), findsOneWidget);
  });

  group('notifications', () {
    const news = PushMessage(
      'friend_message',
      title: 'New message',
      body: 'A friend sent you a message.',
      chat: 'f1',
    );

    testWidgets('a tap on one opens that chat, and back leads home', (t) async {
      await pumpApp(t);
      channel.taps.add(news);
      await settle(t);
      expect(find.byType(FriendChatPage), findsOneWidget);
      expect(chats.opened, 'f1');
      // Another one for a different friend.
      channel.taps.add(const PushMessage('friend_message', chat: 'f2'));
      await settle(t);
      expect(chats.opened, 'f2');
      expect(find.byType(FriendChatPage), findsOneWidget);
      await t.pageBack();
      await settle(t);
      expect(find.byType(FriendsPage), findsOneWidget);
      await t.pageBack();
      await settle(t);
      expect(find.text('Quick Match'), findsOneWidget);
    });

    testWidgets('the friend shows what was last said when it closes', (
      t,
    ) async {
      safety.api.rows.single.addAll({
        'unread': 1,
        'last': {'text': 'Hi', 'mine': false, 'at': '2026-12-01T10:00:00Z'},
      });
      await pumpApp(t);
      channel.taps.add(news);
      await settle(t);
      await write(t, 'See you!');
      // Reading the list again takes a while.
      final hold = safety.api.hold = Completer<void>();
      await t.pageBack();
      await settle(t);
      expect(find.text('You: See you!'), findsOneWidget);
      expect(find.byType(CountBadge), findsNothing);
      safety.api.rows.single
        ..['unread'] = 0
        ..['last'] = {
          'text': 'Bye!',
          'mine': false,
          'at': '2026-12-01T10:00:00Z',
        };
      hold.complete();
      await settle(t);
      expect(find.text('Bye!'), findsOneWidget);
    });

    testWidgets('the app can start from one', (t) async {
      await pumpApp(t, launch: news);
      expect(find.byType(FriendChatPage), findsOneWidget);
    });

    testWidgets('while the app is open they show over the tabs only', (
      t,
    ) async {
      await pumpApp(t);
      expect(find.byType(CountBadge), findsNothing);
      chats.count = 1;
      channel.incoming.add(news);
      await settle(t);
      expect(find.text('A friend sent you a message.'), findsOneWidget);
      expect(find.byType(CountBadge), findsOneWidget);
      await tapAndSettle(t, find.text('View'));
      expect(find.byType(FriendChatPage), findsOneWidget);

      await t.pump(const Duration(seconds: 10));
      await settle(t);
      channel.incoming.add(news);
      await settle(t);
      expect(find.text('A friend sent you a message.'), findsNothing);

      // Read by now, so the badge goes.
      chats.count = 0;
      await t.pageBack();
      await settle(t);
      await t.pageBack();
      await settle(t);
      expect(find.byType(CountBadge), findsNothing);
    });
  });

  testWidgets('everything fits a small phone with large text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    chats
      ..add(
        'A long message that needs several lines on a phone this small. ' * 3,
      )
      ..add('https://example.com/${'long' * 30}', mine: true);
    safety.api.rows.single['last'] = {
      'text': 'A long message ' * 9,
      'mine': true,
      'at': '2020-12-01T10:00:00Z',
    };
    safety.api.rows.single['unread'] = 120;
    await openChat(t, size: const Size(320, 568));
    chats.down = chatOffline;
    await write(t, 'Not now ' * 12);
    chats.drop(chatOffline);
    await settle(t);
    t.view.viewInsets = const FakeViewPadding(bottom: 260);
    await settle(t);
    t.view.resetViewInsets();
    t.view.physicalSize = const Size(568, 320);
    await settle(t);
  });
}

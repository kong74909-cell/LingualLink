import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/features/chat/friend_chat.dart';
import 'package:lingual_link/features/profile/view/friend_request.dart';
import 'package:lingual_link/features/profile/view/friends_page.dart';
import 'package:lingual_link/features/safety/safety_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'chat_fakes.dart';
import 'flow_test.dart' show settle, tapAndSettle;

class _Api implements ApiClient {
  String state = 'received';
  @override
  Future<dynamic> get(String path) async => {
    'contacts': [
      if (state != 'removed')
        <String, dynamic>{
          'id': 'request',
          'nickname': 'Mochi',
          'state': state,
          if (state == 'friends') 'name': 'Aina',
        },
    ],
  };
  @override
  Future<dynamic> put(String path, Object? body) async {
    expect(path, 'friends/request');
    state = (body as Map)['action'] == 'accept' ? 'friends' : 'removed';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'requests display a nickname, friends show both names until removal',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        RepositoryProvider.value(
          value: SafetyRepository(_Api()),
          child: const MaterialApp(home: FriendsPage()),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Aina'), findsNothing);
      expect(find.text('Mochi'), findsOneWidget);
      await tapAndSettle(t, find.text('Accept'));
      await tapAndSettle(t, find.text('Accept').last);
      expect(find.textContaining('Aina'), findsOneWidget);
      await tapAndSettle(t, find.byTooltip('More'));
      await tapAndSettle(t, find.text('Remove friend'));
      await tapAndSettle(t, find.text('Remove'));
      expect(find.textContaining('Aina'), findsNothing);
      expect(find.textContaining('Mochi'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  group('after a call', () {
    late _AfterCall api;
    late FakeChats chats;
    late ChatInbox inbox;

    Future<void> pump(WidgetTester t) async {
      api = _AfterCall();
      chats = FakeChats();
      inbox = ChatInbox(chats)..memberChanged('me');
      addTearDown(inbox.close);
      await t.pumpWidget(
        RepositoryProvider<SafetyRepository>.value(
          value: SafetyRepository(api),
          child: BlocProvider.value(
            value: inbox,
            child: const MaterialApp(
              home: Scaffold(
                body: FriendAfterCall(sessionId: 'call-1', name: 'Mochi'),
              ),
            ),
          ),
        ),
      );
      await settle(t);
      addTearDown(() => t.pumpWidget(const SizedBox()));
    }

    testWidgets('the member asks, and sees it when the partner accepts', (
      t,
    ) async {
      await pump(t);
      await tapAndSettle(t, find.text('Add friend'));
      await tapAndSettle(t, find.text('Send request'));
      expect(api.log, ['post call-1']);
      expect(
        find.text('Request sent. We’ll tell you when Mochi accepts.'),
        findsOneWidget,
      );
      expect(find.text('Request sent to Mochi'), findsOneWidget);
      expect(find.text('Add friend'), findsNothing);

      // A notification makes the badges look again, and this with them.
      api.state = 'friends';
      chats.accepted = 1;
      await inbox.refresh();
      await settle(t);
      expect(find.text('You and Mochi are friends now.'), findsOneWidget);
      expect(find.text('Chat'), findsOneWidget);
    });

    testWidgets('the partner asks first, also without notifications', (
      t,
    ) async {
      await pump(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      api.state = 'received';
      await t.pump(const Duration(seconds: 21));
      await settle(t);
      expect(find.text('Mochi wants to be friends'), findsOneWidget);
      await tapAndSettle(t, find.text('Accept'));
      await tapAndSettle(t, find.text('Accept').last);
      expect(api.log, ['put friends/request accept']);
      expect(find.text('You and Mochi are friends now.'), findsOneWidget);
    });

    testWidgets('both ask at the same time', (t) async {
      await pump(t);
      api.askedAlready = true;
      await tapAndSettle(t, find.text('Add friend'));
      await tapAndSettle(t, find.text('Send request'));
      // In the message, and on the page.
      expect(find.text('You and Mochi are friends now.'), findsNWidgets(2));
    });
  });
}

/// Plays the API's friendship with the partner of one call.
class _AfterCall implements ApiClient {
  String state = 'none';
  bool askedAlready = false;
  final log = <String>[];

  @override
  Future<dynamic> get(String path) async {
    expect(path, 'friends/call/call-1');
    return {'state': state, if (state != 'none') 'id': 'request'};
  }

  @override
  Future<dynamic> post(String path, [Object? body]) async {
    expect(path, 'friends');
    log.add('post ${(body as Map)['sessionId']}');
    state = askedAlready ? 'friends' : 'sent';
    return {'sent': true, 'state': state};
  }

  @override
  Future<dynamic> put(String path, Object? body) async {
    log.add('put $path ${(body as Map)['action']}');
    state = 'friends';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingual_link/core/network/api_client.dart';
import 'package:lingual_link/features/profile/view/friends_page.dart';
import 'package:lingual_link/features/safety/safety_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'flow_test.dart' show tapAndSettle;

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
}

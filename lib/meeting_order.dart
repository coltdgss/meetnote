/// The meeting list's chosen order, and the order meetings were dragged
/// into by hand. Kept on this phone.
library;

import 'package:shared_preferences/shared_preferences.dart';

import 'meeting_filter.dart';

class MeetingOrder {
  MeetingOrder._();
  static final MeetingOrder instance = MeetingOrder._();

  static const _orderKey = 'meetingOrder';
  static const _sortKey = 'meetingSort';

  List<String> ids = [];
  MeetingSort sort = MeetingSort.newest;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    ids = p.getStringList(_orderKey) ?? [];
    sort = MeetingSort.values.firstWhere(
      (s) => s.name == p.getString(_sortKey),
      orElse: () => MeetingSort.newest,
    );
  }

  Future<void> setSort(MeetingSort s) async {
    sort = s;
    await (await SharedPreferences.getInstance()).setString(_sortKey, s.name);
  }

  Future<void> setIds(List<String> order) async {
    ids = order;
    await (await SharedPreferences.getInstance()).setStringList(
      _orderKey,
      order,
    );
  }
}

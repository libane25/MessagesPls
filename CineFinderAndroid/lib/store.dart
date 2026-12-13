import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Local persistence: My List, history, Continue Watching, providers, M3U.
class Store extends ChangeNotifier {
  static final Store instance = Store._();
  Store._();

  late SharedPreferences _prefs;
  bool ready = false;

  List<MetaItem> myList = [];
  List<MetaItem> history = [];
  List<ContinueEntry> continueWatching = [];
  List<Provider> providers = [];
  String m3uUrl = '';
  String aspectMode = 'Fit';

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    myList = _readMetas('myList');
    history = _readMetas('history');
    continueWatching = _readList('continueWatching')
        .map((j) => ContinueEntry.fromJson(j))
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    providers =
        _readList('providers').map((j) => Provider.fromJson(j)).toList();
    m3uUrl = _prefs.getString('m3uUrl') ?? '';
    aspectMode = _prefs.getString('aspectMode') ?? 'Fit';
    ready = true;
    notifyListeners();
  }

  List<Map<String, dynamic>> _readList(String key) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  List<MetaItem> _readMetas(String key) =>
      _readList(key).map(MetaItem.fromJson).toList();

  Future<void> _save(String key, List<Map<String, dynamic>> value) =>
      _prefs.setString(key, jsonEncode(value));

  bool inMyList(String id) => myList.any((m) => m.id == id);

  Future<void> toggleMyList(MetaItem item) async {
    if (inMyList(item.id)) {
      myList.removeWhere((m) => m.id == item.id);
    } else {
      myList.insert(0, item);
    }
    await _save('myList', myList.map((m) => m.toJson()).toList());
    notifyListeners();
  }

  Future<void> addHistory(MetaItem item) async {
    history.removeWhere((m) => m.id == item.id);
    history.insert(0, item);
    if (history.length > 60) history = history.sublist(0, 60);
    await _save('history', history.map((m) => m.toJson()).toList());
    notifyListeners();
  }

  Future<void> clearHistory() async {
    history = [];
    await _save('history', const []);
    notifyListeners();
  }

  ContinueEntry? continueFor(String id) {
    for (final e in continueWatching) {
      if (e.id == id) return e;
    }
    return null;
  }

  Future<void> saveProgress(ContinueEntry entry) async {
    // Finished (or barely started) titles drop off Continue Watching.
    continueWatching.removeWhere((e) => e.id == entry.id);
    if (entry.positionSec > 20 && entry.progress < 0.95) {
      continueWatching.insert(0, entry);
    }
    await _save(
        'continueWatching', continueWatching.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  Future<void> removeContinue(String id) async {
    continueWatching.removeWhere((e) => e.id == id);
    await _save(
        'continueWatching', continueWatching.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  Future<void> addProvider(Provider p) async {
    providers.removeWhere((e) => e.manifestUrl == p.manifestUrl);
    providers.add(p);
    await _save('providers', providers.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  Future<void> removeProvider(Provider p) async {
    providers.removeWhere((e) => e.manifestUrl == p.manifestUrl);
    await _save('providers', providers.map((e) => e.toJson()).toList());
    notifyListeners();
  }

  Future<void> setM3uUrl(String url) async {
    m3uUrl = url.trim();
    await _prefs.setString('m3uUrl', m3uUrl);
    notifyListeners();
  }

  Future<void> setAspectMode(String mode) async {
    aspectMode = mode;
    await _prefs.setString('aspectMode', mode);
  }
}

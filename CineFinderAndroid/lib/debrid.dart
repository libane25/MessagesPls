import 'dart:async';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'models.dart';

enum DebridProvider { realDebrid, torBox, premiumize, allDebrid }

extension DebridProviderLabel on DebridProvider {
  String get label => switch (this) {
    DebridProvider.realDebrid => 'Real-Debrid',
    DebridProvider.torBox => 'TorBox',
    DebridProvider.premiumize => 'Premiumize',
    DebridProvider.allDebrid => 'AllDebrid',
  };
}

/// Tokens are encrypted by Android Keystore through flutter_secure_storage.
class DebridService {
  DebridService._();
  static final instance = DebridService._();
  static const _vault = FlutterSecureStorage();
  static const _names = {
    DebridProvider.realDebrid: 'debrid.rd.token',
    DebridProvider.torBox: 'debrid.torbox.token',
    DebridProvider.premiumize: 'debrid.premiumize.token',
    DebridProvider.allDebrid: 'debrid.alldebrid.token',
  };

  Future<String?> token(DebridProvider p) => _vault.read(key: _names[p]!);
  Future<void> saveToken(DebridProvider p, String value) async {
    if (value.trim().isEmpty) {
      await _vault.delete(key: _names[p]!);
    } else {
      await _vault.write(key: _names[p]!, value: value.trim());
    }
  }
  /// Export only non-empty credentials for a one-time phone→TV transfer.
  /// The values travel in the POST body over the private local network and
  /// are written to encrypted Android Keystore storage on the receiving device.
  Future<Map<String, String>> exportTokens() async {
    final result = <String, String>{};
    for (final p in DebridProvider.values) {
      final value = await token(p);
      if (value != null && value.isNotEmpty) result[p.name] = value;
    }
    return result;
  }

  Future<int> importTokens(dynamic raw) async {
    if (raw is! Map) return 0;
    var imported = 0;
    for (final p in DebridProvider.values) {
      final value = raw[p.name]?.toString().trim() ?? '';
      if (value.isNotEmpty) {
        await saveToken(p, value);
        imported++;
      }
    }
    return imported;
  }

  Future<Map<DebridProvider, bool>> configured() async {
    final result = <DebridProvider, bool>{};
    for (final p in DebridProvider.values) {
      result[p] = (await token(p))?.isNotEmpty ?? false;
    }
    return result;
  }

  String _magnet(StreamItem stream) {
    final hash = (stream.infoHash ?? '').replaceAll(RegExp(r'[^a-fA-F0-9]'), '');
    if (hash.length != 40) {
      throw Exception('This stream does not contain a valid torrent hash.');
    }
    final params = <String>['xt=urn:btih:' + hash];
    final trackers = <String>{};
    for (final source in stream.sources) {
      if (source.startsWith('tracker:')) trackers.add(source.substring(8));
      if (source.startsWith('udp://') || source.startsWith('http://') || source.startsWith('https://')) {
        trackers.add(source);
      }
    }
    for (final tracker in trackers) {
      params.add('tr=' + Uri.encodeComponent(tracker));
    }
    return 'magnet:?' + params.join('&');
  }

  Future<String> resolve(DebridProvider p, StreamItem stream) async {
    final key = await token(p);
    if (key == null || key.isEmpty) throw Exception('Add your ' + p.label + ' API token in Providers first.');
    final magnet = _magnet(stream);
    switch (p) {
      case DebridProvider.realDebrid: return _rd(key, magnet, stream);
      case DebridProvider.torBox: return _torbox(key, magnet, stream);
      case DebridProvider.premiumize: return _premiumize(key, magnet, stream);
      case DebridProvider.allDebrid: return _alldebrid(key, magnet, stream);
    }
  }

  Future<Map<String, dynamic>> _decode(http.Response r) async {
    dynamic body;
    try { body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(r.bodyBytes)); }
    catch (_) { body = <String, dynamic>{}; }
    if (r.statusCode < 200 || r.statusCode >= 300) {
      final msg = body is Map ? (body['error'] ?? body['detail'] ?? body['message']) : null;
      throw Exception(msg?.toString() ?? 'Debrid API HTTP ' + r.statusCode.toString());
    }
    if (body is! Map) throw Exception('Unexpected debrid API response.');
    return Map<String, dynamic>.from(body);
  }

  Future<Map<String, dynamic>> _rdGet(String key, String path) async {
    final r = await http.get(Uri.parse('https://api.real-debrid.com/rest/1.0' + path),
      headers: {'Authorization': 'Bearer ' + key}).timeout(const Duration(seconds: 25));
    return _decode(r);
  }
  Future<Map<String, dynamic>> _rdPost(String key, String path, Map<String, String> body) async {
    final r = await http.post(Uri.parse('https://api.real-debrid.com/rest/1.0' + path),
      headers: {'Authorization': 'Bearer ' + key}, body: body).timeout(const Duration(seconds: 25));
    if (r.statusCode == 204 || r.statusCode == 202) return {};
    return _decode(r);
  }

  Future<String> _rd(String key, String magnet, StreamItem stream) async {
    final added = await _rdPost(key, '/torrents/addMagnet', {'magnet': magnet});
    final id = added['id']?.toString();
    if (id == null) throw Exception('Real-Debrid did not return a torrent ID.');
    Map<String, dynamic> info = {};
    for (var i = 0; i < 30; i++) {
      await Future.delayed(const Duration(seconds: 3));
      info = await _rdGet(key, '/torrents/info/' + id);
      if ((info['files'] as List?)?.isNotEmpty ?? false) break;
      if (info['status'] == 'error' || info['status'] == 'magnet_error') throw Exception('Real-Debrid could not read this torrent.');
    }
    final files = (info['files'] as List?) ?? [];
    if (files.isEmpty) throw Exception('Torrent metadata is not ready yet. Try again shortly.');
    final chosen = _choose(files, stream);
    await _rdPost(key, '/torrents/selectFiles/' + id, {'files': chosen?['id']?.toString() ?? 'all'});
    for (var i = 0; i < 40; i++) {
      await Future.delayed(const Duration(seconds: 3));
      info = await _rdGet(key, '/torrents/info/' + id);
      final links = (info['links'] as List?) ?? [];
      if (info['status'] == 'downloaded' && links.isNotEmpty) {
        final unlocked = await _rdPost(key, '/unrestrict/link', {'link': links.first.toString()});
        final url = unlocked['download']?.toString();
        if (url != null && url.startsWith('http')) return url;
        throw Exception('Real-Debrid did not return a playable URL.');
      }
      if (info['status'] == 'error' || info['status'] == 'magnet_error') throw Exception('Real-Debrid could not download this torrent.');
    }
    throw Exception('Real-Debrid is still processing. Try the stream again shortly.');
  }

  Future<String> _torbox(String key, String magnet, StreamItem stream) async {
    final req = http.MultipartRequest('POST', Uri.parse('https://api.torbox.app/v1/api/torrents/createtorrent'))
      ..headers['Authorization'] = 'Bearer ' + key
      ..fields['magnet'] = magnet
      ..fields['seed'] = '3';
    var data = await _decode(await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 30))));
    if (data['success'] == false) throw Exception(data['error']?.toString() ?? 'TorBox could not add this torrent.');
    final created = data['data'] is Map ? Map<String, dynamic>.from(data['data']) : data;
    final id = (created['torrent_id'] ?? created['id'])?.toString();
    if (id == null) throw Exception('TorBox did not return a torrent ID.');
    Map<String, dynamic> torrent = {};
    for (var i = 0; i < 40; i++) {
      await Future.delayed(const Duration(seconds: 3));
      final r = await http.get(Uri.parse('https://api.torbox.app/v1/api/torrents/mylist?id=' + id + '&bypass_cache=true'),
        headers: {'Authorization': 'Bearer ' + key}).timeout(const Duration(seconds: 25));
      data = await _decode(r);
      final raw = data['data'];
      if (raw is List && raw.isNotEmpty) torrent = Map<String, dynamic>.from(raw.first);
      if (raw is Map) torrent = Map<String, dynamic>.from(raw);
      final state = (torrent['download_state'] ?? torrent['status'] ?? '').toString().toLowerCase();
      if (state.contains('completed') || state.contains('cached') || torrent['progress'] == 100) break;
      if (state.contains('error') || state.contains('dead')) throw Exception('TorBox could not download this torrent.');
    }
    final files = (torrent['files'] as List?) ?? [];
    final chosen = _choose(files, stream);
    final fileId = chosen?['id'] ?? chosen?['file_id'];
    if (fileId == null) throw Exception('TorBox has not returned a playable video file.');
    final uri = Uri.https('api.torbox.app', '/v1/api/torrents/requestdl',
      {'token': key, 'torrent_id': id, 'file_id': fileId.toString(), 'redirect': 'true'});
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer ' + key;
    final streamed = await request.send().timeout(const Duration(seconds: 25));
    final response = await http.Response.fromStream(streamed);
    final location = response.headers['location'];
    if (location != null && location.startsWith('http')) return location;
    data = await _decode(response);
    final rawLink = data['data'];
    final url = rawLink is Map ? (rawLink['url'] ?? rawLink['download']) : rawLink;
    if (url != null && url.toString().startsWith('http')) return url.toString();
    throw Exception('TorBox did not return a playable link.');
  }

  /// Premiumize resolves magnet sources directly and returns playable CDN links.
  /// The API documents /api/transfer/directdl as supporting magnet URIs.
  Future<String> _premiumize(String key, String magnet, StreamItem stream) async {
    final response = await http.post(
      Uri.parse('https://www.premiumize.me/api/transfer/directdl'),
      headers: {'Authorization': 'Bearer ' + key},
      body: {'src': magnet},
    ).timeout(const Duration(seconds: 90));
    final data = await _decode(response);
    if (data['status'] == 'error') {
      final message = data['message']?.toString();
      final code = data['code']?.toString();
      throw Exception(message ?? code ?? 'Premiumize could not resolve this torrent.');
    }
    final content = (data['content'] as List?) ?? [];
    final chosen = _choose(content, stream);
    final url = chosen?['link']?.toString();
    if (url != null && url.startsWith('http')) return url;
    throw Exception('Premiumize did not return a playable video link.');
  }

  Future<String> _alldebrid(String key, String magnet, StreamItem stream) async {
    var data = await _decode(await http.post(Uri.parse('https://api.alldebrid.com/v4/magnet/upload'),
      headers: {'Authorization': 'Bearer ' + key}, body: {'magnets[]': magnet}).timeout(const Duration(seconds: 25)));
    _checkAd(data);
    final uploaded = ((data['data'] as Map?)?['magnets'] as List?) ?? [];
    if (uploaded.isEmpty) throw Exception('AllDebrid did not accept this magnet.');
    final id = (uploaded.first as Map)['id']?.toString();
    if (id == null) throw Exception('AllDebrid did not return a magnet ID.');
    Map<String, dynamic> status = {};
    for (var i = 0; i < 40; i++) {
      await Future.delayed(const Duration(seconds: 3));
      data = await _decode(await http.post(Uri.parse('https://api.alldebrid.com/v4.1/magnet/status'),
        headers: {'Authorization': 'Bearer ' + key}, body: {'id': id}).timeout(const Duration(seconds: 25)));
      _checkAd(data);
      final rows = ((data['data'] as Map?)?['magnets'] as List?) ?? [];
      if (rows.isNotEmpty) status = Map<String, dynamic>.from(rows.first);
      final code = (status['statusCode'] as num?)?.toInt();
      if (code == 4) break;
      if (code != null && code >= 5) throw Exception(status['status']?.toString() ?? 'AllDebrid could not download this torrent.');
    }
    data = await _decode(await http.post(Uri.parse('https://api.alldebrid.com/v4.1/magnet/files'),
      headers: {'Authorization': 'Bearer ' + key}, body: {'id[]': id}).timeout(const Duration(seconds: 25)));
    _checkAd(data);
    final rows = ((data['data'] as Map?)?['magnets'] as List?) ?? [];
    if (rows.isEmpty) throw Exception('AllDebrid did not return torrent files.');
    final flat = <Map<String, dynamic>>[];
    void flatten(dynamic nodes, [String prefix = '']) {
      if (nodes is! List) return;
      for (final node in nodes.whereType<Map>()) {
        final name = (node['n'] ?? node['name'] ?? '').toString();
        final path = prefix.isEmpty ? name : prefix + '/' + name;
        if (node['e'] is List) {
          flatten(node['e'], path);
        } else {
          flat.add({'name': path, 'link': node['l'] ?? node['link'] ?? node['url']});
        }
      }
    }
    flatten((rows.first as Map)['files']);
    final chosen = _choose(flat, stream);
    final link = chosen?['link']?.toString();
    if (link == null || !link.startsWith('http')) throw Exception('AllDebrid did not return a file link.');
    data = await _decode(await http.post(Uri.parse('https://api.alldebrid.com/v4/link/unlock'),
      headers: {'Authorization': 'Bearer ' + key}, body: {'link': link}).timeout(const Duration(seconds: 25)));
    _checkAd(data);
    final result = data['data'];
    final url = result is Map ? (result['link'] ?? result['download']) : null;
    if (url != null && url.toString().startsWith('http')) return url.toString();
    throw Exception('AllDebrid did not return a playable URL.');
  }

  void _checkAd(Map<String, dynamic> data) {
    if (data['status'] == 'error') {
      final error = data['error'];
      throw Exception(error is Map ? (error['message'] ?? error['code']).toString() : 'AllDebrid request failed.');
    }
  }

  Map<String, dynamic>? _choose(List files, StreamItem stream) {
    final rows = files.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    if (rows.isEmpty) return null;
    final hintIndex = stream.fileIdx;
    if (hintIndex != null && hintIndex >= 0 && hintIndex < rows.length && _video(_name(rows[hintIndex]))) return rows[hintIndex];
    final videos = rows.where((f) => _video(_name(f))).toList();
    if (videos.isEmpty) return rows.first;
    videos.sort((a, b) => ((b['bytes'] ?? b['size'] ?? 0) as num).compareTo((a['bytes'] ?? a['size'] ?? 0) as num));
    return videos.first;
  }
  String _name(Map<String, dynamic> f) => (f['path'] ?? f['name'] ?? f['filename'] ?? '').toString();
  bool _video(String name) => RegExp(r'\.(mkv|mp4|avi|mov|m4v|webm|ts|mpeg|mpg)$', caseSensitive: false).hasMatch(name);
}

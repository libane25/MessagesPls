import 'package:flutter/material.dart';
import '../api.dart';
import '../models.dart';
import '../store.dart';
import '../tv.dart';
import '../widgets.dart';
import 'player.dart';

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key});
  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  final _url = TextEditingController();
  final _search = TextEditingController();
  List<Channel> _channels = [];
  Channel? _selected;
  String _query = '', _group = 'All channels';
  bool _loading = false, _settings = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _url.text = Store.instance.m3uUrl;
    if (_url.text.isNotEmpty) _load();
  }
  @override
  void dispose() { _url.dispose(); _search.dispose(); super.dispose(); }

  Future<void> _load() async {
    final address = _url.text.trim();
    if (address.isEmpty) { setState(() => _error = 'Enter your M3U playlist URL.'); return; }
    setState(() { _loading = true; _error = null; });
    try {
      final result = await Api.fetchM3u(address);
      await Store.instance.setM3uUrl(address);
      if (!mounted) return;
      setState(() {
        _channels = result;
        _selected = result.isEmpty ? null : result.first;
        _group = 'All channels';
        _loading = false;
        if (result.isEmpty) _error = 'No channels found in this playlist.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() { _loading = false; _error = 'Could not load playlist. Check the URL and try again.'; });
    }
  }

  List<String> get _groups {
    final names = _channels.map((c) => (c.group ?? '').trim())
        .where((s) => s.isNotEmpty).toSet().toList()..sort();
    return ['All channels', ...names];
  }
  List<Channel> get _visible => _channels.where((c) {
    final q = _query.toLowerCase();
    return (_group == 'All channels' || c.group == _group) &&
      (q.isEmpty || c.name.toLowerCase().contains(q) || (c.group ?? '').toLowerCase().contains(q));
  }).toList();

  void _play(Channel c) => Navigator.push(context, MaterialPageRoute(
    builder: (_) => PlayerScreen(url: c.url, title: c.name)));

  @override
  Widget build(BuildContext context) {
    final list = _visible;
    final tv = TvController.instance.isTv;
    final w = MediaQuery.of(context).size.width;
    final cols = w >= 1200 ? 6 : w >= 850 ? 5 : w >= 600 ? 4 : 2;
    final side = tv ? 42.0 : 18.0;
    return Scaffold(
      backgroundColor: const Color(0xFF080812),
      body: Stack(children: [
        const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(0xFF20163B), Color(0xFF0B0B18), Color(0xFF05050B)],
            stops: [0, .48, 1])))),
        Positioned(top: -150, right: -100, child: Container(width: 380, height: 380,
          decoration: BoxDecoration(shape: BoxShape.circle,
            gradient: RadialGradient(colors: [kAccent.withValues(alpha: .25), Colors.transparent])))),
        SafeArea(child: CustomScrollView(slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: EdgeInsets.fromLTRB(side, 18, side, 12),
            child: Row(children: [
              Container(width: 44, height: 44, decoration: BoxDecoration(
                color: kAccent.withValues(alpha: .2), borderRadius: BorderRadius.circular(15)),
                child: const Icon(Icons.live_tv_rounded, color: Color(0xFFD8CCFF))),
              const SizedBox(width: 12),
              const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('CINEFINDER', style: TextStyle(fontSize: 10, letterSpacing: 2.5,
                  color: Color(0xFFC4B5FD), fontWeight: FontWeight.w900)),
                Text('Live television', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900)),
              ])),
              if (_channels.isNotEmpty) _toolButton(Icons.tune_rounded, 'Playlist settings',
                () => setState(() => _settings = !_settings)),
              const SizedBox(width: 7),
              _toolButton(Icons.refresh_rounded, 'Reload playlist', _loading ? null : _load),
            ]),
          )),
          if (_settings || _channels.isEmpty)
            SliverToBoxAdapter(child: Padding(
              padding: EdgeInsets.fromLTRB(side, 4, side, 12), child: _playlistPanel())),
          if (_error != null && _channels.isNotEmpty)
            SliverToBoxAdapter(child: Padding(padding: EdgeInsets.symmetric(horizontal: side),
              child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent)))),
          if (_loading)
            const SliverFillRemaining(child: Center(child: CircularProgressIndicator(color: kAccent)))
          else if (_channels.isEmpty)
            SliverFillRemaining(hasScrollBody: false, child: _empty(side))
          else ...[
            SliverToBoxAdapter(child: Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 18), child: _featured(tv))),
            SliverToBoxAdapter(child: Padding(
              padding: EdgeInsets.fromLTRB(side, 0, side, 12),
              child: Row(children: [
                const Text('Browse channels', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                const Spacer(),
                Text(list.length.toString() + ' channels',
                  style: TextStyle(color: Colors.white.withValues(alpha: .55))),
              ]))),
            SliverToBoxAdapter(child: SizedBox(height: 48, child: ListView.separated(
              padding: EdgeInsets.symmetric(horizontal: side), scrollDirection: Axis.horizontal,
              itemCount: _groups.length, separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final g = _groups[i], active = g == _group;
                return ChoiceChip(label: Text(g), selected: active,
                  onSelected: (_) => setState(() => _group = g),
                  selectedColor: kAccent.withValues(alpha: .85),
                  backgroundColor: Colors.white.withValues(alpha: .07),
                  side: BorderSide(color: active ? kAccent : Colors.white12),
                  labelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700));
              },
            ))),
            SliverToBoxAdapter(child: Padding(
              padding: EdgeInsets.fromLTRB(side, 18, side, 12),
              child: TextField(controller: _search,
                onChanged: (v) => setState(() => _query = v.trim()),
                decoration: InputDecoration(hintText: 'Search channels or categories',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty ? null : IconButton(icon: const Icon(Icons.close),
                    onPressed: () { _search.clear(); setState(() => _query = ''); }),
                  filled: true, fillColor: Colors.white.withValues(alpha: .06))))),
            if (list.isEmpty)
              const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(36),
                child: Center(child: Text('No channels match your search.'))))
            else
              SliverPadding(padding: EdgeInsets.fromLTRB(side, 0, side, 120),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols, mainAxisSpacing: 12, crossAxisSpacing: 12,
                    childAspectRatio: tv ? 2.0 : 1.65),
                  delegate: SliverChildBuilderDelegate((context, i) {
                    final c = list[i];
                    return TvFocusable(onTap: () => _play(c),
                      onFocus: () => setState(() => _selected = c),
                      child: _channelTile(c, c == _selected));
                  }, childCount: list.length))),
          ],
        ])),
      ]),
    );
  }

  Widget _playlistPanel() => Glass(radius: 22, padding: const EdgeInsets.all(16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Your playlist', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 5),
      Text('Add an M3U or M3U8 link from your IPTV provider.',
        style: TextStyle(color: Colors.white.withValues(alpha: .6), fontSize: 12)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: TextField(controller: _url, keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://provider.com/playlist.m3u',
            prefixIcon: Icon(Icons.link_rounded)))),
        const SizedBox(width: 9),
        FilledButton(onPressed: _loading ? null : _load,
          child: _loading ? const SizedBox(width: 18, height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Connect')),
      ]),
      if (_error != null && _channels.isEmpty) ...[
        const SizedBox(height: 9), Text(_error!, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
      ],
    ]));

  Widget _empty(double side) => Center(child: Padding(
    padding: EdgeInsets.symmetric(horizontal: side, vertical: 24),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 92, height: 92, decoration: BoxDecoration(
        shape: BoxShape.circle, color: kAccent.withValues(alpha: .14)),
        child: const Icon(Icons.satellite_alt_rounded, size: 46, color: Color(0xFFD8CCFF))),
      const SizedBox(height: 18),
      const Text('Your channels, beautifully organised', textAlign: TextAlign.center,
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      Text('Connect an M3U playlist to browse live TV on your phone or Android TV.',
        textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: .6))),
    ])));

  Widget _featured(bool tv) {
    final c = _selected ?? _channels.first;
    return Container(height: tv ? 220 : 184,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFF3B2868), Color(0xFF19152E), Color(0xFF10101B)]),
        border: Border.all(color: Colors.white.withValues(alpha: .13)),
        boxShadow: [BoxShadow(color: kAccent.withValues(alpha: .13), blurRadius: 28)]),
      child: Stack(children: [
        Positioned(right: -10, top: -30, child: Icon(Icons.graphic_eq_rounded, size: 210,
          color: Colors.white.withValues(alpha: .05))),
        Padding(padding: const EdgeInsets.all(22), child: Row(children: [
          Container(width: tv ? 142 : 112, height: tv ? 142 : 112,
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .24),
              borderRadius: BorderRadius.circular(22)), clipBehavior: Clip.antiAlias,
            child: c.logo == null || c.logo!.isEmpty
              ? const Icon(Icons.live_tv_rounded, size: 48, color: Colors.white70)
              : Image.network(c.logo!, fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(Icons.live_tv_rounded, size: 48, color: Colors.white70))),
          const SizedBox(width: 20),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center, children: [
            Row(children: [
              Container(width: 7, height: 7, decoration: const BoxDecoration(
                color: Color(0xFFFB7185), shape: BoxShape.circle)),
              const SizedBox(width: 7),
              const Text('NOW SELECTED', style: TextStyle(fontSize: 10, letterSpacing: 1.6,
                fontWeight: FontWeight.w900, color: Color(0xFFE9D5FF))),
            ]),
            const SizedBox(height: 8),
            Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: tv ? 27 : 21, fontWeight: FontWeight.w900)),
            if ((c.group ?? '').isNotEmpty) ...[
              const SizedBox(height: 4), Text(c.group!, maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white.withValues(alpha: .6))),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: () => _play(c),
              icon: const Icon(Icons.play_arrow_rounded), label: const Text('Watch channel')),
          ])),
        ])),
      ]));
  }

  Widget _channelTile(Channel c, bool active) => Container(
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(
      color: active ? kAccent.withValues(alpha: .18) : Colors.white.withValues(alpha: .055),
      borderRadius: BorderRadius.circular(19),
      border: Border.all(color: active ? kAccent.withValues(alpha: .9) : Colors.white.withValues(alpha: .09))),
    child: Row(children: [
      Container(width: 48, height: 48, decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .22), borderRadius: BorderRadius.circular(13)),
        clipBehavior: Clip.antiAlias,
        child: c.logo == null || c.logo!.isEmpty
          ? const Icon(Icons.live_tv_rounded, color: Colors.white54)
          : Image.network(c.logo!, fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Icon(Icons.live_tv_rounded, color: Colors.white54))),
      const SizedBox(width: 10),
      Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
        if ((c.group ?? '').isNotEmpty) Text(c.group!, maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 10, color: Colors.white.withValues(alpha: .5))),
      ])),
      Icon(Icons.play_circle_fill_rounded, color: active ? Colors.white : kAccent, size: 25),
    ]));

  Widget _toolButton(IconData icon, String tip, VoidCallback? action) =>
    Tooltip(message: tip, child: IconButton(onPressed: action, icon: Icon(icon),
      style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: .07),
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))));
}

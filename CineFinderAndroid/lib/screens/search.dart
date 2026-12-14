import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../tv.dart';
import '../models.dart';
import '../widgets.dart';
import 'detail.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _genres = [
    'All',
    'Action',
    'Comedy',
    'Drama',
    'Sci-Fi',
    'Horror',
    'Animation',
    'Crime',
    'Romance',
    'Thriller',
  ];
  final _controller = TextEditingController();
  Timer? _debounce;
  bool _loading = false;
  List<MetaItem> _results = [];
  String _genre = 'All';
  String _query = '';
  int _gen = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      _query = value.trim();
      _run();
    });
  }

  Future<void> _run() async {
    final gen = ++_gen;
    if (_query.isEmpty && _genre == 'All') {
      setState(() => _results = []);
      return;
    }
    setState(() => _loading = true);
    try {
      final both = await Future.wait([
        Api.catalog('movie', 'top',
            search: _query.isEmpty ? null : _query,
            genre: _genre == 'All' ? null : _genre),
        Api.catalog('series', 'top',
            search: _query.isEmpty ? null : _query,
            genre: _genre == 'All' ? null : _genre),
      ]);
      if (!mounted || gen != _gen) return;
      final seen = <String>{};
      final merged = <MetaItem>[];
      // Interleave movie/series results.
      for (var i = 0; i < both[0].length || i < both[1].length; i++) {
        if (i < both[0].length && seen.add(both[0][i].id)) {
          merged.add(both[0][i]);
        }
        if (i < both[1].length && seen.add(both[1][i].id)) {
          merged.add(both[1][i]);
        }
      }
      setState(() {
        _results = merged;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || gen != _gen) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: glassAppBar(context, 'Search'),
      body: Column(children: [
        SizedBox(height: MediaQuery.of(context).padding.top + 72),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: TextField(
            controller: _controller,
            onChanged: _onChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search movies and series…',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _controller.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _controller.clear();
                        _query = '';
                        _run();
                        setState(() {});
                      },
                    ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: _genres.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => ChoiceChip(
              label: Text(_genres[i]),
              selected: _genre == _genres[i],
              showCheckmark: false,
              onSelected: (_) {
                setState(() => _genre = _genres[i]);
                _run();
              },
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: kAccent))
              : _results.isEmpty
                  ? const EmptyState(
                      icon: Icons.search,
                      title: 'Find something to watch',
                      message: 'Search by title, or pick a genre.',
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 120),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: TvController.instance.isTv ? 6 : 3,
                        mainAxisSpacing: 16,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.52,
                      ),
                      itemCount: _results.length,
                      itemBuilder: (_, i) => PosterCard(
                        item: _results[i],
                        width: double.infinity,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => DetailScreen(item: _results[i])),
                        ),
                      ),
                    ),
        ),
      ]),
    );
  }
}

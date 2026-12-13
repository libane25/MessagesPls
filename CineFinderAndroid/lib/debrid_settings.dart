import 'package:flutter/material.dart';
import 'debrid.dart';
import 'widgets.dart';

class DebridSettingsCard extends StatefulWidget {
  const DebridSettingsCard({super.key});
  @override
  State<DebridSettingsCard> createState() => _DebridSettingsCardState();
}

class _DebridSettingsCardState extends State<DebridSettingsCard> {
  final _controllers = {for (final p in DebridProvider.values) p: TextEditingController()};
  Map<DebridProvider, bool> _configured = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final values = await DebridService.instance.configured();
    if (mounted) setState(() => _configured = values);
  }

  @override
  void dispose() {
    for (final c in _controllers.values) { c.dispose(); }
    super.dispose();
  }

  Future<void> _save(DebridProvider p) async {
    setState(() => _busy = true);
    try {
      await DebridService.instance.saveToken(p, _controllers[p]!.text);
      _controllers[p]!.clear();
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(p.label + (_configured[p] == true ? ' connected' : ' token removed')),
        ));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save token: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 18),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Debrid accounts', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text('Connect your own account to play hash-based torrent streams. API tokens are stored encrypted on this device.',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.7))),
          const SizedBox(height: 14),
          for (final p in DebridProvider.values) ...[
            Row(children: [
              Expanded(child: Text(p.label, style: const TextStyle(fontWeight: FontWeight.w700))),
              if (_configured[p] == true)
                const Chip(avatar: Icon(Icons.check_circle, size: 15), label: Text('Connected')),
            ]),
            TextField(
              controller: _controllers[p],
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                hintText: _configured[p] == true ? 'Token saved — enter new token to replace' : 'Paste API token',
                prefixIcon: const Icon(Icons.key_outlined),
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton(
                onPressed: _busy ? null : () => _save(p),
                child: Text(_configured[p] == true ? 'Replace token' : 'Save token'),
              )),
              if (_configured[p] == true) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Remove token',
                  onPressed: _busy ? null : () async {
                    await DebridService.instance.saveToken(p, '');
                    await _refresh();
                  },
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ]),
            const SizedBox(height: 14),
          ],
          Text('Tokens are never included in Stremio add-on requests or source URLs.',
            style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.55))),
        ]),
      ),
    );
  }
}

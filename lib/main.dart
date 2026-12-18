import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'bd_locations.dart';

// Muslim Eye — নিজের স্টাইলে সাজানো সহজ ইসলামিক ড্যাশবোর্ড।
// নামাজের সময়, সেহরি, ইফতার countdown, কিবলা, তাসবিহ।
const _emerald = Color(0xFF0B6B4F);
const _deep = Color(0xFF073B2D);
const _gold = Color(0xFFD9A441);

void main() => runApp(const MuslimEyeApp());

class MuslimEyeApp extends StatefulWidget {
  const MuslimEyeApp({super.key});
  @override
  State<MuslimEyeApp> createState() => _MuslimEyeAppState();
}

class _MuslimEyeAppState extends State<MuslimEyeApp> {
  ThemeMode _mode = ThemeMode.system;
  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _emerald,
        brightness: b,
        secondary: _gold,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
    return MaterialApp(
      title: 'Muslim Eye',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: _mode,
      home: HomeShell(
        onTheme: (dark) =>
            setState(() => _mode = dark ? ThemeMode.dark : ThemeMode.light),
      ),
    );
  }
}

class PrayerDay {
  final Map<String, String> timings;
  final String hijri;
  final String gregorian;
  PrayerDay(this.timings, this.hijri, this.gregorian);
  DateTime at(String key, DateTime day) {
    final raw = (timings[key] ?? '00:00').split(' ').first;
    final p = raw.split(':');
    return DateTime(
      day.year,
      day.month,
      day.day,
      int.parse(p[0]),
      int.parse(p[1]),
    );
  }
}

const _prayers = [
  ('Fajr', 'ফজর', Icons.nightlight_round),
  ('Sunrise', 'সূর্যোদয়', Icons.wb_sunny_outlined),
  ('Dhuhr', 'যোহর', Icons.wb_sunny),
  ('Asr', 'আসর', Icons.wb_twilight),
  ('Maghrib', 'মাগরিব', Icons.sunny_snowing),
  ('Isha', 'এশা', Icons.dark_mode),
];

class HomeShell extends StatefulWidget {
  final ValueChanged<bool> onTheme;
  const HomeShell({super.key, required this.onTheme});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  double _lat = 23.8103, _lon = 90.4125;
  String _place = 'Dhaka, Dhaka, Dhaka';
  int _method = 1, _school = 1;
  bool _hour24 = false, _dark = false;
  PrayerDay? _today, _tomorrow;
  bool _loading = true;
  String? _error;
  Timer? _ticker;
  DateTime _now = DateTime.now();
  int _tasbih = 0, _tasbihTarget = 33;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _restore();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _restore() async {
    final p = await SharedPreferences.getInstance();
    _lat = p.getDouble('lat') ?? _lat;
    _lon = p.getDouble('lon') ?? _lon;
    _place = p.getString('place') ?? _place;
    _method = p.getInt('method') ?? 1;
    _school = p.getInt('school') ?? 1;
    _hour24 = p.getBool('hour24') ?? false;
    _dark = p.getBool('dark') ?? false;
    _tasbih = p.getInt('tasbih') ?? 0;
    if (_dark) widget.onTheme(true);
    await _fetch();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble('lat', _lat);
    await p.setDouble('lon', _lon);
    await p.setString('place', _place);
    await p.setInt('method', _method);
    await p.setInt('school', _school);
    await p.setBool('hour24', _hour24);
    await p.setBool('dark', _dark);
    await p.setInt('tasbih', _tasbih);
  }

  Future<PrayerDay> _fetchDay(DateTime day) async {
    final ts =
        DateTime(day.year, day.month, day.day, 12).millisecondsSinceEpoch ~/
        1000;
    final uri = Uri.parse(
      'https://api.aladhan.com/v1/timings/$ts?latitude=$_lat&longitude=$_lon&method=$_method&school=$_school',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw Exception('Server ${res.statusCode}');
    final data = (jsonDecode(res.body) as Map<String, dynamic>)['data'];
    final timings = (data['timings'] as Map).map(
      (k, v) => MapEntry('$k', '$v'),
    );
    final h = data['date']['hijri'], g = data['date']['gregorian'];
    return PrayerDay(
      timings,
      '${h['day']} ${h['month']['en']} ${h['year']} AH',
      '${g['day']} ${g['month']['en']} ${g['year']}',
    );
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final n = DateTime.now();
      final r = await Future.wait([
        _fetchDay(n),
        _fetchDay(n.add(const Duration(days: 1))),
      ]);
      if (!mounted) return;
      setState(() {
        _today = r[0];
        _tomorrow = r[1];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Data load হয়নি। Internet check করে আবার try করো।';
      });
    }
  }

  Future<void> _useGps() async {
    setState(() => _loading = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        throw Exception('Location permission দেওয়া হয়নি');
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
        ),
      );
      _lat = pos.latitude;
      _lon = pos.longitude;
      _place = 'আমার location (GPS)';
      await _save();
      await _fetch();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('GPS হয়নি: $e')));
    }
  }

  Future<void> _pickManual() async {
    final picked = await Navigator.push<(String, double, double)>(
      context,
      MaterialPageRoute(builder: (_) => const LocationPickerPage()),
    );
    if (picked == null) return;
    _place = picked.$1;
    _lat = picked.$2;
    _lon = picked.$3;
    await _save();
    await _fetch();
  }

  String _fmt(DateTime t) {
    final m = t.minute.toString().padLeft(2, '0');
    if (_hour24) return '${t.hour.toString().padLeft(2, '0')}:$m';
    var h = t.hour % 12;
    if (h == 0) h = 12;
    return '$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  String _countdown(DateTime target) {
    var d = target.difference(_now);
    if (d.isNegative) d = Duration.zero;
    return '${d.inHours.toString().padLeft(2, '0')}:'
        '${(d.inMinutes % 60).toString().padLeft(2, '0')}:'
        '${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  // কাবা শরিফের দিকে bearing (degree, উত্তর থেকে ঘড়ির কাঁটার দিকে)
  double get _qibla {
    const kaabaLat = 21.4225 * math.pi / 180;
    const kaabaLon = 39.8262 * math.pi / 180;
    final lat = _lat * math.pi / 180;
    final dLon = kaabaLon - _lon * math.pi / 180;
    final y = math.sin(dLon);
    final x =
        math.cos(lat) * math.tan(kaabaLat) - math.sin(lat) * math.cos(dLon);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_home(), _prayerTab(), _toolsTab(), _settingsTab()];
    return Scaffold(
      body: SafeArea(child: pages[_tab]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'হোম'),
          NavigationDestination(icon: Icon(Icons.schedule), label: 'নামাজ'),
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            label: 'কিবলা',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            label: 'সেটিংস',
          ),
        ],
      ),
    );
  }

  Widget _state() {
    if (_loading && _today == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 48),
            const SizedBox(height: 12),
            Text(_error ?? '', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: _fetch, child: const Text('আবার try করো')),
          ],
        ),
      ),
    );
  }

  Widget _home() {
    final today = _today;
    if (today == null) return _state();
    final day = DateTime(_now.year, _now.month, _now.day);
    final sehri = today.at('Imsak', day);
    final iftar = today.at('Maghrib', day);
    final beforeIftar = _now.isBefore(iftar);
    final target = beforeIftar
        ? iftar
        : (_tomorrow?.at('Imsak', day.add(const Duration(days: 1))) ?? iftar);
    final label = beforeIftar ? 'ইফতারের বাকি' : 'সেহরি শেষের বাকি';
    final spanStart = beforeIftar ? sehri : iftar;
    final total = target.difference(spanStart).inSeconds;
    final done = _now.difference(spanStart).inSeconds;
    final progress = total <= 0
        ? 0.0
        : (done / total).clamp(0.0, 1.0).toDouble();

    String? nextKey;
    for (final (key, _, _) in _prayers) {
      if (_now.isBefore(today.at(key, day))) {
        nextKey = key;
        break;
      }
    }

    return RefreshIndicator(
      onRefresh: _fetch,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Header
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                colors: [_deep, _emerald],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.visibility, color: _gold),
                    SizedBox(width: 8),
                    Text(
                      'Muslim Eye',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  today.hijri,
                  style: const TextStyle(color: Colors.white, fontSize: 17),
                ),
                Text(
                  today.gregorian,
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: _pickManual,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.place, color: _gold, size: 18),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          _place,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      const Icon(Icons.arrow_drop_down, color: Colors.white70),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          // Countdown hero
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 170,
                        height: 170,
                        child: CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 10,
                          backgroundColor: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          color: _gold,
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(label),
                          Text(
                            _countdown(target),
                            style: Theme.of(context).textTheme.headlineMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                          Text('সময়: ${_fmt(target)}'),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _tile(
                          'সেহরি শেষ',
                          _fmt(sehri),
                          Icons.nightlight,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _tile('ইফতার', _fmt(iftar), Icons.dinner_dining),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (nextKey != null)
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: ListTile(
                leading: const Icon(Icons.notifications_active),
                title: Text(
                  'পরের নামাজ: ${_prayers.firstWhere((p) => p.$1 == nextKey).$2}',
                ),
                subtitle: Text(
                  '${_fmt(today.at(nextKey, day))} • বাকি ${_countdown(today.at(nextKey, day))}',
                ),
              ),
            ),
          const SizedBox(height: 6),
          const Text(
            'আজকের নামাজের সময়',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.95,
            children: [
              for (final (key, bangla, icon) in _prayers)
                Card(
                  color: key == nextKey
                      ? Theme.of(context).colorScheme.secondaryContainer
                      : null,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, color: key == nextKey ? _gold : _emerald),
                      const SizedBox(height: 6),
                      Text(
                        bangla,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(_fmt(today.at(key, day))),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _loading ? null : _useGps,
                  icon: const Icon(Icons.my_location),
                  label: const Text('GPS location'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _loading ? null : _pickManual,
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('জেলা বেছে নাও'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tile(String title, String value, IconData icon) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
    ),
    child: Column(
      children: [
        Icon(icon, color: _emerald),
        const SizedBox(height: 4),
        Text(title),
        Text(
          value,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
      ],
    ),
  );

  Widget _prayerTab() {
    final today = _today;
    if (today == null) return _state();
    final day = DateTime(_now.year, _now.month, _now.day);
    String? nextKey;
    for (final (key, _, _) in _prayers) {
      if (_now.isBefore(today.at(key, day))) {
        nextKey = key;
        break;
      }
    }
    final rows = [
      ('Imsak', 'সেহরি শেষ', Icons.nightlight),
      ..._prayers,
      ('Midnight', 'মধ্যরাত', Icons.bedtime_outlined),
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'নামাজের সময়সূচি',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        Text('${today.hijri} • $_place'),
        const SizedBox(height: 12),
        for (final (key, bangla, icon) in rows)
          Builder(
            builder: (_) {
              final t = today.at(key, day);
              final passed = _now.isAfter(t);
              final isNext = key == nextKey;
              return Card(
                color: isNext
                    ? Theme.of(context).colorScheme.primaryContainer
                    : null,
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: isNext
                        ? _gold
                        : _emerald.withValues(alpha: 0.15),
                    child: Icon(icon, color: isNext ? Colors.black : _emerald),
                  ),
                  title: Text(
                    '$bangla  ($key)',
                    style: TextStyle(
                      fontWeight: isNext ? FontWeight.bold : FontWeight.w500,
                      color: passed && !isNext ? Colors.grey : null,
                    ),
                  ),
                  subtitle: isNext
                      ? Text('বাকি ${_countdown(t)}')
                      : (passed ? const Text('হয়ে গেছে') : null),
                  trailing: Text(
                    _fmt(t),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: 8),
        const Text(
          'হিসাব: Aladhan API (Karachi method, Hanafi default)',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _toolsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'কিবলা ও তাসবিহ',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Text(
                  'কিবলার দিক (উত্তর থেকে)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: 190,
                  height: 190,
                  child: CustomPaint(painter: _QiblaPainter(_qibla)),
                ),
                const SizedBox(height: 10),
                Text(
                  '${_qibla.toStringAsFixed(1)}°',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(_place),
                const Text(
                  'ফোনের compass-এর উত্তর মিলিয়ে তীরের দিকে ঘোরো।',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Text(
                  'তাসবিহ কাউন্টার',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final t in [33, 99, 100])
                      ChoiceChip(
                        label: Text('$t'),
                        selected: _tasbihTarget == t,
                        onSelected: (_) => setState(() => _tasbihTarget = t),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(90),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _tasbih++;
                      if (_tasbih >= _tasbihTarget) {
                        HapticFeedback.heavyImpact();
                        _tasbih = 0;
                      }
                    });
                    _save();
                  },
                  child: Container(
                    width: 160,
                    height: 160,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: _emerald,
                    ),
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$_tasbih',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 44,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text(
                          'ট্যাপ করো',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: () {
                    setState(() => _tasbih = 0);
                    _save();
                  },
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Reset'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _settingsTab() {
    const methods = {
      1: 'Karachi (বাংলাদেশে প্রচলিত)',
      3: 'Muslim World League',
      2: 'ISNA (North America)',
      4: 'Umm al-Qura (Makkah)',
      5: 'Egyptian',
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'সেটিংস',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.place),
                title: const Text('Location'),
                subtitle: Text(_place),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _useGps,
                        icon: const Icon(Icons.my_location),
                        label: const Text('GPS'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickManual,
                        icon: const Icon(Icons.map_outlined),
                        label: const Text('বিভাগ/জেলা/উপজেলা'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.dark_mode_outlined),
                title: const Text('Dark theme'),
                value: _dark,
                onChanged: (v) {
                  setState(() => _dark = v);
                  widget.onTheme(v);
                  _save();
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.access_time),
                title: const Text('24-hour time'),
                value: _hour24,
                onChanged: (v) {
                  setState(() => _hour24 = v);
                  _save();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                DropdownButtonFormField<int>(
                  decoration: const InputDecoration(
                    labelText: 'হিসাবের method',
                  ),
                  initialValue: _method,
                  items: methods.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _method = v);
                    _save();
                    _fetch();
                  },
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  decoration: const InputDecoration(labelText: 'আসরের হিসাব'),
                  initialValue: _school,
                  items: const [
                    DropdownMenuItem(value: 1, child: Text('Hanafi')),
                    DropdownMenuItem(
                      value: 0,
                      child: Text('Shafi / Maliki / Hanbali'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _school = v);
                    _save();
                    _fetch();
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Card(
          child: ListTile(
            leading: Icon(Icons.visibility, color: _emerald),
            title: Text('Muslim Eye'),
            subtitle: Text(
              'নামাজ, সেহরি-ইফতার, কিবলা ও তাসবিহ — সহজ একটা app।\nData: Aladhan API',
            ),
          ),
        ),
      ],
    );
  }
}

class _QiblaPainter extends CustomPainter {
  final double bearing;
  _QiblaPainter(this.bearing);
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 8;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = _emerald;
    canvas.drawCircle(c, r, ring);
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (final (label, angle) in [
      ('N', 0.0),
      ('E', 90.0),
      ('S', 180.0),
      ('W', 270.0),
    ]) {
      final a = (angle - 90) * math.pi / 180;
      final pos = c + Offset(math.cos(a) * (r - 18), math.sin(a) * (r - 18));
      tp.text = TextSpan(
        text: label,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.bold,
          color: label == 'N' ? Colors.red : _emerald,
        ),
      );
      tp.layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }
    final a = (bearing - 90) * math.pi / 180;
    final tip = c + Offset(math.cos(a) * (r - 34), math.sin(a) * (r - 34));
    final arrow = Paint()
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..color = _gold;
    canvas.drawLine(c, tip, arrow);
    canvas.drawCircle(tip, 9, Paint()..color = _gold);
    canvas.drawCircle(c, 6, Paint()..color = _emerald);
  }

  @override
  bool shouldRepaint(_QiblaPainter old) => old.bearing != bearing;
}

class LocationPickerPage extends StatefulWidget {
  const LocationPickerPage({super.key});
  @override
  State<LocationPickerPage> createState() => _LocationPickerPageState();
}

class _LocationPickerPageState extends State<LocationPickerPage> {
  String? _division, _district;
  Upazila? _upazila;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final divisions = bdLocations.keys.toList();
    final districts = _division == null
        ? <String>[]
        : bdLocations[_division]!.keys.toList();
    final upazilas = (_division == null || _district == null)
        ? <Upazila>[]
        : bdLocations[_division]![_district]!;

    // খুঁজলে সরাসরি উপজেলা বেছে নেওয়া যায়
    final results = <(String, String, Upazila)>[];
    if (_query.trim().length >= 2) {
      for (final div in bdLocations.entries) {
        for (final dist in div.value.entries) {
          for (final u in dist.value) {
            if (u.name.toLowerCase().contains(_query.toLowerCase()) ||
                dist.key.toLowerCase().contains(_query.toLowerCase())) {
              results.add((div.key, dist.key, u));
            }
          }
        }
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Bangladesh — location বেছে নাও')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            decoration: const InputDecoration(
              labelText: 'উপজেলা / জেলা খোঁজো',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          if (results.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final (div, dist, u) in results.take(30))
              Card(
                child: ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(u.name),
                  subtitle: Text('$dist, $div'),
                  onTap: () => Navigator.pop(context, (
                    '${u.name}, $dist, $div',
                    u.lat,
                    u.lon,
                  )),
                ),
              ),
            const Divider(height: 32),
          ],
          const Text(
            'অথবা ধাপে ধাপে বেছে নাও',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            decoration: const InputDecoration(
              labelText: 'বিভাগ (Division)',
              border: OutlineInputBorder(),
            ),
            initialValue: _division,
            items: divisions
                .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                .toList(),
            onChanged: (v) => setState(() {
              _division = v;
              _district = null;
              _upazila = null;
            }),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            decoration: const InputDecoration(
              labelText: 'জেলা (District)',
              border: OutlineInputBorder(),
            ),
            initialValue: _district,
            items: districts
                .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                .toList(),
            onChanged: _division == null
                ? null
                : (v) => setState(() {
                    _district = v;
                    _upazila = null;
                  }),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<Upazila>(
            decoration: const InputDecoration(
              labelText: 'উপজেলা (Upazila)',
              border: OutlineInputBorder(),
            ),
            initialValue: _upazila,
            items: upazilas
                .map((u) => DropdownMenuItem(value: u, child: Text(u.name)))
                .toList(),
            onChanged: _district == null
                ? null
                : (v) => setState(() => _upazila = v),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            icon: const Icon(Icons.check),
            label: const Text('এই location-এর data দেখাও'),
            onPressed: _upazila == null
                ? null
                : () => Navigator.pop(context, (
                    '${_upazila!.name}, $_district, $_division',
                    _upazila!.lat,
                    _upazila!.lon,
                  )),
          ),
        ],
      ),
    );
  }
}

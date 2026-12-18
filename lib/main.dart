import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'bd_locations.dart';

void main() => runApp(const MuslimEyeApp());

class MuslimEyeApp extends StatelessWidget {
  const MuslimEyeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Muslim Eye',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0B6B4F),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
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
    return DateTime(day.year, day.month, day.day, int.parse(p[0]), int.parse(p[1]));
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // Default: Dhaka
  double _lat = 23.8103;
  double _lon = 90.4125;
  String _place = 'Dhaka, Dhaka, Dhaka';

  PrayerDay? _today;
  PrayerDay? _tomorrow;
  bool _loading = true;
  String? _error;
  Timer? _ticker;
  DateTime _now = DateTime.now();

  static const _prayers = [
    ('Fajr', 'ফজর'),
    ('Sunrise', 'সূর্যোদয়'),
    ('Dhuhr', 'যোহর'),
    ('Asr', 'আসর'),
    ('Maghrib', 'মাগরিব'),
    ('Isha', 'এশা'),
  ];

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
    final prefs = await SharedPreferences.getInstance();
    _lat = prefs.getDouble('lat') ?? _lat;
    _lon = prefs.getDouble('lon') ?? _lon;
    _place = prefs.getString('place') ?? _place;
    await _fetch();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('lat', _lat);
    await prefs.setDouble('lon', _lon);
    await prefs.setString('place', _place);
  }

  Future<PrayerDay> _fetchDay(DateTime day) async {
    final ts = DateTime(day.year, day.month, day.day, 12).millisecondsSinceEpoch ~/ 1000;
    // Aladhan (keyless). method=1 Karachi, school=1 Hanafi — common for Bangladesh.
    final uri = Uri.parse(
      'https://api.aladhan.com/v1/timings/$ts?latitude=$_lat&longitude=$_lon&method=1&school=1',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw Exception('Server error ${res.statusCode}');
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final data = json['data'] as Map<String, dynamic>;
    final timings = (data['timings'] as Map).map((k, v) => MapEntry('$k', '$v'));
    final hijri = data['date']['hijri'];
    final greg = data['date']['gregorian'];
    return PrayerDay(
      timings,
      '${hijri['day']} ${hijri['month']['en']} ${hijri['year']} AH',
      '${greg['day']} ${greg['month']['en']} ${greg['year']}',
    );
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final now = DateTime.now();
      final results = await Future.wait([
        _fetchDay(now),
        _fetchDay(now.add(const Duration(days: 1))),
      ]);
      if (!mounted) return;
      setState(() {
        _today = results[0];
        _tomorrow = results[1];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Data load হয়নি। Internet check করে আবার try করো।\n$e';
      });
    }
  }

  Future<void> _useGps() async {
    setState(() => _loading = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Location permission দেওয়া হয়নি');
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium),
      );
      _lat = pos.latitude;
      _lon = pos.longitude;
      _place = 'আমার location (GPS)';
      await _save();
      await _fetch();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('GPS হয়নি: $e')),
      );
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
    var h = t.hour % 12;
    if (h == 0) h = 12;
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  String _countdown(DateTime target) {
    var d = target.difference(_now);
    if (d.isNegative) d = Duration.zero;
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final today = _today;
    Widget body;
    if (_loading && today == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null && today == null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: _fetch, child: const Text('আবার try করো')),
          ]),
        ),
      );
    } else if (today == null) {
      body = const SizedBox.shrink();
    } else {
      final day = DateTime(_now.year, _now.month, _now.day);
      final sehri = today.at('Imsak', day); // Sehri ends at Imsak
      final iftar = today.at('Maghrib', day);
      final bool beforeIftar = _now.isBefore(iftar);
      final DateTime countdownTarget;
      final String countdownLabel;
      if (beforeIftar) {
        countdownTarget = iftar;
        countdownLabel = 'ইফতারের বাকি';
      } else if (_tomorrow != null) {
        countdownTarget = _tomorrow!.at('Imsak', day.add(const Duration(days: 1)));
        countdownLabel = 'সেহরির শেষ সময়ের বাকি';
      } else {
        countdownTarget = iftar;
        countdownLabel = 'ইফতার';
      }

      String? nextKey;
      for (final (key, _) in _prayers) {
        if (_now.isBefore(today.at(key, day))) {
          nextKey = key;
          break;
        }
      }

      body = RefreshIndicator(
        onRefresh: _fetch,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  Text(today.hijri, style: Theme.of(context).textTheme.titleMedium),
                  Text(today.gregorian, style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 8),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.place, size: 18),
                    const SizedBox(width: 4),
                    Flexible(child: Text(_place, textAlign: TextAlign.center)),
                  ]),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(children: [
                  Text(countdownLabel, style: Theme.of(context).textTheme.titleMedium),
                  Text(
                    _countdown(countdownTarget),
                    style: Theme.of(context).textTheme.displayMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                  const SizedBox(height: 12),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    Column(children: [
                      const Text('সেহরি শেষ'),
                      Text(_fmt(sehri),
                          style: Theme.of(context).textTheme.headlineSmall),
                    ]),
                    Column(children: [
                      const Text('ইফতার'),
                      Text(_fmt(iftar),
                          style: Theme.of(context).textTheme.headlineSmall),
                    ]),
                  ]),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            for (final (key, bangla) in _prayers)
              Card(
                color: key == nextKey
                    ? Theme.of(context).colorScheme.secondaryContainer
                    : null,
                child: ListTile(
                  leading: Icon(key == nextKey ? Icons.notifications_active : Icons.schedule),
                  title: Text('$bangla  ($key)'),
                  trailing: Text(_fmt(today.at(key, day)),
                      style: Theme.of(context).textTheme.titleMedium),
                ),
              ),
            const SizedBox(height: 8),
            const Text(
              'Method: Karachi, Hanafi (Aladhan API)',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Muslim Eye'),
        actions: [
          IconButton(
            icon: const Icon(Icons.my_location),
            tooltip: 'GPS location',
            onPressed: _loading ? null : _useGps,
          ),
          IconButton(
            icon: const Icon(Icons.list_alt),
            tooltip: 'বিভাগ / জেলা / উপজেলা বেছে নাও',
            onPressed: _loading ? null : _pickManual,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Update',
            onPressed: _loading ? null : _fetch,
          ),
        ],
      ),
      body: body,
    );
  }
}

class LocationPickerPage extends StatefulWidget {
  const LocationPickerPage({super.key});
  @override
  State<LocationPickerPage> createState() => _LocationPickerPageState();
}

class _LocationPickerPageState extends State<LocationPickerPage> {
  String? _division;
  String? _district;
  Upazila? _upazila;

  @override
  Widget build(BuildContext context) {
    final divisions = bdLocations.keys.toList();
    final districts =
        _division == null ? <String>[] : bdLocations[_division]!.keys.toList();
    final upazilas = (_division == null || _district == null)
        ? <Upazila>[]
        : bdLocations[_division]![_district]!;

    return Scaffold(
      appBar: AppBar(title: const Text('Bangladesh — location বেছে নাও')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          DropdownButtonFormField<String>(
            decoration: const InputDecoration(labelText: 'বিভাগ (Division)'),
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
            decoration: const InputDecoration(labelText: 'জেলা (District)'),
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
            decoration: const InputDecoration(labelText: 'উপজেলা (Upazila)'),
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
                : () => Navigator.pop(
                      context,
                      (
                        '${_upazila!.name}, $_district, $_division',
                        _upazila!.lat,
                        _upazila!.lon,
                      ),
                    ),
          ),
        ]),
      ),
    );
  }
}

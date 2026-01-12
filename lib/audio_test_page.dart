import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class AudioTestPage extends StatefulWidget {
  const AudioTestPage({super.key});

  @override
  State<AudioTestPage> createState() => _AudioTestPageState();
}

class _AudioTestPageState extends State<AudioTestPage> {
  late AudioPlayer _player;
  late DatabaseReference roomRef;
  late WebSocketChannel channel;

  final List<String> songPaths = [
    'assets/audio/testSong.mp3',
    'assets/audio/anotherSong.mp3',
    'assets/audio/yetAnotherSong.mp3',
  ];

  final List<String> songNames = [
    'Test Song',
    'Another Song',
    'Yet Another Song',
  ];

  int currentSongIndex = 0;
  String currentSongName = '';
  String nextSongName = '';

  @override
  void initState() {
    super.initState();

    _player = AudioPlayer();
    roomRef = FirebaseDatabase.instance.ref('rooms/room1');

    channel = WebSocketChannel.connect(
      Uri.parse('ws://172.16.208.227:8080'),
    );

    _initAudio();
    _listenFirebaseState();
    _listenWebSocket();

    // Auto play next when song finishes (host only behavior)
    _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _nextSong();
      }
    });
  }

  Future<void> _initAudio() async {
    await _player.setAsset(songPaths[currentSongIndex]);
  }

  // Firebase → shared state only
  void _listenFirebaseState() {
    roomRef.onValue.listen((event) {
      final data = event.snapshot.value as Map?;
      if (data == null) return;

      setState(() {
        currentSongIndex = data['currentSongIndex'] ?? 0;
        currentSongName = songNames[currentSongIndex];
        nextSongName =
            songNames[(currentSongIndex + 1) % songNames.length];
      });
    });
  }

  // WebSocket → real-time playback
  void _listenWebSocket() {
    channel.stream.listen((message) async {
      final data = jsonDecode(message);

      if (data['type'] == 'play') {
        final int songIndex = data['songIndex'];
        final int startTime = data['startTime'];

        await _player.setAsset(songPaths[songIndex]);

        final delay =
            startTime - DateTime.now().millisecondsSinceEpoch;

        if (delay > 0) {
          await Future.delayed(Duration(milliseconds: delay));
        }

        await _player.seek(Duration.zero);
        await _player.play();
      }

      if (data['type'] == 'pause') {
        await _player.pause();
      }
    });
  }

  // -------- WebSocket commands --------

  void _play() {
    final now = DateTime.now().millisecondsSinceEpoch;

    channel.sink.add(jsonEncode({
      'type': 'play',
      'songIndex': currentSongIndex,
      'startTime': now + 200,
    }));
  }

  void _pause() {
    channel.sink.add(jsonEncode({'type': 'pause'}));
  }

  void _nextSong() {
    final nextIndex =
        (currentSongIndex + 1) % songPaths.length;
    final now = DateTime.now().millisecondsSinceEpoch;

    roomRef.update({
      'currentSongIndex': nextIndex,
      'songName': songNames[nextIndex],
    });

    channel.sink.add(jsonEncode({
      'type': 'play',
      'songIndex': nextIndex,
      'startTime': now + 200,
    }));
  }

  void _previousSong() {
    final prevIndex =
        (currentSongIndex - 1 + songPaths.length) %
            songPaths.length;
    final now = DateTime.now().millisecondsSinceEpoch;

    roomRef.update({
      'currentSongIndex': prevIndex,
      'songName': songNames[prevIndex],
    });

    channel.sink.add(jsonEncode({
      'type': 'play',
      'songIndex': prevIndex,
      'startTime': now + 200,
    }));
  }

  @override
  void dispose() {
    _player.dispose();
    channel.sink.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Synced Music Player')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              currentSongName,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Next: $nextSongName',
              style: const TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 30),

            ElevatedButton(onPressed: _play, child: const Text('Play')),
            ElevatedButton(onPressed: _pause, child: const Text('Pause')),

            const SizedBox(height: 30),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.skip_previous, size: 36),
                  onPressed: _previousSong,
                ),
                const SizedBox(width: 20),
                IconButton(
                  icon: const Icon(Icons.skip_next, size: 36),
                  onPressed: _nextSong,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ember/controllers/player_controller.dart';
import 'package:ember/services/library_service.dart';
import 'package:ember/services/listening_history_service.dart';
import 'package:ember/services/yt_music_service.dart';

class _FakeSeekHandler extends BaseAudioHandler {
  Duration? lastSeek;

  @override
  Future<void> seek(Duration position) async {
    lastSeek = position;
  }
}

void main() {
  group('Artist parsing & sanitization', () {
    test('skips Song/Video type labels and separators in Home responsive rows',
        () {
      final response = {
        'contents': {
          'singleColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Rosa Linn'},
                                  ],
                                },
                              },
                            },
                            'contents': [
                              {
                                'musicResponsiveListItemRenderer': {
                                  'playlistItemData': {'videoId': 'mtn_1'},
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer':
                                          {
                                        'text': {
                                          'runs': [
                                            {
                                              'text': 'Mountains',
                                              'navigationEndpoint': {
                                                'watchEndpoint': {
                                                  'videoId': 'mtn_1',
                                                  'watchEndpointMusicSupportedConfigs':
                                                      {
                                                    'watchEndpointMusicConfig':
                                                        {
                                                      'musicVideoType':
                                                          'MUSIC_VIDEO_TYPE_ATV',
                                                    },
                                                  },
                                                },
                                              },
                                            },
                                          ],
                                        },
                                      },
                                    },
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer':
                                          {
                                        'text': {
                                          'runs': [
                                            {'text': 'Song'},
                                            {'text': ' • '},
                                            {'text': 'Rosa Linn'},
                                            {'text': ' • '},
                                            {'text': '3:20'},
                                          ],
                                        },
                                      },
                                    },
                                  ],
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      };

      final feed = YtMusicService.parseHomeFeedResponse(response);
      expect(feed.shelves.length, 1);
      final song = feed.shelves.single.songs.single;
      expect(song.title, 'Mountains');
      expect(song.artists, ['Rosa Linn']);
    });

    test('skips Song label in two-row watch items', () {
      final response = {
        'contents': {
          'singleColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Quick picks'},
                                  ],
                                },
                              },
                            },
                            'contents': [
                              {
                                'musicTwoRowItemRenderer': {
                                  'title': {
                                    'runs': [
                                      {'text': 'Mountains'},
                                    ],
                                  },
                                  'subtitle': {
                                    'runs': [
                                      {'text': 'Song • Rosa Linn'},
                                    ],
                                  },
                                  'navigationEndpoint': {
                                    'watchEndpoint': {
                                      'videoId': 'mtn_2',
                                      'watchEndpointMusicSupportedConfigs': {
                                        'watchEndpointMusicConfig': {
                                          'musicVideoType':
                                              'MUSIC_VIDEO_TYPE_ATV',
                                        },
                                      },
                                    },
                                  },
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
          },
        },
      };

      final feed = YtMusicService.parseHomeFeedResponse(response);
      expect(feed.shelves.single.songs.single.artists, ['Rosa Linn']);
    });

    test('saved and recent entries clean Song/Video/separator labels on read',
        () {
      final historySong = HistoryEntry.fromMap({
        'videoId': 'mtn_1',
        'title': 'Mountains',
        'artist': 'Song',
        'thumbnail': '',
        'duration': '3:20',
      });
      expect(historySong.artist, '');

      final historyCompound = HistoryEntry.fromMap({
        'videoId': 'mtn_1',
        'title': 'Mountains',
        'artist': 'Song • Rosa Linn',
        'thumbnail': '',
        'duration': '3:20',
      });
      expect(historyCompound.artist, 'Rosa Linn');

      final savedTrack = LibraryTrack.fromMap({
        'videoId': 'mtn_1',
        'title': 'Mountains',
        'artist': 'Video',
        'thumbnail': '',
        'duration': '3:20',
      });
      expect(savedTrack.artist, '');

      final cachedShelf = YtHomeShelf.fromJson({
        'title': 'Rosa Linn',
        'kind': 'songs',
        'songs': [
          {
            'videoId': 'mtn_1',
            'title': 'Mountains',
            'artists': ['Song', 'Rosa Linn'],
            'album': '',
            'thumbnail': '',
            'duration': '3:20',
          },
        ],
        'cards': [],
      });
      expect(cachedShelf.songs.single.artists, ['Rosa Linn']);
    });
  });

  group('Duration resolution & seeking', () {
    test('prefers live player duration over metadata and falls back cleanly',
        () {
      expect(
        PlayerController.resolveDuration(
          playerDuration: const Duration(minutes: 3, seconds: 20),
          metadataDuration: Duration.zero,
        ),
        const Duration(minutes: 3, seconds: 20),
      );

      expect(
        PlayerController.resolveDuration(
          playerDuration: Duration.zero,
          metadataDuration: const Duration(minutes: 2, seconds: 45),
        ),
        const Duration(minutes: 2, seconds: 45),
      );

      expect(
        PlayerController.resolveDuration(
          playerDuration: null,
          metadataDuration: null,
        ),
        Duration.zero,
      );
    });

    test('PlayerController.seek clamps position and forwards to audioHandler',
        () {
      final handler = _FakeSeekHandler();
      final pc = PlayerController(audioHandler: handler);
      pc.progressBarState.value = const ProgressBarState(
        current: Duration(seconds: 10),
        buffered: Duration(seconds: 30),
        total: Duration(minutes: 3),
      );

      pc.seek(const Duration(seconds: 75));
      expect(handler.lastSeek, const Duration(seconds: 75));
      expect(pc.progressBarState.value.current, const Duration(seconds: 75));

      pc.seek(const Duration(minutes: 5));
      expect(handler.lastSeek, const Duration(minutes: 3));
    });
  });
}

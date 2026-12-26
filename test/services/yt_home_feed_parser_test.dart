import 'package:flutter_test/flutter_test.dart';
import 'package:ember/services/yt_music_service.dart';

Map<String, dynamic> _songRow({
  required String videoId,
  required String title,
  required String artist,
  String? videoType,
  String thumbUrl = 'https://lh3.googleusercontent.com/art=w120-h120',
}) {
  return {
    'musicResponsiveListItemRenderer': {
      'playlistItemData': {'videoId': videoId},
      'thumbnail': {
        'musicThumbnailRenderer': {
          'thumbnail': {
            'thumbnails': [
              {'url': thumbUrl, 'width': 120, 'height': 120},
            ],
          },
        },
      },
      'flexColumns': [
        {
          'musicResponsiveListItemFlexColumnRenderer': {
            'text': {
              'runs': [
                {
                  'text': title,
                  if (videoType != null)
                    'navigationEndpoint': {
                      'watchEndpoint': {
                        'videoId': videoId,
                        'watchEndpointMusicSupportedConfigs': {
                          'watchEndpointMusicConfig': {
                            'musicVideoType': videoType,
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
          'musicResponsiveListItemFlexColumnRenderer': {
            'text': {
              'runs': [
                {
                  'text': artist,
                  'navigationEndpoint': {
                    'browseEndpoint': {
                      'browseId': 'UCartist',
                      'browseEndpointContextSupportedConfigs': {
                        'browseEndpointContextMusicConfig': {
                          'pageType': 'MUSIC_PAGE_TYPE_ARTIST',
                        },
                      },
                    },
                  },
                },
              ],
            },
          },
        },
      ],
    },
  };
}

Map<String, dynamic> _twoRowBrowse({
  required String browseId,
  required String pageType,
  required String title,
  String subtitle = 'Artist',
  String aspectRatio = 'MUSIC_TWO_ROW_ITEM_THUMBNAIL_ASPECT_RATIO_SQUARE',
}) {
  return {
    'musicTwoRowItemRenderer': {
      'aspectRatio': aspectRatio,
      'title': {
        'runs': [
          {'text': title},
        ],
      },
      'subtitle': {
        'runs': [
          {'text': subtitle},
        ],
      },
      'thumbnailRenderer': {
        'musicThumbnailRenderer': {
          'thumbnail': {
            'thumbnails': [
              {
                'url': 'https://lh3.googleusercontent.com/cover=w226-h226',
                'width': 226,
                'height': 226,
              },
            ],
          },
        },
      },
      'navigationEndpoint': {
        'browseEndpoint': {
          'browseId': browseId,
          'browseEndpointContextSupportedConfigs': {
            'browseEndpointContextMusicConfig': {'pageType': pageType},
          },
        },
      },
    },
  };
}

Map<String, dynamic> _twoRowWatch({
  required String videoId,
  required String title,
  required String subtitle,
  String? videoType,
  String aspectRatio = 'MUSIC_TWO_ROW_ITEM_THUMBNAIL_ASPECT_RATIO_SQUARE',
}) {
  return {
    'musicTwoRowItemRenderer': {
      'aspectRatio': aspectRatio,
      'title': {
        'runs': [
          {'text': title},
        ],
      },
      'subtitle': {
        'runs': [
          {'text': subtitle},
        ],
      },
      'thumbnailRenderer': {
        'musicThumbnailRenderer': {
          'thumbnail': {
            'thumbnails': [
              {
                'url': 'https://lh3.googleusercontent.com/song=w226-h226',
                'width': 226,
                'height': 226,
              },
            ],
          },
        },
      },
      'navigationEndpoint': {
        'watchEndpoint': {
          'videoId': videoId,
          if (videoType != null)
            'watchEndpointMusicSupportedConfigs': {
              'watchEndpointMusicConfig': {'musicVideoType': videoType},
            },
        },
      },
    },
  };
}

void main() {
  group('YtMusicService.parseHomeFeedResponse', () {
    test('preserves shelf order, titles, songs, playlists, albums and token',
        () {
      final response = {
        'contents': {
          'singleColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'continuations': [
                        {
                          'nextContinuationData': {
                            'continuation': 'CONT_TOKEN_1',
                          },
                        },
                      ],
                      'contents': [
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Song mixes'},
                                  ],
                                },
                              },
                            },
                            'contents': [
                              _songRow(
                                videoId: 'vid_atv_1',
                                title: 'O Sanam',
                                artist: 'Lucky Ali',
                                videoType: 'MUSIC_VIDEO_TYPE_ATV',
                              ),
                            ],
                          },
                        },
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Cosy season'},
                                  ],
                                },
                              },
                            },
                            'contents': [
                              _twoRowBrowse(
                                browseId: 'VLRDCLAK5uy_1',
                                pageType: 'MUSIC_PAGE_TYPE_PLAYLIST',
                                title: 'Rainy Acoustics',
                                subtitle: 'Lata Mangeshkar, Kishore Kumar',
                              ),
                            ],
                          },
                        },
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Albums for you'},
                                  ],
                                },
                              },
                            },
                            'contents': [
                              _twoRowBrowse(
                                browseId: 'MPREb_12345',
                                pageType: 'MUSIC_PAGE_TYPE_ALBUM',
                                title: 'Sunoh',
                                subtitle: 'Album • Lucky Ali',
                              ),
                            ],
                          },
                        },
                        {
                          'musicTastebuilderShelfRenderer': {
                            'title': {'runs': []},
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

      final res = YtMusicService.parseHomeFeedResponse(response);
      expect(res.continuation, 'CONT_TOKEN_1');
      expect(res.shelves.length, 3);

      expect(res.shelves[0].title, 'Song mixes');
      expect(res.shelves[0].kind, YtHomeShelfKind.songs);
      expect(res.shelves[0].songs.single.videoId, 'vid_atv_1');
      expect(res.shelves[0].songs.single.title, 'O Sanam');

      expect(res.shelves[1].title, 'Cosy season');
      expect(res.shelves[1].kind, YtHomeShelfKind.cards);
      expect(res.shelves[1].cards.single.kind, YtHomeCardKind.playlist);
      expect(res.shelves[1].cards.single.id, 'VLRDCLAK5uy_1');

      expect(res.shelves[2].title, 'Albums for you');
      expect(res.shelves[2].kind, YtHomeShelfKind.cards);
      expect(res.shelves[2].cards.single.kind, YtHomeCardKind.album);
      expect(res.shelves[2].cards.single.id, 'MPREb_12345');
    });

    test('parses continuationContents.sectionListContinuation', () {
      final response = {
        'continuationContents': {
          'sectionListContinuation': {
            'continuations': [
              {
                'nextContinuationData': {'continuation': 'CONT_TOKEN_2'},
              },
            ],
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
                    _songRow(
                      videoId: 'vid_2',
                      title: 'Starboy',
                      artist: 'The Weeknd',
                      videoType: 'MUSIC_VIDEO_TYPE_ATV',
                    ),
                  ],
                },
              },
            ],
          },
        },
      };

      final res = YtMusicService.parseHomeFeedResponse(response);
      expect(res.continuation, 'CONT_TOKEN_2');
      expect(res.shelves.length, 1);
      expect(res.shelves.first.title, 'Quick picks');
      expect(res.shelves.first.songs.single.videoId, 'vid_2');
    });

    test('skips unknown, empty, and video-only items and shelves', () {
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
                                    {'text': 'New music videos'},
                                  ],
                                },
                              },
                            },
                            'contents': [
                              _twoRowWatch(
                                videoId: 'omv_1',
                                title: 'Video Only',
                                subtitle: 'Artist • 2.6M views',
                                videoType: 'MUSIC_VIDEO_TYPE_OMV',
                                aspectRatio:
                                    'MUSIC_TWO_ROW_ITEM_THUMBNAIL_ASPECT_RATIO_RECTANGLE_16_9',
                              ),
                              _songRow(
                                videoId: 'ugc_1',
                                title: 'Live UGC',
                                artist: 'Someone',
                                videoType: 'MUSIC_VIDEO_TYPE_UGC',
                              ),
                            ],
                          },
                        },
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Mixed shelf'},
                                  ],
                                },
                              },
                            },
                            'contents': [
                              {'unknownRenderer': {}},
                              _twoRowBrowse(
                                browseId: 'UC_artist_1',
                                pageType: 'MUSIC_PAGE_TYPE_ARTIST',
                                title: 'Some Artist',
                              ),
                              _twoRowBrowse(
                                browseId: 'MPREb_ok',
                                pageType: 'MUSIC_PAGE_TYPE_ALBUM',
                                title: 'Valid Album',
                              ),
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

      final res = YtMusicService.parseHomeFeedResponse(response);
      expect(res.shelves.length, 1);
      expect(res.shelves.single.title, 'Mixed shelf');
      expect(res.shelves.single.cards.length, 1);
      expect(res.shelves.single.cards.single.id, 'MPREb_ok');
    });

    test('prefers audio ATV version over OMV music video in the same shelf',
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
                                    {'text': 'Trending'},
                                  ],
                                },
                              },
                            },
                            'contents': [
                              _songRow(
                                videoId: 'omv_song_1',
                                title: 'Blinding Lights',
                                artist: 'The Weeknd',
                                videoType: 'MUSIC_VIDEO_TYPE_OMV',
                              ),
                              _songRow(
                                videoId: 'atv_song_1',
                                title: 'Blinding Lights',
                                artist: 'The Weeknd',
                                videoType: 'MUSIC_VIDEO_TYPE_ATV',
                              ),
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

      final res = YtMusicService.parseHomeFeedResponse(response);
      expect(res.shelves.length, 1);
      expect(res.shelves.single.songs.length, 1);
      expect(res.shelves.single.songs.single.videoId, 'atv_song_1');
    });

    test('YtHomeShelf serializes and deserializes cleanly for cache', () {
      const shelf = YtHomeShelf(
        title: 'Listen again',
        kind: YtHomeShelfKind.songs,
        songs: [
          YtMusicSong(
            videoId: 'abc',
            title: 'Track 1',
            artists: ['Artist A'],
            album: '',
            thumbnail: 'https://example.com/1.jpg',
            duration: '3:20',
          ),
        ],
      );

      final roundTrip = YtHomeShelf.fromJson(shelf.toJson());
      expect(roundTrip.title, 'Listen again');
      expect(roundTrip.kind, YtHomeShelfKind.songs);
      expect(roundTrip.songs.single.videoId, 'abc');
      expect(roundTrip.songs.single.artists, ['Artist A']);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:ember/services/explore_service.dart';

void main() {
  group('ExploreService parsers', () {
    test('parseMoodsGrouped parses multiple groups and skips invalid items', () {
      final groups = ExploreService.parseMoodsGrouped({
        'contents': {
          'singleColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'gridRenderer': {
                            'header': {
                              'gridHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Moods & moments'}
                                  ]
                                }
                              }
                            },
                            'items': [
                              {
                                'musicNavigationButtonRenderer': {
                                  'buttonText': {
                                    'runs': [
                                      {'text': 'Chill'}
                                    ]
                                  },
                                  'solid': {'leftStripeColor': 0xFF3B82F6},
                                  'clickCommand': {
                                    'browseEndpoint': {
                                      'browseId':
                                          'FEmusic_moods_and_genres_category',
                                      'params': 'pChill'
                                    }
                                  }
                                }
                              },
                              // Duplicate (case-insensitive) should be ignored.
                              {
                                'musicNavigationButtonRenderer': {
                                  'buttonText': {
                                    'runs': [
                                      {'text': 'chill'}
                                    ]
                                  },
                                  'clickCommand': {
                                    'browseEndpoint': {
                                      'browseId':
                                          'FEmusic_moods_and_genres_category',
                                      'params': 'pDup'
                                    }
                                  }
                                }
                              },
                              // Missing browseId should be skipped.
                              {
                                'musicNavigationButtonRenderer': {
                                  'buttonText': {
                                    'runs': [
                                      {'text': 'Broken'}
                                    ]
                                  },
                                  'clickCommand': {}
                                }
                              },
                              // Unknown renderer ignored safely.
                              {'unknownRenderer': {'foo': 'bar'}},
                            ]
                          }
                        },
                        {
                          'gridRenderer': {
                            'header': {
                              'gridHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Genres'}
                                  ]
                                }
                              }
                            },
                            'items': [
                              {
                                'musicNavigationButtonRenderer': {
                                  'buttonText': {
                                    'runs': [
                                      {'text': 'Lo-Fi'}
                                    ]
                                  },
                                  'clickCommand': {
                                    'browseEndpoint': {
                                      'browseId':
                                          'FEmusic_moods_and_genres_category',
                                      'params': 'pLofi'
                                    }
                                  }
                                }
                              }
                            ]
                          }
                        }
                      ]
                    }
                  }
                }
              }
            ]
          }
        }
      });

      expect(groups, hasLength(2));
      expect(groups[0].title, 'Moods & moments');
      expect(groups[0].items.map((e) => e.title), ['Chill']);
      expect(groups[0].items.first.colorValue, 0xFF3B82F6);
      expect(groups[1].title, 'Genres');
      expect(groups[1].items.first.title, 'Lo-Fi');
      // Missing source color gets a deterministic derived color.
      expect(groups[1].items.first.colorValue, isNot(0));
    });

    test('parseMoodPlaylistsPage extracts playlists and continuation token', () {
      final page = ExploreService.parseMoodPlaylistsPage({
        'header': {
          'musicHeaderRenderer': {
            'title': {
              'runs': [
                {'text': 'Chill'}
              ]
            }
          }
        },
        'contents': {
          'singleColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'continuations': [
                        {
                          'nextContinuationData': {'continuation': 'tok123'}
                        }
                      ],
                      'contents': [
                        {
                          'musicTwoRowItemRenderer': {
                            'title': {
                              'runs': [
                                {'text': 'Evening Calm'}
                              ]
                            },
                            'subtitle': {
                              'runs': [
                                {'text': '42 songs'}
                              ]
                            },
                            'navigationEndpoint': {
                              'browseEndpoint': {'browseId': 'VLPL123'}
                            },
                            'thumbnailRenderer': {
                              'musicThumbnailRenderer': {
                                'thumbnail': {
                                  'thumbnails': [
                                    {'url': 'https://example.com/a.jpg', 'width': 400}
                                  ]
                                }
                              }
                            }
                          }
                        }
                      ]
                    }
                  }
                }
              }
            ]
          }
        }
      });

      expect(page.title, 'Chill');
      expect(page.continuation, 'tok123');
      expect(page.playlists, hasLength(1));
      expect(page.playlists.first.playlistId, 'VLPL123');
      expect(page.playlists.first.title, 'Evening Calm');
    });

    test('parseCharts separates songs, videos, and artists and dedupes', () {
      final charts = ExploreService.parseCharts({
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
                                    {'text': 'Trending songs'}
                                  ]
                                }
                              }
                            },
                            'contents': [
                              {
                                'musicResponsiveListItemRenderer': {
                                  'playlistItemData': {'videoId': 's1'},
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer':
                                          {
                                        'text': {
                                          'runs': [
                                            {'text': 'Song One'}
                                          ]
                                        }
                                      }
                                    },
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer':
                                          {
                                        'text': {
                                          'runs': [
                                            {'text': 'Artist A'},
                                            {'text': ' • '},
                                            {'text': '3:12'}
                                          ]
                                        }
                                      }
                                    }
                                  ]
                                }
                              },
                              // Duplicate videoId ignored.
                              {
                                'musicResponsiveListItemRenderer': {
                                  'playlistItemData': {'videoId': 's1'},
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer':
                                          {
                                        'text': {
                                          'runs': [
                                            {'text': 'Song One Dup'}
                                          ]
                                        }
                                      }
                                    }
                                  ]
                                }
                              }
                            ]
                          }
                        },
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Top music videos'}
                                  ]
                                }
                              }
                            },
                            'contents': [
                              {
                                'musicResponsiveListItemRenderer': {
                                  'playlistItemData': {'videoId': 'v1'},
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer':
                                          {
                                        'text': {
                                          'runs': [
                                            {'text': 'Video One'}
                                          ]
                                        }
                                      }
                                    }
                                  ]
                                }
                              }
                            ]
                          }
                        },
                        {
                          'musicCarouselShelfRenderer': {
                            'header': {
                              'musicCarouselShelfBasicHeaderRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Top artists'}
                                  ]
                                }
                              }
                            },
                            'contents': [
                              {
                                'musicResponsiveListItemRenderer': {
                                  'navigationEndpoint': {
                                    'browseEndpoint': {'browseId': 'UC123'}
                                  },
                                  'flexColumns': [
                                    {
                                      'musicResponsiveListItemFlexColumnRenderer':
                                          {
                                        'text': {
                                          'runs': [
                                            {'text': 'Artist Top'}
                                          ]
                                        }
                                      }
                                    }
                                  ]
                                }
                              }
                            ]
                          }
                        }
                      ]
                    }
                  }
                }
              }
            ]
          }
        }
      }, regionCode: 'IN');

      expect(charts.regionLabel, 'India');
      expect(charts.songs, hasLength(1));
      expect(charts.songs.first.videoId, 's1');
      expect(charts.videos, hasLength(1));
      expect(charts.artists, hasLength(1));
      expect(charts.artists.first.name, 'Artist Top');
    });

    test('parseNewReleases extracts type, date, artist and sorts newest first',
        () {
      final releases = ExploreService.parseNewReleases({
        'items': [
          {
            'musicTwoRowItemRenderer': {
              'title': {
                'runs': [
                  {'text': 'Older LP'}
                ]
              },
              'subtitle': {
                'runs': [
                  {'text': 'Album'},
                  {'text': ' • '},
                  {'text': 'Artist Old'},
                  {'text': ' • '},
                  {'text': '2024'}
                ]
              },
              'navigationEndpoint': {
                'browseEndpoint': {'browseId': 'MPREb_old'}
              }
            }
          },
          {
            'musicTwoRowItemRenderer': {
              'title': {
                'runs': [
                  {'text': 'Fresh Single'}
                ]
              },
              'subtitle': {
                'runs': [
                  {'text': 'Single'},
                  {'text': ' • '},
                  {'text': 'Artist New'},
                  {'text': ' • '},
                  {'text': '2026'}
                ]
              },
              'navigationEndpoint': {
                'browseEndpoint': {'browseId': 'MPREb_new'}
              }
            }
          }
        ]
      });

      expect(releases, hasLength(2));
      expect(releases.first.title, 'Fresh Single');
      expect(releases.first.type, 'Single');
      expect(releases.first.date, '2026');
      expect(releases.last.title, 'Older LP');
    });
  });

  group('ExploreService cache & rotation', () {
    test('isExpired detects fresh and stale timestamps accurately', () {
      final now = DateTime.utc(2026, 12, 25, 12, 0);
      expect(ExploreService.isExpired(null, ExploreService.chartsTtl, now: now),
          isTrue);
      expect(
        ExploreService.isExpired(
          now.subtract(const Duration(minutes: 10)),
          ExploreService.chartsTtl,
          now: now,
        ),
        isFalse,
      );
      expect(
        ExploreService.isExpired(
          now.subtract(const Duration(minutes: 31)),
          ExploreService.chartsTtl,
          now: now,
        ),
        isTrue,
      );
    });

    test('rotateSubset is stable per seed and rotates across seeds', () {
      final items = List.generate(10, (i) => i);
      final a = ExploreService.rotateSubset(items, count: 4, seed: 1);
      final b = ExploreService.rotateSubset(items, count: 4, seed: 1);
      final c = ExploreService.rotateSubset(items, count: 4, seed: 3);
      expect(a, equals(b));
      expect(a, isNot(equals(c)));
      expect(a, hasLength(4));
    });

    test('stableColorFor is deterministic for the same category name', () {
      expect(
        ExploreService.stableColorFor('Chill'),
        equals(ExploreService.stableColorFor('chill')),
      );
    });
  });
}

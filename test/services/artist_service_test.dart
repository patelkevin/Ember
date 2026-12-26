import 'package:flutter_test/flutter_test.dart';
import 'package:ember/services/artist_service.dart';

void main() {
  test('parseArtistBrowseResponse extracts real stats and newest release', () {
    final body = {
      'header': {
        'musicImmersiveHeaderRenderer': {
          'title': {
            'runs': [
              {'text': 'Nora Lin'}
            ]
          },
          'monthlyListenerCount': {
            'runs': [
              {'text': '12.1M monthly audience'}
            ]
          },
          'subscriptionButton': {
            'subscribeButtonRenderer': {
              'subscriberCountText': {
                'runs': [
                  {'text': '1.76M'}
                ]
              }
            }
          },
          'thumbnail': {
            'musicThumbnailRenderer': {
              'thumbnail': {
                'thumbnails': [
                  {'url': 'https://example.com/small.jpg', 'width': 200},
                  {'url': 'https://example.com/large.jpg', 'width': 1200},
                ]
              }
            }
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
                    'contents': [
                      {
                        'musicCarouselShelfRenderer': {
                          'header': {
                            'musicCarouselShelfBasicHeaderRenderer': {
                              'title': {
                                'runs': [
                                  {'text': 'Albums'}
                                ]
                              }
                            }
                          },
                          'contents': [
                            {
                              'musicTwoRowItemRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Older LP'}
                                  ]
                                },
                                'subtitle': {
                                  'runs': [
                                    {'text': 'Album • 2024'}
                                  ]
                                },
                                'navigationEndpoint': {
                                  'browseEndpoint': {'browseId': 'MPREb_old'}
                                },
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
                                  {'text': 'Singles & EPs'}
                                ]
                              }
                            }
                          },
                          'contents': [
                            {
                              'musicTwoRowItemRenderer': {
                                'title': {
                                  'runs': [
                                    {'text': 'Velvet Static'}
                                  ]
                                },
                                'subtitle': {
                                  'runs': [
                                    {'text': 'Single • 2026'}
                                  ]
                                },
                                'navigationEndpoint': {
                                  'browseEndpoint': {'browseId': 'MPREb_new'}
                                },
                              }
                            }
                          ]
                        }
                      },
                    ]
                  }
                }
              }
            }
          ]
        }
      }
    };

    final page =
        ArtistService.parseArtistBrowseResponse(body, fallbackName: 'Fallback');
    expect(page, isNotNull);
    expect(page!.name, 'Nora Lin');
    expect(page.heroImageUrl, 'https://example.com/large.jpg');
    expect(page.subscribers, '1.76M subscribers');
    expect(page.monthlyAudience, '12.1M monthly audience');
    expect(page.latestRelease?.title, 'Velvet Static');
    expect(page.latestRelease?.subtitle, 'Single · 2026');
    expect(page.latestRelease?.browseId, 'MPREb_new');
    expect(page.latestRelease?.year, 2026);
  });
}

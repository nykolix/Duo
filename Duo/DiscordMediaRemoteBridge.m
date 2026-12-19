#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <dlfcn.h>

typedef void (^UNONowPlayingCallback)(NSDictionary * _Nullable info, NSString * _Nullable appName);
typedef void (*UNOMRGetInfo)(dispatch_queue_t queue, void (^handler)(NSDictionary *info));
typedef void (*UNOMRRegister)(dispatch_queue_t queue);
typedef void (*UNOMRGetPID)(dispatch_queue_t queue, void (^handler)(int pid));

static void *UNOMediaRemoteHandle(void) {
    static void *handle = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        handle = dlopen(
            "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
            RTLD_NOW | RTLD_GLOBAL
        );
    });
    return handle;
}

static void UNORegisterNotifications(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = UNOMediaRemoteHandle();
        if (!handle) return;
        UNOMRRegister registerFn = (UNOMRRegister)dlsym(
            handle,
            "MRMediaRemoteRegisterForNowPlayingNotifications"
        );
        if (registerFn) {
            registerFn(dispatch_get_main_queue());
        }
    });
}

static NSString *UNOStringValue(id value) {
    if ([value isKindOfClass:[NSString class]]) {
        return (NSString *)value;
    }
    return nil;
}

static NSNumber *UNONumberValue(id value) {
    if ([value isKindOfClass:[NSNumber class]]) {
        return (NSNumber *)value;
    }
    if ([value isKindOfClass:[NSString class]]) {
        double doubleValue = [(NSString *)value doubleValue];
        if (doubleValue != 0) {
            return @(doubleValue);
        }
    }
    return nil;
}

static BOOL UNOHasTrack(NSDictionary *info) {
    if (![info isKindOfClass:[NSDictionary class]]) return NO;
    NSString *title = UNOStringValue(info[@"kMRMediaRemoteNowPlayingInfoTitle"]);
    NSString *artist = UNOStringValue(info[@"kMRMediaRemoteNowPlayingInfoArtist"]);
    return title.length > 0 && artist.length > 0;
}

static NSDictionary *UNONormalizedFromPlaybackInfo(NSDictionary *info) {
    if (![info isKindOfClass:[NSDictionary class]]) return nil;

    NSString *title = UNOStringValue(info[MPMediaItemPropertyTitle]);
    NSString *artist = UNOStringValue(info[MPMediaItemPropertyArtist]);
    if (title.length == 0 || artist.length == 0) return nil;

    NSMutableDictionary *normalized = [NSMutableDictionary dictionary];
    normalized[@"kMRMediaRemoteNowPlayingInfoTitle"] = title;
    normalized[@"kMRMediaRemoteNowPlayingInfoArtist"] = artist;
    normalized[@"kMRMediaRemoteNowPlayingInfoAlbum"] =
        UNOStringValue(info[MPMediaItemPropertyAlbumTitle]) ?: @"";

    NSNumber *duration = UNONumberValue(info[MPMediaItemPropertyPlaybackDuration]);
    if (duration) normalized[@"kMRMediaRemoteNowPlayingInfoDuration"] = duration;

    NSNumber *elapsed = UNONumberValue(info[MPNowPlayingInfoPropertyElapsedPlaybackTime]);
    if (elapsed) normalized[@"kMRMediaRemoteNowPlayingInfoElapsedTime"] = elapsed;

    NSNumber *rate = UNONumberValue(info[MPNowPlayingInfoPropertyPlaybackRate]);
    if (rate) normalized[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] = rate;

    NSString *external = UNOStringValue(info[MPNowPlayingInfoPropertyExternalContentIdentifier]);
    if (external.length > 0) {
        normalized[@"kMRMediaRemoteNowPlayingInfoExternalContentIdentifier"] = external;
    }

    for (id value in info.allValues) {
        if ([value isKindOfClass:[NSString class]] &&
            ![value isEqual:title] &&
            ![value isEqual:artist]) {
            [normalized setObject:value forKey:[NSString stringWithFormat:@"hint_%@", value]];
        }
    }

    return normalized;
}

static NSDictionary *UNONormalizedFromNowPlayingInfo(NSDictionary *info) {
    if (![info isKindOfClass:[NSDictionary class]]) return nil;
    if (!UNOHasTrack(info)) return nil;

    NSMutableDictionary *normalized = [info mutableCopy];
    NSNumber *duration = UNONumberValue(normalized[@"kMRMediaRemoteNowPlayingInfoDuration"]);
    if (duration) normalized[@"kMRMediaRemoteNowPlayingInfoDuration"] = duration;

    NSNumber *elapsed = UNONumberValue(normalized[@"kMRMediaRemoteNowPlayingInfoElapsedTime"]);
    if (elapsed) normalized[@"kMRMediaRemoteNowPlayingInfoElapsedTime"] = elapsed;

    NSNumber *rate = UNONumberValue(normalized[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"]);
    if (rate) normalized[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] = rate;

    return normalized;
}

static NSDictionary *UNONormalizedFromContentItem(id item, NSString **appNameOut) {
    if (!item) return nil;

    NSMutableDictionary *info = [NSMutableDictionary dictionary];

    @try {
        if ([item respondsToSelector:NSSelectorFromString(@"nowPlayingInfo")]) {
            NSDictionary *nowPlayingInfo =
                ((id (*)(id, SEL))objc_msgSend)(item, NSSelectorFromString(@"nowPlayingInfo"));
            if ([nowPlayingInfo isKindOfClass:[NSDictionary class]]) {
                [info addEntriesFromDictionary:nowPlayingInfo];
            }
        }
    } @catch (__unused NSException *exception) {
    }

    if (!UNOHasTrack(info)) {
        @try {
            if ([item respondsToSelector:NSSelectorFromString(@"metadata")]) {
                id metadata =
                    ((id (*)(id, SEL))objc_msgSend)(item, NSSelectorFromString(@"metadata"));
                if (metadata) {
                    NSString *title = nil;
                    NSString *artist = nil;
                    NSString *album = nil;
                    NSNumber *duration = nil;
                    NSNumber *elapsed = nil;
                    NSNumber *rate = nil;

                    @try {
                        if ([metadata respondsToSelector:NSSelectorFromString(@"title")]) {
                            title = UNOStringValue(
                                ((id (*)(id, SEL))objc_msgSend)(metadata, NSSelectorFromString(@"title"))
                            );
                        }
                        if ([metadata respondsToSelector:NSSelectorFromString(@"trackArtistName")]) {
                            artist = UNOStringValue(
                                ((id (*)(id, SEL))objc_msgSend)(
                                    metadata,
                                    NSSelectorFromString(@"trackArtistName")
                                )
                            );
                        }
                        if ([metadata respondsToSelector:NSSelectorFromString(@"albumName")]) {
                            album = UNOStringValue(
                                ((id (*)(id, SEL))objc_msgSend)(
                                    metadata,
                                    NSSelectorFromString(@"albumName")
                                )
                            );
                        }
                        if ([metadata respondsToSelector:NSSelectorFromString(@"duration")]) {
                            duration = UNONumberValue(
                                ((id (*)(id, SEL))objc_msgSend)(metadata, NSSelectorFromString(@"duration"))
                            );
                        }
                        if ([metadata respondsToSelector:NSSelectorFromString(@"elapsedTime")]) {
                            elapsed = UNONumberValue(
                                ((id (*)(id, SEL))objc_msgSend)(
                                    metadata,
                                    NSSelectorFromString(@"elapsedTime")
                                )
                            );
                        }
                        if ([metadata respondsToSelector:NSSelectorFromString(@"playbackRate")]) {
                            rate = UNONumberValue(
                                ((id (*)(id, SEL))objc_msgSend)(
                                    metadata,
                                    NSSelectorFromString(@"playbackRate")
                                )
                            );
                        }
                    } @catch (__unused NSException *exception) {
                    }

                    if (title.length > 0) {
                        info[@"kMRMediaRemoteNowPlayingInfoTitle"] = title;
                    }
                    if (artist.length > 0) {
                        info[@"kMRMediaRemoteNowPlayingInfoArtist"] = artist;
                    }
                    if (album.length > 0) {
                        info[@"kMRMediaRemoteNowPlayingInfoAlbum"] = album;
                    }
                    if (duration) {
                        info[@"kMRMediaRemoteNowPlayingInfoDuration"] = duration;
                    }
                    if (elapsed) {
                        info[@"kMRMediaRemoteNowPlayingInfoElapsedTime"] = elapsed;
                    }
                    if (rate) {
                        info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] = rate;
                    }
                }
            }
        } @catch (__unused NSException *exception) {
        }
    }

    NSDictionary *normalized = UNONormalizedFromNowPlayingInfo(info);
    return normalized;
}

static NSString *UNOAppNameForRequest(Class requestClass) {
    NSString *appName = nil;

    @try {
        id path = ((id (*)(id, SEL))objc_msgSend)(
            (id)requestClass,
            NSSelectorFromString(@"localNowPlayingPlayerPath")
        );
        if (path) {
            if ([path respondsToSelector:NSSelectorFromString(@"client")]) {
                id client = ((id (*)(id, SEL))objc_msgSend)(
                    path,
                    NSSelectorFromString(@"client")
                );
                if (client) {
                    if ([client respondsToSelector:NSSelectorFromString(@"bundleIdentifier")]) {
                        NSString *bundle = UNOStringValue(
                            ((id (*)(id, SEL))objc_msgSend)(
                                client,
                                NSSelectorFromString(@"bundleIdentifier")
                            )
                        );
                        if (bundle.length > 0) appName = bundle;
                    }
                    if (appName.length == 0 &&
                        [client respondsToSelector:NSSelectorFromString(@"displayName")]) {
                        appName = UNOStringValue(
                            ((id (*)(id, SEL))objc_msgSend)(
                                client,
                                NSSelectorFromString(@"displayName")
                            )
                        );
                    }
                }
            }
        }
    } @catch (__unused NSException *exception) {
        appName = nil;
    }

    return appName;
}

static BOOL UNOTryNowPlayingRequest(UNONowPlayingCallback completion) {
    Class requestClass = NSClassFromString(@"MRNowPlayingRequest");
    if (!requestClass) return NO;

    NSString *appName = UNOAppNameForRequest(requestClass);

    @try {
        id item = ((id (*)(id, SEL))objc_msgSend)(
            (id)requestClass,
            NSSelectorFromString(@"localNowPlayingItem")
        );
        if (!item) return NO;

        NSDictionary *normalized = UNONormalizedFromContentItem(item, NULL);
        if (!normalized) return NO;

        completion(normalized, appName);
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static NSDictionary *UNONormalizedFromControllerResponse(id response, NSString **appNameOut) {
    if (!response) return nil;

    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    NSNumber *playbackRate = nil;
    NSNumber *playbackState = nil;

    @try {
        if ([response respondsToSelector:NSSelectorFromString(@"playbackRate")]) {
            playbackRate = UNONumberValue(
                ((id (*)(id, SEL))objc_msgSend)(response, NSSelectorFromString(@"playbackRate"))
            );
        }
        if ([response respondsToSelector:NSSelectorFromString(@"playbackState")]) {
            playbackState = UNONumberValue(
                ((id (*)(id, SEL))objc_msgSend)(response, NSSelectorFromString(@"playbackState"))
            );
        }
    } @catch (__unused NSException *exception) {
    }

    if (playbackRate.doubleValue == 0 && playbackState.integerValue == 1) {
        playbackRate = @1;
    }
    if (playbackRate) {
        info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] = playbackRate;
    }

    @try {
        if ([response respondsToSelector:NSSelectorFromString(@"playbackQueue")]) {
            id queue = ((id (*)(id, SEL))objc_msgSend)(
                response,
                NSSelectorFromString(@"playbackQueue")
            );
            if (queue &&
                [queue respondsToSelector:NSSelectorFromString(@"contentItems")]) {
                NSArray *items = ((id (*)(id, SEL))objc_msgSend)(
                    queue,
                    NSSelectorFromString(@"contentItems")
                );
                if ([items isKindOfClass:[NSArray class]] && items.count > 0) {
                    NSInteger location = 0;
                    if ([queue respondsToSelector:NSSelectorFromString(@"location")]) {
                        location = [UNONumberValue(
                            ((id (*)(id, SEL))objc_msgSend)(
                                queue,
                                NSSelectorFromString(@"location")
                            )
                        ) integerValue];
                    }
                    id item = (location >= 0 && location < (NSInteger)items.count)
                        ? items[(NSUInteger)location]
                        : items.firstObject;

                    NSDictionary *itemInfo = UNONormalizedFromContentItem(item, appNameOut);
                    if (itemInfo) {
                        [info addEntriesFromDictionary:itemInfo];
                    }
                }
            }
        }
    } @catch (__unused NSException *exception) {
    }

    return UNONormalizedFromNowPlayingInfo(info);
}

static BOOL UNOTryControllerAPI(UNONowPlayingCallback completion) {
    Class destinationClass = NSClassFromString(@"MRDestination");
    Class configClass = NSClassFromString(@"MRNowPlayingControllerConfiguration");
    Class controllerClass = NSClassFromString(@"MRNowPlayingController");
    if (!destinationClass || !configClass || !controllerClass) return NO;

    @try {
        id destination = ((id (*)(id, SEL))objc_msgSend)(
            (id)destinationClass,
            NSSelectorFromString(@"userSelectedDestination")
        );
        if (!destination) return NO;

        id config = ((id (*)(id, SEL))objc_msgSend)(
            (id)configClass,
            NSSelectorFromString(@"alloc")
        );
        config = ((id (*)(id, SEL, id))objc_msgSend)(
            config,
            NSSelectorFromString(@"initWithDestination:"),
            destination
        );
        if (!config) return NO;

        @try {
            if ([config respondsToSelector:NSSelectorFromString(@"setSingleShot:")]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(
                    config,
                    NSSelectorFromString(@"setSingleShot:"),
                    NO
                );
            }
            if ([config respondsToSelector:NSSelectorFromString(@"setRequestPlaybackState:")]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(
                    config,
                    NSSelectorFromString(@"setRequestPlaybackState:"),
                    YES
                );
            }
            if ([config respondsToSelector:NSSelectorFromString(@"setRequestPlaybackQueue:")]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(
                    config,
                    NSSelectorFromString(@"setRequestPlaybackQueue:"),
                    YES
                );
            }
        } @catch (__unused NSException *exception) {
        }

        id controller = ((id (*)(id, SEL))objc_msgSend)(
            (id)controllerClass,
            NSSelectorFromString(@"alloc")
        );
        controller = ((id (*)(id, SEL, id))objc_msgSend)(
            controller,
            NSSelectorFromString(@"initWithConfiguration:"),
            config
        );
        if (!controller) return NO;

        ((void (*)(id, SEL))objc_msgSend)(
            controller,
            NSSelectorFromString(@"beginLoadingUpdates")
        );

        __block BOOL finished = NO;
        __block NSInteger attempts = 0;

        __block void (^pollResponse)(void);
        pollResponse = ^{
            if (finished) return;

            id response = nil;
            @try {
                if ([controller respondsToSelector:NSSelectorFromString(@"response")]) {
                    response = ((id (*)(id, SEL))objc_msgSend)(
                        controller,
                        NSSelectorFromString(@"response")
                    );
                }
            } @catch (__unused NSException *exception) {
                response = nil;
            }

            if (response) {
                NSString *appName = nil;
                NSDictionary *info = UNONormalizedFromControllerResponse(
                    response,
                    &appName
                );
                if (info) {
                    finished = YES;
                    @try {
                        if ([controller respondsToSelector:NSSelectorFromString(@"endLoadingUpdates")]) {
                            ((void (*)(id, SEL))objc_msgSend)(
                                controller,
                                NSSelectorFromString(@"endLoadingUpdates")
                            );
                        }
                    } @catch (__unused NSException *exception) {
                    }
                    completion(info, appName);
                    return;
                }
            }

            attempts += 1;
            if (attempts >= 15) {
                finished = YES;
                @try {
                    if ([controller respondsToSelector:NSSelectorFromString(@"endLoadingUpdates")]) {
                        ((void (*)(id, SEL))objc_msgSend)(
                            controller,
                            NSSelectorFromString(@"endLoadingUpdates")
                        );
                    }
                } @catch (__unused NSException *exception) {
                }
                completion(nil, nil);
                return;
            }

            dispatch_after(
                dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)),
                dispatch_get_main_queue(),
                pollResponse
            );
        };

        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)),
            dispatch_get_main_queue(),
            pollResponse
        );

        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static void UNOFetchWithFallback(
    void *handle,
    UNONowPlayingCallback completion,
    BOOL allowController
) {
    UNOMRGetInfo getInfo = NULL;
    if (handle) {
        getInfo = (UNOMRGetInfo)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo");
    }

    if (!getInfo) {
        if (allowController && UNOTryControllerAPI(completion)) {
            return;
        }
        completion(nil, nil);
        return;
    }

    __block BOOL finished = NO;

    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
        dispatch_get_main_queue(),
        ^{
            if (finished) return;
            finished = YES;
            if (allowController && UNOTryControllerAPI(completion)) {
                return;
            }
            completion(nil, nil);
        }
    );

    getInfo(dispatch_get_main_queue(), ^(NSDictionary *information) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (finished) return;
            finished = YES;

            NSDictionary *normalized = UNONormalizedFromNowPlayingInfo(information);
            if (normalized) {
                completion(normalized, nil);
                return;
            }

            if (allowController && UNOTryControllerAPI(completion)) {
                return;
            }
            completion(nil, nil);
        });
    });
}

void uno_mediaremote_fetch(UNONowPlayingCallback completion) {
    UNORegisterNotifications();

    NSDictionary *playbackInfo =
        MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    NSDictionary *normalized = UNONormalizedFromPlaybackInfo(playbackInfo);
    if (normalized) {
        completion(normalized, nil);
        return;
    }

    if (UNOTryNowPlayingRequest(completion)) {
        return;
    }

    void *handle = UNOMediaRemoteHandle();
    UNOFetchWithFallback(handle, completion, YES);
}

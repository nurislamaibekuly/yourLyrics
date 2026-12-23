// Lists the apps that have something to play and follows one of them, whichever app the
// system itself has in front. mediaremote-adapter only reports that front app.
//
// Loaded into /usr/bin/perl by media-sources.pl, the same way as mediaremote-adapter:
// the system only answers processes of its own.
//
// Reads lines from stdin:   watch 1|0      report the list of apps while it changes
//                           follow <id>    report this app's song (no id: stop)
//                           send <id> <command number>
//                           seek <id> <microseconds>
// Writes JSON lines:        {"type":"sources","sources":[{id,name,title,artist,playing}]}
//                           {"type":"song","id":...,"payload":{...} or null when it has none}
// Ends when stdin closes.
#import <CoreServices/CoreServices.h>
#import <Foundation/Foundation.h>
#import <objc/message.h>
#include <dlfcn.h>

typedef void (^ClientsReply)(NSArray *clients);

static void (*GetClients)(dispatch_queue_t, ClientsReply);
static id (*GetLocalOrigin)(void);
static void (*RegisterForNotifications)(dispatch_queue_t);

static dispatch_queue_t queue;
static BOOL watching;
static NSString *followed;
static NSData *lastSources;
static NSDictionary *lastSong;
static BOOL sentSong;
static NSString *artKey;      // the song the cover below belongs to
static NSString *artData;     // base64
static int artTries;
static BOOL refreshing, refreshAgain;
static NSMutableDictionary<NSString *, NSString *> *names;

static id Value(id object, NSString *key)
{
    @try {
        id value = [object valueForKey:key];
        return value == NSNull.null ? nil : value;
    } @catch (NSException *) {
        return nil;
    }
}

static void Write(NSDictionary *line)
{
    NSData *json = [NSJSONSerialization dataWithJSONObject:line options:0 error:nil];
    if (!json)
        return;
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

// Web pages play through a helper process: the browser is the app people know.
static NSString *SourceId(id client)
{
    NSString *parent = Value(client, @"parentApplicationBundleIdentifier");
    return parent.length ? parent : Value(client, @"bundleIdentifier");
}

static NSString *SourceName(NSString *bundle, id client)
{
    NSString *known = names[bundle];
    if (known)
        return known;
    NSString *name = nil;
    NSArray *urls = CFBridgingRelease(LSCopyApplicationURLsForBundleIdentifier((__bridge CFStringRef)bundle, NULL));
    if (urls.count) {
        name = [NSFileManager.defaultManager displayNameAtPath:[urls.firstObject path]];
        if ([name.pathExtension isEqualToString:@"app"])
            name = name.stringByDeletingPathExtension;
    }
    if (!name.length)
        name = Value(client, @"displayName");
    if (!name.length)
        name = bundle;
    names[bundle] = name;
    return name;
}

static id RequestFor(id client)
{
    id path = ((id (*)(id, SEL, id, id, id))objc_msgSend)([NSClassFromString(@"MRPlayerPath") alloc],
        NSSelectorFromString(@"initWithOrigin:client:player:"), GetLocalOrigin(), client, nil);
    return ((id (*)(id, SEL, id))objc_msgSend)([NSClassFromString(@"MRNowPlayingRequest") alloc],
        NSSelectorFromString(@"initWithPlayerPath:"), path);
}

static void Ask(id request, NSString *selector, id reply)
{
    ((void (*)(id, SEL, id, id))objc_msgSend)(request, NSSelectorFromString(selector), queue, reply);
}

static id Info(NSDictionary *info, NSString *key)
{
    id value = info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:key]];
    return value == NSNull.null ? nil : value;
}

@interface Source : NSObject
@property NSString *identifier, *name;
@property id client, request;
@property NSDictionary *info;
@property BOOL playing;
@end
@implementation Source
@end

// Calls back on the queue with the apps that have a song, one entry per app.
static void Collect(void (^done)(NSArray<Source *> *))
{
    GetClients(queue, ^(NSArray *clients) {
        NSMutableArray<Source *> *all = [NSMutableArray new];
        dispatch_group_t group = dispatch_group_create();
        for (id client in clients) {
            Source *source = [Source new];
            source.identifier = SourceId(client);
            if (!source.identifier.length)
                continue;
            source.client = client;
            source.name = SourceName(source.identifier, client);
            source.request = RequestFor(client);
            [all addObject:source];
            dispatch_group_enter(group);
            Ask(source.request, @"requestNowPlayingInfoOnQueue:completion:", ^(id info) {
                if ([info isKindOfClass:NSDictionary.class])
                    source.info = info;
                dispatch_group_leave(group);
            });
            dispatch_group_enter(group);
            Ask(source.request, @"requestIsPlayingOnQueue:completion:", ^(BOOL playing) {
                source.playing = playing;
                dispatch_group_leave(group);
            });
        }
        dispatch_group_notify(group, queue, ^{
            NSMutableDictionary<NSString *, Source *> *best = [NSMutableDictionary new];
            NSMutableArray<NSString *> *order = [NSMutableArray new];
            for (Source *source in all) {
                if (![Info(source.info, @"Title") length])
                    continue;
                Source *other = best[source.identifier];
                if (!other)
                    [order addObject:source.identifier];
                if (!other || (source.playing && !other.playing))
                    best[source.identifier] = source;
            }
            NSMutableArray<Source *> *result = [NSMutableArray new];
            for (NSString *identifier in order)
                [result addObject:best[identifier]];
            done(result);
        });
    });
}

static NSString *TextOf(NSDictionary *info, NSString *key)
{
    id value = Info(info, key);
    return [value isKindOfClass:NSString.class] ? value : @"";
}

static void ReportSources(NSArray<Source *> *sources)
{
    NSMutableArray *list = [NSMutableArray new];
    for (Source *source in sources)
        [list addObject:@{@"id": source.identifier, @"name": source.name,
                          @"title": TextOf(source.info, @"Title"), @"artist": TextOf(source.info, @"Artist"),
                          @"playing": @(source.playing)}];
    NSDictionary *line = @{@"type": @"sources", @"sources": list};
    NSData *json = [NSJSONSerialization dataWithJSONObject:line options:NSJSONWritingSortedKeys error:nil];
    if ([json isEqual:lastSources])
        return;
    lastSources = json;
    Write(line);
}

static void Refresh(void);

static void ReportSong(Source *source)
{
    if (!source) {
        if (!sentSong || lastSong)
            Write(@{@"type": @"song", @"id": followed, @"payload": NSNull.null});
        sentSong = YES;
        lastSong = nil;
        return;
    }
    NSDictionary *info = source.info;
    NSMutableDictionary *song = [NSMutableDictionary new];
    song[@"title"] = TextOf(info, @"Title");
    song[@"artist"] = TextOf(info, @"Artist");
    song[@"album"] = TextOf(info, @"Album");
    song[@"bundleIdentifier"] = Value(source.client, @"bundleIdentifier") ?: source.identifier;
    song[@"playing"] = @(source.playing);
    NSNumber *rate = Info(info, @"PlaybackRate");
    if ([rate isKindOfClass:NSNumber.class] && isfinite(rate.doubleValue))
        song[@"playbackRate"] = rate;
    for (NSString *key in @[@"ElapsedTime", @"Duration"]) {
        NSNumber *seconds = Info(info, key);
        if ([seconds isKindOfClass:NSNumber.class] && isfinite(seconds.doubleValue))
            song[[key isEqualToString:@"Duration"] ? @"duration" : @"elapsedTime"] = seconds;
    }
    NSDate *sampled = Info(info, @"Timestamp");
    if ([sampled isKindOfClass:NSDate.class])
        song[@"timestampEpochMicros"] = @(floor(sampled.timeIntervalSince1970 * 1e6));

    NSString *key = [@[source.identifier, song[@"title"], song[@"artist"], song[@"album"],
                       TextOf(info, @"ArtworkIdentifier")] componentsJoinedByString:@"\x1f"];
    if (![key isEqualToString:artKey]) {
        artKey = key;
        artData = nil;
        artTries = 0;
    }
    NSData *inlined = Info(info, @"ArtworkData");
    if (!artData && [inlined isKindOfClass:NSData.class] && inlined.length)
        artData = [inlined base64EncodedStringWithOptions:0];
    if (artData) {
        song[@"artworkData"] = artData;
    } else if (artTries < 12) {
        ++artTries;
        Ask(source.request, @"requestNowPlayingItemArtworkOnQueue:completion:", ^(id artwork) {
            NSData *data = [artwork isKindOfClass:NSData.class] ? artwork : Value(artwork, @"imageData");
            if (![data isKindOfClass:NSData.class] || !data.length || ![key isEqualToString:artKey] || artData)
                return;
            artData = [data base64EncodedStringWithOptions:0];
            Refresh();
        });
    }
    if (sentSong && [song isEqual:lastSong])
        return;
    sentSong = YES;
    lastSong = song;
    Write(@{@"type": @"song", @"id": source.identifier, @"payload": song});
}

static void Refresh(void)
{
    if (!watching && !followed)
        return;
    if (refreshing) {
        refreshAgain = YES;
        return;
    }
    refreshing = YES;
    Collect(^(NSArray<Source *> *sources) {
        refreshing = NO;
        if (watching)
            ReportSources(sources);
        if (followed) {
            Source *match = nil;
            for (Source *source in sources)
                if ([source.identifier isEqualToString:followed])
                    match = source;
            ReportSong(match);
        }
        if (refreshAgain) {
            refreshAgain = NO;
            Refresh();
        }
    });
}

static void Command(NSString *identifier, uint32_t command, NSDictionary *options)
{
    Collect(^(NSArray<Source *> *sources) {
        for (Source *source in sources) {
            if (![source.identifier isEqualToString:identifier])
                continue;
            ((void (*)(id, SEL, uint32_t, id, id, id))objc_msgSend)(source.request,
                NSSelectorFromString(@"sendCommand:options:queue:completion:"), command, options, queue,
                ^(id result) { Refresh(); }); // the result is all it passes, no error
            return;
        }
    });
}

static void HandleLine(NSString *line)
{
    NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
    NSString *verb = words.firstObject;
    if ([verb isEqualToString:@"watch"]) {
        watching = words.count > 1 && words[1].intValue;
        lastSources = nil;
        Refresh();
    } else if ([verb isEqualToString:@"follow"]) {
        followed = words.count > 1 && words[1].length ? words[1] : nil;
        lastSong = nil;
        sentSong = NO;
        Refresh();
    } else if ([verb isEqualToString:@"send"] && words.count == 3) {
        Command(words[1], (uint32_t)words[2].intValue, nil);
    } else if ([verb isEqualToString:@"seek"] && words.count == 3) {
        Command(words[1], 24, @{@"kMRMediaRemoteOptionPlaybackPosition": @(words[2].doubleValue / 1e6)});
    }
}

__attribute__((visibility("default"))) void media_sources_run(void)
{
    void *library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (library) {
        GetClients = (void (*)(dispatch_queue_t, ClientsReply))dlsym(library, "MRMediaRemoteGetNowPlayingClients");
        GetLocalOrigin = (id (*)(void))dlsym(library, "MRMediaRemoteGetLocalOrigin");
        RegisterForNotifications = (void (*)(dispatch_queue_t))dlsym(library, "MRMediaRemoteRegisterForNowPlayingNotifications");
    }
    Class request = NSClassFromString(@"MRNowPlayingRequest");
    if (!GetClients || !GetLocalOrigin
        || ![NSClassFromString(@"MRPlayerPath") instancesRespondToSelector:NSSelectorFromString(@"initWithOrigin:client:player:")]
        || ![request instancesRespondToSelector:NSSelectorFromString(@"requestNowPlayingInfoOnQueue:completion:")]
        || ![request instancesRespondToSelector:NSSelectorFromString(@"requestIsPlayingOnQueue:completion:")]
        || ![request instancesRespondToSelector:NSSelectorFromString(@"requestNowPlayingItemArtworkOnQueue:completion:")]
        || ![request instancesRespondToSelector:NSSelectorFromString(@"sendCommand:options:queue:completion:")]) {
        fprintf(stderr, "media-sources: not supported by this version of macOS\n");
        exit(2);
    }
    queue = dispatch_queue_create("media-sources", DISPATCH_QUEUE_SERIAL);
    names = [NSMutableDictionary new];

    // One look shortly after a burst of changes, plus a slow one in case a change went unannounced.
    __block BOOL due = NO;
    [NSNotificationCenter.defaultCenter addObserverForName:nil object:nil queue:nil usingBlock:^(NSNotification *note) {
        if (![note.name containsString:@"MRMediaRemote"] && ![note.name containsString:@"NowPlaying"])
            return;
        dispatch_async(queue, ^{
            if (due)
                return;
            due = YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), queue, ^{
                due = NO;
                Refresh();
            });
        });
    }];
    if (RegisterForNotifications)
        RegisterForNotifications(queue);
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, 100 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer, ^{ Refresh(); });
    dispatch_resume(timer);

    char buffer[1024];
    while (fgets(buffer, sizeof buffer, stdin)) {
        @autoreleasepool {
            NSString *line = [@(buffer) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (line.length)
                dispatch_async(queue, ^{ HandleLine(line); });
        }
    }
    exit(0);
}

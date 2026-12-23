#pragma once

#import <AppKit/AppKit.h>
#import <CoreServices/CoreServices.h>
#import <Foundation/Foundation.h>

#include <libproc.h>
#include <unistd.h>

#include <atomic>
#include <cmath>
#include <cstring>
#include <utility>

// Turns the player itself down while Sing mode plays in its place.
//
// A process tap mutes the player for the speakers only: screen recorders take each
// app's sound before that, so a video would get the untouched song on top. The capture
// is floating point, so it can be turned back up without loss.
//
// Measured in the captured sound: Spotify's volume is a cube, 15 % is about 49 dB down
// and 10 % and below sends nothing at all. Apple Music's runs evenly over 30 dB, so
// 1 % is the least it can do.
//
// The volume to go back to is kept in a file, in case this helper gets killed.
// Everything runs on the main thread, except asking for the permission.
class QuietPlayer {
public:
    explicit QuietPlayer(NSString *bundleId) : m_player(find(bundleId)) {}

    // Asks once whether yourLyrics may control the player. Never blocks.
    void askPermission()
    {
        if (m_player == nullptr || std::exchange(m_asked, true))
            return;
        const Player *player = m_player;
        m_allowed = permitted(*player, false);
        if (m_allowed)
            return;
        auto *allowed = &m_allowed;
        // Waits for the answer, which can take minutes.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            allowed->store(permitted(*player, true));
        });
    }

    // The permission has just come, or the slider in the player was moved and let go.
    bool needsUpdate()
    {
        if (!m_allowed.load())
            return false;
        const int now = volume(*m_player);
        const bool resting = now == std::exchange(m_last, now);
        return now >= 0 && now != m_seen && (m_seen < 0 || resting);
    }

    // Turns the player down. Returns true if its sound needs a moment to follow.
    bool turnDown()
    {
        if (!m_allowed.load())
            return false;
        const int now = volume(*m_player);
        if (now < 0 || now == m_seen)
            return false;
        Note note = readNote();
        if (note.player != nullptr && note.player != m_player) {
            restoreFromNote();
            note = {};
        }
        const int wanted = !m_down && note.player != nullptr && isQuiet(*m_player, now) ? note.volume : now;
        m_down = false;
        m_boost = 1.0f;
        m_seen = now;
        if (wanted <= m_player->lowEnough) {
            removeNote();
            return false;
        }
        writeNote(*m_player, wanted);
        setVolume(*m_player, m_player->quiet);
        m_seen = volume(*m_player);
        if (!isQuiet(*m_player, m_seen)) {
            putBack(*m_player, wanted);
            m_seen = volume(*m_player);
            return false;
        }
        m_down = true;
        // A volume rounded down is half a percent higher on average.
        const double level = m_player->roundsDown && wanted < 100 ? wanted + 0.5 : wanted;
        m_boost = float(m_player->loudness(level) / m_player->loudness(m_player->quiet) * kHeadroom);
        return now != m_seen;
    }

    // Only after the tap is gone: until then the player would come back far too loud.
    void restore()
    {
        const bool down = std::exchange(m_down, false);
        m_boost = 1.0f;
        m_seen = m_last = -1;
        if (down)
            restoreFromNote();
    }

    // How much to turn the captured sound back up.
    float boost() const { return m_boost; }

    // Anything louder than this can't come from a player that is turned down.
    float loudestQuiet() const
    {
        return m_player == nullptr ? 1.0f : 2.0f * float(m_player->loudness(m_player->quiet));
    }

    // For a volume left behind by a helper that was killed.
    static void restoreLeftovers()
    {
        char name[64] = {};
        const int owner = readNote().owner;
        if (owner > 0 && owner != getpid() && proc_name(owner, name, sizeof(name)) > 0
            && std::strcmp(name, "sing-mode") == 0)
            return; // still singing
        restoreFromNote();
    }

private:
    struct Player {
        NSString *bundleId;
        int quiet;       // the volume it is turned down to
        int lowEnough;   // from here down there is nothing to gain
        bool roundsDown; // setting 60 may read back as 59
        double (*loudness)(double volume); // what a volume does to the sound, 1 at 100 %
    };
    struct Note {
        const Player *player = nullptr;
        int volume = 0;
        int owner = 0;
    };

    static constexpr double kHeadroom = 0.89; // -1 dB

    static const Player *find(NSString *bundleId)
    {
        static const Player players[] = {
            {@"com.spotify.client", 15, 20, true, [](double volume) { return std::pow(volume / 100.0, 3.0); }},
            {@"com.apple.Music", 1, 10, false,
             [](double volume) { return std::pow(10.0, -30.0 * (1.0 - volume / 100.0) / 20.0); }},
        };
        for (const Player &player : players) {
            if ([player.bundleId isEqualToString:bundleId])
                return &player;
        }
        return nullptr;
    }

    static bool permitted(const Player &player, bool ask)
    {
        NSAppleEventDescriptor *target = [NSAppleEventDescriptor descriptorWithBundleIdentifier:player.bundleId];
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask) == noErr;
    }

    static bool isQuiet(const Player &player, int volume)
    {
        return volume == player.quiet || (player.roundsDown && volume == player.quiet - 1);
    }

    static NSAppleEventDescriptor *run(const Player &player, NSString *command)
    {
        // A script would open the player if it wasn't running.
        if ([NSRunningApplication runningApplicationsWithBundleIdentifier:player.bundleId].count == 0)
            return nil;
        NSString *source = [NSString stringWithFormat:
            @"with timeout of 1 second\ntell application id \"%@\" to %@\nend timeout", player.bundleId, command];
        NSDictionary *error = nil;
        NSAppleEventDescriptor *result = [[[NSAppleScript alloc] initWithSource:source] executeAndReturnError:&error];
        return error == nil ? result : nil;
    }

    static int volume(const Player &player)
    {
        NSAppleEventDescriptor *result = run(player, @"get sound volume");
        return result != nil ? int(result.int32Value) : -1;
    }

    static bool setVolume(const Player &player, int volume)
    {
        return run(player, [NSString stringWithFormat:@"set sound volume to %d", volume]) != nil;
    }

    static void putBack(const Player &player, int volume)
    {
        // Repeating a volume that was rounded down would creep lower each time.
        if (setVolume(player, player.roundsDown && volume < 100 ? volume + 1 : volume))
            removeNote();
    }

    static void restoreFromNote()
    {
        const Note note = readNote();
        if (note.player == nullptr)
            return;
        const int now = volume(*note.player);
        if (now < 0)
            return; // the player is closed and keeps its low volume, so keep the note
        if (isQuiet(*note.player, now))
            putBack(*note.player, note.volume);
        else
            removeNote();
    }

    static NSString *notePath()
    {
        NSString *folder = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES)
                               .firstObject;
        return [folder stringByAppendingPathComponent:@"yourLyrics/sing-restore.txt"];
    }

    static Note readNote()
    {
        NSArray<NSString *> *parts =
            [[NSString stringWithContentsOfFile:notePath() encoding:NSUTF8StringEncoding error:nil]
                componentsSeparatedByString:@" "];
        if (parts.count != 3 || parts[0].intValue <= 0 || parts[0].intValue > 100)
            return {};
        return {find(parts[2]), parts[0].intValue, parts[1].intValue};
    }
    static void writeNote(const Player &player, int volume)
    {
        [NSFileManager.defaultManager createDirectoryAtPath:notePath().stringByDeletingLastPathComponent
                                withIntermediateDirectories:YES attributes:nil error:nil];
        [[NSString stringWithFormat:@"%d %d %@", volume, getpid(), player.bundleId]
            writeToFile:notePath() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
    static void removeNote() { [NSFileManager.defaultManager removeItemAtPath:notePath() error:nil]; }

    const Player *const m_player; // null: one that can't be turned down
    bool m_asked = false;
    std::atomic<bool> m_allowed{false};
    bool m_down = false;
    float m_boost = 1.0f;
    int m_seen = -1; // the volume this was last settled for
    int m_last = -1;
};

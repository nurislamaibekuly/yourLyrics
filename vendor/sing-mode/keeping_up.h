#pragma once

#include <chrono>
#include <deque>

// Notices when a PC is too slow for Sing mode: the sound keeps running dry although
// there is as much slack as allowed. Better to stop then than to stutter and take the
// processor away from everything else.
class KeepingUp {
public:
    // Call each time playback ran dry in the middle of a song. False once it is hopeless.
    bool ranDry() { return trouble(1); }
    // Call each time part of the song had to be left out to catch up, which is worse.
    bool skipped() { return trouble(2); }

private:
    bool trouble(int weight)
    {
        const auto now = std::chrono::steady_clock::now();
        m_times.insert(m_times.end(), weight, now);
        while (now - m_times.front() > std::chrono::seconds(10))
            m_times.pop_front();
        return m_times.size() < 6;
    }

    std::deque<std::chrono::steady_clock::time_point> m_times;
};

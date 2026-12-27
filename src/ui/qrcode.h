#pragma once

#include <QByteArray>

#include <algorithm>
#include <climits>
#include <cstdlib>
#include <utility>
#include <vector>

// A QR code for a short text (up to 213 bytes): byte mode, error correction M, versions 1 to 10.
class QrCode
{
public:
    explicit QrCode(const QByteArray &text)
    {
        // Codewords in all, error-correction codewords per block, and blocks, for level M.
        static constexpr int total[] = {0, 26, 44, 70, 100, 134, 172, 196, 242, 292, 346};
        static constexpr int eccPer[] = {0, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26};
        static constexpr int blocks[] = {0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5};
        int version = 1;
        const auto room = [&](int v) { return total[v] - eccPer[v] * blocks[v]; };
        while (version <= 10 && int(text.size()) + (version < 10 ? 2 : 3) > room(version))
            ++version;
        if (version > 10)
            return;
        m_size = 17 + 4 * version;
        m_dark.assign(size_t(m_size * m_size), 0);
        m_fixed = m_dark;

        std::vector<bool> bits;
        const auto add = [&bits](int value, int count) { for (int i = count - 1; i >= 0; --i) bits.push_back(value >> i & 1); };
        add(4, 4);
        add(int(text.size()), version < 10 ? 8 : 16);
        for (char c : text)
            add(quint8(c), 8);
        const size_t capacity = size_t(room(version)) * 8;
        for (int i = 0; i < 4 && bits.size() < capacity; ++i)
            bits.push_back(false);
        while (bits.size() % 8)
            bits.push_back(false);
        for (int pad = 0xEC; bits.size() < capacity; pad ^= 0xEC ^ 0x11)
            add(pad, 8);
        std::vector<quint8> data(bits.size() / 8);
        for (size_t i = 0; i < bits.size(); ++i)
            data[i / 8] = quint8(data[i / 8] | bits[i] << (7 - i % 8));

        placePatterns(version);
        placeData(interleave(data, total[version], eccPer[version], blocks[version]));

        int best = 0, lowest = INT_MAX;
        for (int mask = 0; mask < 8; ++mask) {
            applyMask(mask);
            placeFormat(mask);
            const int score = penalty();
            if (score < lowest) { lowest = score; best = mask; }
            applyMask(mask); // undoes itself
        }
        applyMask(best);
        placeFormat(best);
    }

    int size() const { return m_size; } // 0 when the text is too long
    bool dark(int x, int y) const { return m_dark[size_t(y * m_size + x)]; }

private:
    void set(int x, int y, bool dark)
    {
        m_dark[size_t(y * m_size + x)] = dark;
        m_fixed[size_t(y * m_size + x)] = 1;
    }

    static quint8 times(quint8 a, quint8 b)
    {
        int z = 0;
        for (int i = 7; i >= 0; --i)
            z = (z << 1) ^ ((z >> 7) * 0x11D) ^ ((b >> i & 1) * a);
        return quint8(z);
    }

    static std::vector<quint8> interleave(const std::vector<quint8> &data, int total, int ecc, int blocks)
    {
        std::vector<quint8> divisor(size_t(ecc), 0);
        divisor.back() = 1;
        quint8 root = 1;
        for (int i = 0; i < ecc; ++i) {
            for (int j = 0; j < ecc; ++j)
                divisor[size_t(j)] = quint8(times(divisor[size_t(j)], root) ^ (j + 1 < ecc ? divisor[size_t(j) + 1] : 0));
            root = times(root, 2);
        }
        const int shortBlocks = blocks - total % blocks;
        const int shortData = total / blocks - ecc;
        std::vector<std::vector<quint8>> parts, checks;
        size_t at = 0;
        for (int b = 0; b < blocks; ++b) {
            const size_t n = size_t(shortData + (b >= shortBlocks));
            parts.emplace_back(data.begin() + long(at), data.begin() + long(at + n));
            at += n;
            std::vector<quint8> rest(size_t(ecc), 0);
            for (quint8 value : parts.back()) {
                const quint8 factor = quint8(value ^ rest.front());
                rest.erase(rest.begin());
                rest.push_back(0);
                for (size_t i = 0; i < rest.size(); ++i)
                    rest[i] = quint8(rest[i] ^ times(divisor[i], factor));
            }
            checks.push_back(rest);
        }
        std::vector<quint8> out;
        for (size_t i = 0; i <= size_t(shortData); ++i)
            for (const auto &part : parts)
                if (i < part.size())
                    out.push_back(part[i]);
        for (size_t i = 0; i < size_t(ecc); ++i)
            for (const auto &check : checks)
                out.push_back(check[i]);
        return out;
    }

    void placePatterns(int version)
    {
        for (int i = 0; i < m_size; ++i) {
            set(6, i, i % 2 == 0);
            set(i, 6, i % 2 == 0);
        }
        for (const auto &[cx, cy] : {std::pair{3, 3}, {m_size - 4, 3}, {3, m_size - 4}})
            for (int dy = -4; dy <= 4; ++dy)
                for (int dx = -4; dx <= 4; ++dx) {
                    const int d = std::max(std::abs(dx), std::abs(dy)), x = cx + dx, y = cy + dy;
                    if (x >= 0 && x < m_size && y >= 0 && y < m_size)
                        set(x, y, d != 2 && d != 4);
                }
        static constexpr int spots[][3] = {{0, 0, 0}, {0, 0, 0}, {6, 18, 0}, {6, 22, 0}, {6, 26, 0}, {6, 30, 0},
                                           {6, 34, 0}, {6, 22, 38}, {6, 24, 42}, {6, 26, 46}, {6, 28, 50}};
        const int count = version == 1 ? 0 : version < 7 ? 2 : 3;
        for (int i = 0; i < count; ++i)
            for (int j = 0; j < count; ++j) {
                if ((i == 0 && j == 0) || (i == 0 && j == count - 1) || (i == count - 1 && j == 0))
                    continue;
                for (int dy = -2; dy <= 2; ++dy)
                    for (int dx = -2; dx <= 2; ++dx)
                        set(spots[version][i] + dx, spots[version][j] + dy, std::max(std::abs(dx), std::abs(dy)) != 1);
            }
        placeFormat(0);
        if (version >= 7) {
            int rest = version;
            for (int i = 0; i < 12; ++i)
                rest = (rest << 1) ^ ((rest >> 11) * 0x1F25);
            const int bits = version << 12 | rest;
            for (int i = 0; i < 18; ++i) {
                const int a = m_size - 11 + i % 3, b = i / 3;
                set(a, b, bits >> i & 1);
                set(b, a, bits >> i & 1);
            }
        }
    }

    void placeFormat(int mask)
    {
        const int data = mask; // level M is 00
        int rest = data;
        for (int i = 0; i < 10; ++i)
            rest = (rest << 1) ^ ((rest >> 9) * 0x537);
        const int bits = (data << 10 | rest) ^ 0x5412;
        const auto bit = [bits](int i) { return bool(bits >> i & 1); };
        for (int i = 0; i <= 5; ++i)
            set(8, i, bit(i));
        set(8, 7, bit(6));
        set(8, 8, bit(7));
        set(7, 8, bit(8));
        for (int i = 9; i < 15; ++i)
            set(14 - i, 8, bit(i));
        for (int i = 0; i < 8; ++i)
            set(m_size - 1 - i, 8, bit(i));
        for (int i = 8; i < 15; ++i)
            set(8, m_size - 15 + i, bit(i));
        set(8, m_size - 8, true);
    }

    void placeData(const std::vector<quint8> &data)
    {
        size_t i = 0;
        for (int right = m_size - 1; right >= 1; right -= 2) {
            if (right == 6)
                right = 5;
            for (int step = 0; step < m_size; ++step)
                for (int j = 0; j < 2; ++j) {
                    const int x = right - j;
                    const int y = ((right + 1) & 2) == 0 ? m_size - 1 - step : step;
                    if (m_fixed[size_t(y * m_size + x)] || i >= data.size() * 8)
                        continue;
                    m_dark[size_t(y * m_size + x)] = data[i / 8] >> (7 - i % 8) & 1;
                    ++i;
                }
        }
    }

    void applyMask(int mask)
    {
        for (int y = 0; y < m_size; ++y)
            for (int x = 0; x < m_size; ++x) {
                bool flip = false;
                switch (mask) {
                case 0: flip = (x + y) % 2 == 0; break;
                case 1: flip = y % 2 == 0; break;
                case 2: flip = x % 3 == 0; break;
                case 3: flip = (x + y) % 3 == 0; break;
                case 4: flip = (x / 3 + y / 2) % 2 == 0; break;
                case 5: flip = x * y % 2 + x * y % 3 == 0; break;
                case 6: flip = (x * y % 2 + x * y % 3) % 2 == 0; break;
                case 7: flip = ((x + y) % 2 + x * y % 3) % 2 == 0; break;
                }
                if (flip && !m_fixed[size_t(y * m_size + x)])
                    m_dark[size_t(y * m_size + x)] ^= 1;
            }
    }

    // How hard this pattern is to read: long runs, blocks, false corners and an uneven balance.
    int penalty() const
    {
        int score = 0, darks = 0;
        for (int turned = 0; turned < 2; ++turned)
            for (int a = 0; a < m_size; ++a) {
                int run = 0, line = 0;
                for (int b = 0; b < m_size; ++b) {
                    const bool on = turned ? dark(a, b) : dark(b, a);
                    run = b > 0 && on == (turned ? dark(a, b - 1) : dark(b - 1, a)) ? run + 1 : 1;
                    score += run == 5 ? 3 : run > 5 ? 1 : 0;
                    line = (line << 1 | int(on)) & 0x7FF;
                    if (b >= 10 && (line == 0x05D || line == 0x5D0))
                        score += 40;
                }
            }
        for (int y = 0; y < m_size; ++y)
            for (int x = 0; x < m_size; ++x) {
                darks += dark(x, y);
                if (x + 1 < m_size && y + 1 < m_size && dark(x, y) == dark(x + 1, y) && dark(x, y) == dark(x, y + 1)
                    && dark(x, y) == dark(x + 1, y + 1))
                    score += 3;
            }
        return score + std::abs(darks * 20 - m_size * m_size * 10) / (m_size * m_size) * 10;
    }

    int m_size = 0;
    std::vector<quint8> m_dark;
    std::vector<quint8> m_fixed;
};

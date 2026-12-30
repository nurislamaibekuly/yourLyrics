// Which spellings are the same artist, and which only look alike.
// c++ -std=c++20 tests/artist_match_test.cpp src/lyrics/artistmatch.cpp (with Qt6Core)
#include "../src/lyrics/artistmatch.h"

#include <cstdio>

int main()
{
    struct Case { const char *a, *b; bool same; };
    const Case cases[] = {
        // Lookalikes
        {"Drake", "Drake Bell", false}, {"Al", "Halsey", false}, {"Ramy", "Ramy Sabry", false},
        {"Ramy Sabry", "Ramy Gamal", false}, {"Ramy Sabry", "رامي جمال", false}, {"Amr Diab", "Amr Mostafa", false},
        {"Mohamed Hamaki", "Mohamed Mounir", false}, {"محمد حماقي", "محمد منير", false}, {"Future", "Future Islands", false},
        {"Prince", "Prince Royce", false}, {"Queen", "Queens of the Stone Age", false}, {"Kiss", "Kiss Daniel", false},
        {"Nas", "Lil Nas X", false}, {"IU", "Niuver", false}, {"Hamada", "حمادة هلال", false},
        // The same
        {"Ramy Sabry", "رامي صبري", true}, {"Amr Diab", "عمرو دياب", true}, {"Abd El Fattah Grini", "عبد الفتاح الجريني", true},
        {"Tamer Hosny", "تامر حسني", true}, {"Sherine", "SHERINE", true}, {"حمادة هلال", "حماده هلال", true},
        {"Beyoncé", "Beyonce", true}, {"AC/DC", "ACDC", true}, {"The Weeknd", "Weeknd", true},
        {"Tyler, The Creator", "Tyler The Creator", true}, {"Florence + The Machine", "Florence and the Machine", true},
        {"Drake", "Drake, 21 Savage", true}, {"Drake & Rihanna", "Rihanna", true}, {"Queen & David Bowie", "Queen", true},
        {"IU (아이유)", "IU", true}, {"아이유", "IU (아이유)", true}, {"Ed Sheeran - Topic", "Ed Sheeran", true},
        {"Calvin Harris feat. Dua Lipa", "Calvin Harris", true}, {"Simon & Garfunkel", "Simon and Garfunkel", true},
        {"Jay-Z", "JAY Z", true}, {"YOASOBI", "YOASOBI", true}, {"Bob Marley & The Wailers", "Bob Marley", true},
    };
    int failed = 0;
    for (const Case &c : cases) {
        const double there = NameMatch::artist(QString::fromUtf8(c.a), QString::fromUtf8(c.b));
        const double back = NameMatch::artist(QString::fromUtf8(c.b), QString::fromUtf8(c.a));
        if ((there > 0) != c.same || (back > 0) != c.same) {
            std::printf("FAIL %s / %s: %.1f, %.1f\n", c.a, c.b, there, back);
            ++failed;
        }
    }
    if (NameMatch::normalized(QStringLiteral("قصه حب")) != NameMatch::normalized(QStringLiteral("قصة حب"))) {
        std::puts("FAIL title spelling");
        ++failed;
    }
    std::printf("%d of %d failed\n", failed, int(std::size(cases)) + 1);
    return failed != 0;
}

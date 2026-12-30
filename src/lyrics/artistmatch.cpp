#include "artistmatch.h"

#include <QHash>
#include <QRegularExpression>
#include <QStringList>
#include <algorithm>

namespace {

// Words that come and go around the same artist's name.
QString withoutFiller(const QString &name)
{
    static const QSet<QString> filler = {
        QStringLiteral("the"), QStringLiteral("and"), QStringLiteral("official"),
        QStringLiteral("topic"), QStringLiteral("vevo"),
    };
    QStringList kept;
    for (const QString &word : name.split(QLatin1Char(' '), Qt::SkipEmptyParts)) {
        if (!filler.contains(word))
            kept.append(word);
    }
    return kept.join(QString());
}

bool isArabic(const QString &text)
{
    return std::any_of(text.begin(), text.end(), [](QChar ch) { return ch.script() == QChar::Script_Arabic; });
}
bool isLatin(const QString &text)
{
    return std::all_of(text.begin(), text.end(), [](QChar ch) {
        return !ch.isLetter() || ch.script() == QChar::Script_Latin;
    });
}

// The consonants of one word as they sound, for comparing a name written in Arabic with
// the same one in Latin letters, where the vowels are anybody's guess.
QString consonants(const QString &word)
{
    static const QHash<char16_t, char> arabic = {
        {u'ب', 'b'}, {u'ت', 't'}, {u'ث', 't'}, {u'ج', 'g'}, {u'ح', 'h'}, {u'خ', 'k'}, {u'د', 'd'},
        {u'ذ', 'd'}, {u'ر', 'r'}, {u'ز', 'z'}, {u'س', 's'}, {u'ش', 'S'}, {u'ص', 's'}, {u'ض', 'd'},
        {u'ط', 't'}, {u'ظ', 'z'}, {u'غ', 'g'}, {u'ف', 'f'}, {u'ق', 'k'}, {u'ك', 'k'}, {u'ل', 'l'},
        {u'م', 'm'}, {u'ن', 'n'}, {u'ه', 'h'},
    };
    static const QHash<char16_t, char> latin = {
        {u'b', 'b'}, {u'c', 'k'}, {u'd', 'd'}, {u'f', 'f'}, {u'g', 'g'}, {u'h', 'h'}, {u'j', 'g'},
        {u'k', 'k'}, {u'l', 'l'}, {u'm', 'm'}, {u'n', 'n'}, {u'p', 'b'}, {u'q', 'k'}, {u'r', 'r'},
        {u's', 's'}, {u't', 't'}, {u'v', 'f'}, {u'x', 'k'}, {u'z', 'z'},
    };
    QString out;
    const auto add = [&out](char sound) {
        // A doubled letter is one sound; Arabic doesn't write it twice.
        if (out.isEmpty() || out.back() != QLatin1Char(sound))
            out.append(QLatin1Char(sound));
    };
    for (int i = 0; i < word.size(); ++i) {
        const char16_t ch = word[i].unicode();
        if (const auto it = arabic.constFind(ch); it != arabic.constEnd()) {
            add(it.value());
            continue;
        }
        const char16_t next = i + 1 < word.size() ? word[i + 1].unicode() : u'\0';
        if (next == u'h' && (ch == u's' || ch == u'k' || ch == u'g' || ch == u't' || ch == u'd' || ch == u'c')) {
            add(ch == u's' || ch == u'c' ? 'S' : latin.value(ch));
            ++i;
        } else if (const auto it = latin.constFind(ch); it != latin.constEnd()) {
            add(it.value());
        }
    }
    // "Fattah", "Hamza(h)": an h at the end is as often left out.
    if (out.size() > 1 && out.endsWith(QLatin1Char('h')))
        out.chop(1);
    return out;
}

QString soundOf(const QString &name)
{
    static const QSet<QString> articles = {QStringLiteral("el"), QStringLiteral("al"), QStringLiteral("ال")};
    QStringList words;
    for (QString word : name.split(QLatin1Char(' '), Qt::SkipEmptyParts)) {
        if (articles.contains(word))
            continue;
        if (word.size() > 3 && word.startsWith(QStringLiteral("ال")))
            word.remove(0, 2);
        words.append(consonants(word));
    }
    return words.join(QLatin1Char(' '));
}

bool soundsTheSame(const QString &a, const QString &b)
{
    if (!((isArabic(a) && isLatin(b)) || (isLatin(a) && isArabic(b))))
        return false;
    const QString left = soundOf(a);
    // A short name leaves too little to tell people apart by.
    return left == soundOf(b) && left.count(QLatin1Char(' ')) >= 1
        && left.size() - left.count(QLatin1Char(' ')) >= 4;
}

double single(const QString &left, const QString &right)
{
    if (left.isEmpty() || right.isEmpty())
        return 0.0;
    if (left == right)
        return 3.0;
    QString a = left, b = right;
    if (a.remove(QLatin1Char(' ')) == b.remove(QLatin1Char(' ')))
        return 3.0;
    const QString bare = withoutFiller(left);
    if (!bare.isEmpty() && bare == withoutFiller(right))
        return 2.5;
    return soundsTheSame(left, right) ? 2.5 : 0.0;
}

} // namespace

namespace NameMatch {

QString normalized(const QString &value)
{
    const QString decomposed = value.trimmed().normalized(QString::NormalizationForm_KD);
    QString out;
    out.reserve(decomposed.size());
    for (const QChar ch : decomposed) {
        if (ch.category() == QChar::Mark_NonSpacing)
            continue;
        switch (ch.unicode()) {
        case 0x0640: break;                         // tatweel only stretches a word
        case 0x0629: out.append(QChar(0x0647)); break; // teh marbuta, often typed as heh
        case 0x0649:                                // alef maksura
        case 0x06CC: out.append(QChar(0x064A)); break; // Persian yeh
        case 0x06A9: out.append(QChar(0x0643)); break; // Persian kaf
        case 0x0671: out.append(QChar(0x0627)); break; // alef wasla
        default: out.append(ch);
        }
    }
    out = out.toLower();
    out.replace(QLatin1Char('&'), QStringLiteral(" and "));
    static const QRegularExpression nonWordRe(QStringLiteral("[^\\p{L}\\p{N}]+"),
        QRegularExpression::UseUnicodePropertiesOption);
    out.replace(nonWordRe, QStringLiteral(" "));
    return out.trimmed();
}

QSet<QString> artists(const QString &credit)
{
    // Brackets hold a guest or the same name in another script.
    static const QRegularExpression splitRe(
        QStringLiteral("\\s*[,;&+/()\\[\\]،؛、•×]\\s*|\\s+(?:and|with|feat\\.?|ft\\.?|featuring|vs\\.?|x|و)\\s+"),
        QRegularExpression::CaseInsensitiveOption | QRegularExpression::UseUnicodePropertiesOption);
    static const QRegularExpression leadRe(QStringLiteral("^(?:feat|ft|featuring|with)\\b\\.?\\s*"),
        QRegularExpression::CaseInsensitiveOption);
    QSet<QString> parts;
    for (QString raw : credit.trimmed().split(splitRe, Qt::SkipEmptyParts)) {
        raw.remove(leadRe);
        const QString name = normalized(raw);
        if (!name.isEmpty())
            parts.insert(name);
    }
    return parts;
}

double artist(const QString &candidate, const QString &query)
{
    const double whole = single(normalized(candidate), normalized(query));
    if (whole > 0.0)
        return whole;

    const QSet<QString> left = artists(candidate), right = artists(query);
    int shared = 0;
    for (const QString &wanted : right) {
        shared += std::any_of(left.begin(), left.end(), [&wanted](const QString &name) {
            return single(name, wanted) > 0.0;
        });
    }
    if (shared == 0)
        return 0.0;
    return shared == left.size() && shared == right.size() ? 2.5 : 1.5;
}

} // namespace NameMatch

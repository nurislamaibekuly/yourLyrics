#pragma once

#include <QSet>
#include <QString>

// Deciding whether two spellings of a song's or an artist's name mean the same one.
// Shared by the lyrics and the artwork searches.
namespace NameMatch {

// Lower case, without accents, punctuation or spelling variants of the same letter.
QString normalized(const QString &value);

// The artists named in one credit, "A, B & C feat. D", each normalized.
QSet<QString> artists(const QString &credit);

// 3 the same, 2.5 the same but for filler or script, 1.5 one of several artists,
// 0 somebody else. A name that merely contains another one is somebody else.
double artist(const QString &candidate, const QString &query);

} // namespace NameMatch

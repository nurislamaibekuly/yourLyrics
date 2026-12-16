#pragma once

#include <QRegularExpression>
#include <QString>

// The words the explicit filter blurs and the explicit badge looks for.
inline const QRegularExpression &profanityPattern()
{
    static const QRegularExpression pattern(
        QStringLiteral(R"((?<![\p{L}\p{N}])(?:(?:mother)?f+u+c*k[\p{L}]*|(?:bull|horse)?shit[\p{L}]*)"
                       R"(|bitch[\p{L}]*|nigg[\p{L}]+|cunts?|dicks?|cocks?|puss(?:y|ies)|ass(?:es)?)"
                       R"(|(?:dumb|bad|jack)ass(?:es)?|asshole[\p{L}]*|bastards?|whores?|hoes?|sluts?)"
                       R"(|goddamn[\p{L}]*)(?![\p{L}\p{N}]))"),
        QRegularExpression::CaseInsensitiveOption | QRegularExpression::UseUnicodePropertiesOption);
    return pattern;
}

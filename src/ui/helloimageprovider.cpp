#include "helloimageprovider.h"

#include <QPainter>
#include <QPointF>
#include <QSvgRenderer>
#include <QVector>

#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace {

// Port of hello-screen.js: the hand-lettered "hello" path and its viewBox.
constexpr const char *kHelloPathD =
    "M-293.58-104.62S-103.61-205.49-60-366.25c9.13-32.45,9-58.31,0-74-10.72-18.82-49.69-33.21-75.55,31.94"
    "-27.82,70.11-52.22,377.24-44.11,322.48s34-176.24,99.89-183.19c37.66-4,49.55,23.58,52.83,47.92a117.06"
    ",117.06,0,0,1-3,45.32c-7.17,27.28-20.47,97.67,33.51,96.86,66.93-1,131.91-53.89,159.55-84.49,31.1-36."
    "17,31.1-70.64,19.27-90.25-16.74-29.92-69.47-33-92.79,16.73C62.78-179.86,98.7-93.8,159-81.63S302.7-99"
    ".55,393.3-269.92c29.86-58.16,52.85-114.71,46.14-150.08-7.44-39.21-59.74-54.5-92.87-8.7-47,65-61.78,2"
    "66.62-34.74,308.53S416.62-58,481.52-130.31s133.2-188.56,146.54-256.23c14-71.15-56.94-94.64-88.4-47.3"
    "2C500.53-375,467.58-229.49,503.3-127a73.73,73.73,0,0,0,23.43,33.67c25.49,20.23,55.1,16,77.46,6.32a11"
    "1.25,111.25,0,0,0,30.44-19.87c37.73-34.23,29-36.71,64.58-127.53C724-284.3,785-298.63,821-259.13a71,7"
    "1,0,0,1,13.69,22.56c17.68,46,6.81,80-6.81,107.89-12,24.62-34.56,42.72-61.45,47.91-23.06,4.45-48.37-."
    "35-66.48-24.27a78.88,78.88,0,0,1-12.66-25.8c-14.75-51,4.14-88.76,11-101.41,6.18-11.39,37.26-69.61,10"
    "3.42-42.24,55.71,23.05,100.66-23.31,100.66-23.31";
constexpr double kHelloVbW = 1230.94;
constexpr double kHelloVbH = 414.57;
constexpr double kHelloTx = 311.08;
constexpr double kHelloTy = 476.02;

// The greetings the Hello screen rewrites "hello" into, drawn in the same
// monoline hand inside the "hello" viewBox (no offset). Each "M" lifts the pen.
constexpr const char *kKonnichiwaPathD =
    "M77.0,115 C117.0,108 162.0,100 197.0,104 C212.0,106 217.0,116 202.0,128 M67.0,285 C72.0,330 117.0,34"
    "5 172.0,342 C202.0,340 227.0,334 242.0,328 M388.0,55 C368.0,140 338.0,250 303.0,345 C343.0,250 373.0"
    ",205 398.0,215 C423.0,225 408.0,290 418.0,320 C428.0,350 463.0,345 488.0,300 M549.0,85 C534.0,170 53"
    "2.0,255 554.0,345 M614.0,125 C644.0,118 679.0,114 709.0,120 M609.0,280 C614.0,330 654.0,340 719.0,32"
    "8 M765.0,135 C820.0,130 880.0,122 945.0,112 M855.0,50 C845.0,120 830.0,180 815.0,240 C870.0,190 955."
    "0,200 955.0,265 C955.0,325 890.0,350 825.0,340 M1016.0,80 C1004.0,170 1004.0,260 1026.0,350 M1071.0,"
    "155 C1116.0,150 1156.0,146 1201.0,140 M1136.0,55 C1141.0,140 1146.0,230 1141.0,300 C1138.0,345 1076."
    "0,355 1074.0,318 C1072.0,282 1136.0,282 1206.0,335";
constexpr const char *kHolaPathD =
    "M135,345 C195,320 300,190 320,105 C332,55 288,25 268,62 C242,112 225,290 220,392 C238,300 272,238 31"
    "8,240 C365,242 368,300 362,342 C358,382 382,398 420,380 C455,362 485,300 505,250 C525,205 555,188 59"
    "5,188 C645,188 670,240 665,295 C660,355 630,392 590,392 C545,392 515,350 525,300 C537,250 605,248 69"
    "0,235 C750,215 810,140 820,95 C830,50 793,30 777,68 C757,115 745,300 757,360 C767,400 807,396 840,36"
    "5 C860,330 885,250 960,205 C905,185 855,230 853,295 C851,370 905,400 950,335 C960,305 968,255 975,20"
    "0 C965,285 960,360 982,385 C1000,402 1040,390 1075,350";
constexpr const char *kCiaoPathD =
    "M330,228 C300,190 235,200 228,285 C221,370 278,402 323,388 C358,378 385,345 405,300 C418,270 425,240"
    " 431,205 C425,280 421,355 443,382 C461,402 498,388 523,350 C 595,320 620,260 680,215 C 625,190 575,2"
    "25 573,295 C 571,370 625,400 670,335 C 680,305 690,255 697,200 C 687,285 681,360 703,385 C 720,402 7"
    "60,392 785,350 C 815,320 825,280 840,245 C 865,200 910,190 940,205 C 980,227 985,305 970,350 C 955,3"
    "95 900,410 870,375 C 840,340 855,275 880,255 C 910,233 980,250 1040,235 M431,100 L434,104";
constexpr const char *kAnnyeongPathD =
    "M275,70 C210,70 190,125 195,165 C200,215 250,235 290,225 C340,212 355,160 340,120 C328,88 305,70 275"
    ",70 M435,45 C435,110 437,175 435,240 M440,150 C465,148 485,147 510,148 M240,270 C238,310 240,345 260"
    ",365 C330,372 420,370 510,362 M700,60 C698,110 700,160 720,185 C770,192 820,190 870,182 M970,40 C970"
    ",100 972,170 970,230 M890,95 C915,97 940,97 968,95 M890,165 C915,167 940,167 968,165 M860,270 C780,2"
    "70 755,305 758,335 C762,375 820,392 870,388 C930,383 960,355 955,322 C950,290 915,270 860,270";
constexpr const char *kBonjourPathD =
    "M0,340 C50,320 115,200 130,110 C140,58 100,38 85,75 C68,120 60,300 65,385 C80,300 120,245 160,250 C2"
    "05,255 210,330 188,365 C168,395 125,392 112,375 C145,375 180,330 220,300 C270,250 295,200 330,195 C3"
    "70,190 392,240 388,290 C384,350 360,392 325,392 C290,392 265,350 275,300 C285,255 340,250 405,245 C4"
    "60,240 470,250 472,270 C475,320 470,360 468,390 C480,300 500,240 540,240 C580,240 585,300 580,345 C5"
    "77,380 590,395 615,385 C670,370 682,320 692,230 C700,330 710,420 700,470 C690,520 640,520 635,490 C6"
    "30,455 670,425 720,395 C775,375 785,330 795,290 C805,230 830,195 865,195 C905,195 925,240 920,295 C9"
    "15,355 890,392 860,392 C825,392 802,350 810,300 C820,255 870,250 930,240 C980,236 985,260 985,290 C9"
    "85,345 995,390 1025,390 C1065,390 1080,320 1085,240 C1083,310 1082,360 1092,385 C1102,400 1120,395 1"
    "135,370 C1180,320 1190,260 1200,215 C1215,232 1235,232 1250,222 C1245,280 1242,340 1250,385 C1260,40"
    "0 1280,392 1295,375 M692,120 L695,124";
constexpr const char *kNihaoPathD =
    "M275,45 C260,110 225,170 190,215 M245,150 C245,230 247,310 248,385 M370,45 C360,95 340,135 315,165 M"
    "345,125 C410,122 470,120 525,122 C515,150 500,170 480,190 M420,170 C422,250 423,320 418,370 C415,395"
    " 390,392 365,375 M345,260 C335,290 320,315 300,335 M490,255 C510,285 525,310 535,335 M765,45 C750,14"
    "0 730,230 715,300 C780,320 830,345 870,385 M835,150 C820,260 780,330 700,380 M685,175 C750,172 820,1"
    "68 885,165 M905,75 C960,73 1000,72 1045,72 C1015,110 990,135 970,155 M970,155 C973,230 975,300 970,3"
    "60 C967,395 940,393 915,378 M885,230 C950,228 1000,226 1060,225";
constexpr const char *kPrivetPathD =
    "M60,360 C90,330 110,260 125,200 C130,300 128,350 125,392 C135,290 165,205 205,200 C245,196 250,250 2"
    "48,300 C246,345 250,380 270,388 C290,394 310,375 322,345 C335,300 345,240 352,195 C352,300 350,400 3"
    "45,500 M352,240 C370,205 400,195 425,198 C465,203 475,260 465,310 C455,360 420,392 385,388 C365,385 "
    "355,370 352,350 C380,380 420,370 440,345 C460,320 475,260 485,200 C480,280 478,350 495,380 C515,402 "
    "555,385 570,340 C578,300 582,240 585,195 C582,280 582,350 598,382 C610,400 640,395 660,360 C695,290 "
    "712,190 742,125 C758,95 782,98 776,120 C760,140 700,190 690,290 C685,360 710,395 745,390 C790,385 80"
    "5,330 795,290 C785,250 740,240 700,260 C740,270 790,300 820,330 C840,340 860,320 880,300 C905,275 90"
    "5,215 870,210 C830,205 815,270 820,320 C825,375 860,395 895,385 C915,378 930,360 945,330 C955,290 96"
    "5,240 975,200 C975,300 972,350 970,390 C980,300 1000,210 1030,205 C1060,200 1062,260 1060,300 C1058,"
    "340 1058,370 1058,390 C1065,300 1085,210 1115,205 C1150,200 1150,260 1148,300 C1146,350 1150,385 118"
    "0,375";
constexpr const char *kOlaPathD =
    "M290,250 C310,205 340,188 380,188 C430,188 455,240 450,295 C445,355 415,392 375,392 C330,392 300,350"
    " 310,300 C322,250 390,248 475,235 C535,215 595,140 605,95 C615,50 578,30 562,68 C542,115 530,300 542"
    ",360 C552,400 592,396 625,365 C645,330 670,250 745,205 C690,185 640,230 638,295 C636,370 690,400 735"
    ",335 C745,305 753,255 760,200 C750,285 745,360 767,385 C785,402 825,390 860,350 M700,140 L760,85";
constexpr const char *kHalloPathD =
    "M75,345 C135,320 240,190 260,105 C272,55 228,25 208,62 C182,112 165,290 160,392 C178,300 212,238 258"
    ",240 C305,242 308,300 302,342 C298,382 322,398 360,380 C400,350 420,240 470,205 C490,193 515,195 535"
    ",205 C485,185 430,220 428,295 C426,370 480,400 525,335 C535,305 543,255 550,200 C540,285 535,360 557"
    ",385 C575,402 610,392 635,360 C705,300 745,170 753,105 C760,55 723,35 707,72 C687,120 677,300 689,36"
    "0 C699,400 735,396 770,360 C840,300 890,170 898,105 C905,55 868,35 852,72 C832,120 822,300 834,360 C"
    "844,400 880,396 915,360 C935,330 950,285 970,250 C990,210 1020,190 1050,192 C1095,195 1115,245 1110,"
    "295 C1105,355 1075,392 1045,392 C1005,392 980,350 990,300 C1000,255 1060,250 1140,235";
constexpr const char *kSalemPathD =
    "M250,228 C220,190 155,200 148,285 C141,370 198,402 243,388 C278,378 305,345 325,300 C335,262 348,228"
    " 372,208 C410,182 465,196 478,252 C492,320 462,392 410,392 C370,394 348,360 352,318 C390,316 430,315"
    " 468,314 C498,330 512,368 528,386 C542,396 562,372 572,330 C582,282 590,232 612,207 C628,195 638,215"
    " 638,250 C638,300 638,350 642,385 C652,398 672,392 690,368 C712,338 725,312 752,302 C792,290 812,265"
    " 802,235 C790,202 742,197 722,242 C702,292 712,370 752,390 C782,402 812,385 828,360 C835,378 845,394"
    " 858,390 C875,384 880,320 888,262 C894,225 904,205 920,212 C932,222 930,300 930,388 C942,320 960,240"
    " 980,212 C994,198 1006,212 1008,250 C1010,300 1008,350 1012,388 C1022,398 1045,390 1065,365";
constexpr const char *kMerhabaPathD =
    "M-159,360 C-139,330 -124,262 -114,205 C-111,290 -113,350 -114,390 C-104,290 -79,205 -41,205 C-7,205 "
    "-2,260 -4,300 C-6,340 -6,370 -6,390 C4,290 31,205 69,205 C103,205 109,260 107,300 C105,345 109,380 1"
    "32,388 C152,392 169,375 182,355 C214,330 229,310 262,302 C309,292 332,265 321,230 C308,195 250,193 2"
    "29,242 C208,292 218,372 266,391 C298,403 330,385 349,360 C373,320 383,262 393,215 C413,236 441,237 4"
    "63,222 C457,280 455,340 463,385 C473,400 495,392 513,372 C560,320 615,190 630,105 C640,55 598,30 580"
    ",68 C558,115 545,290 540,392 C558,300 592,238 637,240 C683,242 686,300 680,342 C676,382 700,398 733,"
    "380 C747,330 749,255 775,218 C800,196 857,194 892,205 C845,190 753,228 748,295 C746,372 807,402 865,"
    "335 C877,305 885,255 892,200 C882,285 877,360 900,385 C915,400 940,392 960,370 C1002,320 1042,190 10"
    "52,110 C1060,58 1022,40 1007,75 C990,120 982,300 987,385 C1002,345 1022,390 1070,391 C1124,392 1150,"
    "330 1136,290 C1124,255 1084,244 1068,266 C1084,274 1117,268 1162,262 C1176,330 1178,255 1204,218 C12"
    "29,196 1286,194 1321,205 C1274,190 1182,228 1177,295 C1175,372 1236,402 1294,335 C1306,305 1314,255 "
    "1321,200 C1311,285 1306,360 1329,385 C1344,400 1369,392 1389,370";

struct GreetingPath {
    const char *d;
    double tx;
    double ty;
};
// Order matches the words list in HelloScreen.qml.
constexpr std::array<GreetingPath, 12> kGreetings {{
    { kHelloPathD, kHelloTx, kHelloTy },
    { kKonnichiwaPathD, 0.0, 0.0 },
    { kHolaPathD, 0.0, 0.0 },
    { kAnnyeongPathD, 0.0, 0.0 },
    { kBonjourPathD, 0.0, 0.0 },
    { kNihaoPathD, 0.0, 0.0 },
    { kCiaoPathD, 0.0, 0.0 },
    { kPrivetPathD, 0.0, 0.0 },
    { kSalemPathD, 0.0, 0.0 },
    { kMerhabaPathD, 0.0, 0.0 },
    { kOlaPathD, 0.0, 0.0 },
    { kHalloPathD, 0.0, 0.0 },
}};
constexpr int kCurveRows = 7;
// Pen travel between strokes, in units of one drawn segment's pacing weight.
constexpr double kPenLiftWeight = 14.0;

constexpr int kSegCount = 512;
constexpr int kChunkSize = 16;
constexpr int kChunkCount = kSegCount / kChunkSize;
constexpr double kScribbleDur = 3.55;

// Encoding ranges; hello_glass.frag decodes with the same constants.
constexpr double kPosMin = -0.25;
constexpr double kPosSpan = 1.5;
constexpr double kSdfRange = 384.0;
constexpr int kSdfSize = 512;

struct CubicBezier {
    double ax, bx, cx, ay, by, cy;
    CubicBezier(double x1, double y1, double x2, double y2)
    {
        cx = 3 * x1;
        bx = 3 * (x2 - x1) - cx;
        ax = 1 - cx - bx;
        cy = 3 * y1;
        by = 3 * (y2 - y1) - cy;
        ay = 1 - cy - by;
    }
    double sampleX(double t) const { return ((ax * t + bx) * t + cx) * t; }
    double sampleY(double t) const { return ((ay * t + by) * t + cy) * t; }
    double sampleDX(double t) const { return (3 * ax * t + 2 * bx) * t + cx; }
    double operator()(double x) const
    {
        if (x <= 0) return 0;
        if (x >= 1) return 1;
        double t = x;
        for (int i = 0; i < 6; ++i) {
            const double dx = sampleDX(t);
            if (std::abs(dx) < 1e-6) break;
            t = std::clamp(t - (sampleX(t) - x) / dx, 0.0, 1.0);
        }
        if (std::abs(sampleX(t) - x) > 1e-4) {
            double lo = 0, hi = 1;
            t = x;
            for (int i = 0; i < 12; ++i) {
                const double sx = sampleX(t);
                if (std::abs(sx - x) < 1e-5) break;
                if (sx < x) lo = t;
                else hi = t;
                t = 0.5 * (lo + hi);
            }
        }
        return sampleY(t);
    }
};

// Minimal SVG path-data flattener (M/L/H/V/C/S/Q/T/A/Z, absolute and relative)
// producing a dense polyline, so the curve can be sampled by arc length like
// SVGPathElement.getPointAtLength().
class PathFlattener
{
public:
    explicit PathFlattener(const QString &d) : m_d(d) {}

    QVector<QPointF> flatten()
    {
        QChar cmd;
        while (true) {
            skipSeparators();
            if (m_pos >= m_d.size()) break;
            const QChar c = m_d.at(m_pos);
            if (c.isLetter()) {
                cmd = c;
                ++m_pos;
                if (cmd == u'Z' || cmd == u'z') {
                    lineTo(m_start);
                    m_lastCubic = false;
                    continue;
                }
            }
            if (cmd.isNull()) break;
            const bool rel = cmd.isLower();
            const QPointF base = rel ? m_cur : QPointF();
            switch (cmd.toUpper().unicode()) {
            case 'M': {
                const QPointF p = point(base);
                m_cur = m_start = p;
                if (!m_points.isEmpty())
                    m_strokeStarts.push_back(m_points.size());
                m_points.push_back(p);
                cmd = rel ? QChar(u'l') : QChar(u'L');
                m_lastCubic = false;
                break;
            }
            case 'L':
                lineTo(point(base));
                m_lastCubic = false;
                break;
            case 'H': {
                const double x = num();
                lineTo(QPointF(rel ? m_cur.x() + x : x, m_cur.y()));
                m_lastCubic = false;
                break;
            }
            case 'V': {
                const double y = num();
                lineTo(QPointF(m_cur.x(), rel ? m_cur.y() + y : y));
                m_lastCubic = false;
                break;
            }
            case 'C': {
                const QPointF c1 = point(base);
                const QPointF c2 = point(base);
                const QPointF p = point(base);
                cubicTo(c1, c2, p);
                break;
            }
            case 'S': {
                const QPointF c1 = m_lastCubic ? 2 * m_cur - m_lastCtrl : m_cur;
                const QPointF c2 = point(base);
                const QPointF p = point(base);
                cubicTo(c1, c2, p);
                break;
            }
            case 'Q': {
                const QPointF q = point(base);
                const QPointF p = point(base);
                cubicTo(m_cur + 2.0 / 3.0 * (q - m_cur), p + 2.0 / 3.0 * (q - p), p);
                m_lastCubic = false;
                break;
            }
            case 'T': {
                const QPointF p = point(base);
                lineTo(p);
                m_lastCubic = false;
                break;
            }
            case 'A': {
                const double rx = num();
                const double ry = num();
                const double phi = num();
                const bool large = num() != 0.0;
                const bool sweep = num() != 0.0;
                const QPointF p = point(base);
                arcTo(rx, ry, phi, large, sweep, p);
                m_lastCubic = false;
                break;
            }
            default:
                return m_points;
            }
        }
        return m_points;
    }

    // The flattened path split at each pen lift ("M" after the first).
    QVector<QVector<QPointF>> strokes()
    {
        const QVector<QPointF> all = flatten();
        QVector<QVector<QPointF>> out;
        int begin = 0;
        for (int i = 0; i <= m_strokeStarts.size(); ++i) {
            const int end = i < m_strokeStarts.size() ? m_strokeStarts[i] : all.size();
            if (end - begin >= 2)
                out.push_back(all.mid(begin, end - begin));
            begin = end;
        }
        return out;
    }

private:
    QPointF point(const QPointF &base)
    {
        const double x = num();
        const double y = num();
        return base + QPointF(x, y);
    }

    void skipSeparators()
    {
        while (m_pos < m_d.size() && (m_d.at(m_pos).isSpace() || m_d.at(m_pos) == u','))
            ++m_pos;
    }

    double num()
    {
        skipSeparators();
        const int begin = m_pos;
        if (m_pos < m_d.size() && (m_d.at(m_pos) == u'-' || m_d.at(m_pos) == u'+'))
            ++m_pos;
        bool seenDot = false;
        while (m_pos < m_d.size()) {
            const QChar c = m_d.at(m_pos);
            if (c.isDigit()) {
                ++m_pos;
            } else if (c == u'.' && !seenDot) {
                seenDot = true;
                ++m_pos;
            } else if ((c == u'e' || c == u'E') && m_pos + 1 < m_d.size()) {
                ++m_pos;
                if (m_d.at(m_pos) == u'-' || m_d.at(m_pos) == u'+')
                    ++m_pos;
            } else {
                break;
            }
        }
        return m_d.mid(begin, m_pos - begin).toDouble();
    }

    void lineTo(const QPointF &p)
    {
        constexpr int steps = 16;
        for (int k = 1; k <= steps; ++k)
            m_points.push_back(m_cur + (p - m_cur) * (double(k) / steps));
        m_cur = p;
    }

    void cubicTo(const QPointF &c1, const QPointF &c2, const QPointF &p)
    {
        constexpr int steps = 96;
        const QPointF p0 = m_cur;
        for (int k = 1; k <= steps; ++k) {
            const double t = double(k) / steps;
            const double u = 1.0 - t;
            m_points.push_back(u * u * u * p0 + 3 * u * u * t * c1 + 3 * u * t * t * c2 + t * t * t * p);
        }
        m_cur = p;
        m_lastCtrl = c2;
        m_lastCubic = true;
    }

    // SVG arc, endpoint to center parameterization (SVG 1.1 appendix F.6.5).
    void arcTo(double rx, double ry, double phiDeg, bool large, bool sweep, const QPointF &p)
    {
        if (rx == 0.0 || ry == 0.0) {
            lineTo(p);
            return;
        }
        rx = std::abs(rx);
        ry = std::abs(ry);
        const double phi = phiDeg * M_PI / 180.0;
        const double cphi = std::cos(phi);
        const double sphi = std::sin(phi);
        const double dx = (m_cur.x() - p.x()) * 0.5;
        const double dy = (m_cur.y() - p.y()) * 0.5;
        const double x1p = cphi * dx + sphi * dy;
        const double y1p = -sphi * dx + cphi * dy;
        const double lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry);
        if (lambda > 1.0) {
            rx *= std::sqrt(lambda);
            ry *= std::sqrt(lambda);
        }
        const double num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p;
        const double den = rx * rx * y1p * y1p + ry * ry * x1p * x1p;
        const double coef = (large == sweep ? -1.0 : 1.0) * std::sqrt(std::max(0.0, num / std::max(den, 1e-12)));
        const double cxp = coef * rx * y1p / ry;
        const double cyp = -coef * ry * x1p / rx;
        const double cx = cphi * cxp - sphi * cyp + (m_cur.x() + p.x()) * 0.5;
        const double cy = sphi * cxp + cphi * cyp + (m_cur.y() + p.y()) * 0.5;
        auto angle = [](double ux, double uy, double vx, double vy) {
            return std::atan2(ux * vy - uy * vx, ux * vx + uy * vy);
        };
        const double ux = (x1p - cxp) / rx;
        const double uy = (y1p - cyp) / ry;
        const double vx = (-x1p - cxp) / rx;
        const double vy = (-y1p - cyp) / ry;
        const double theta1 = angle(1, 0, ux, uy);
        double dtheta = angle(ux, uy, vx, vy);
        if (!sweep && dtheta > 0) dtheta -= 2 * M_PI;
        else if (sweep && dtheta < 0) dtheta += 2 * M_PI;
        constexpr int steps = 96;
        for (int k = 1; k <= steps; ++k) {
            const double th = theta1 + dtheta * k / steps;
            m_points.push_back(QPointF(
                cx + rx * cphi * std::cos(th) - ry * sphi * std::sin(th),
                cy + rx * sphi * std::cos(th) + ry * cphi * std::sin(th)));
        }
        m_points.back() = p;
        m_cur = p;
    }

    QString m_d;
    int m_pos = 0;
    QPointF m_cur;
    QPointF m_start;
    QPointF m_lastCtrl;
    bool m_lastCubic = false;
    QVector<QPointF> m_points;
    QVector<int> m_strokeStarts;
};

struct HelloCurve {
    std::array<double, (kSegCount + 1) * 2> normPts {};
    // Segment i (vertex i to i + 1) is pen travel between strokes.
    std::array<bool, kSegCount> penUp {};
    std::array<double, kSegCount + 1> cumTime {};
    std::array<double, kSegCount + 1> vertexBirthSec {};
    std::array<double, kSegCount + 1> bounceDirX {};
    std::array<double, kSegCount + 1> bounceDirY {};
};

// Port of sampleHelloCurve() in hello-screen.js, extended to words with pen
// lifts: each stroke gets vertices in proportion to its length, and the jump
// to the next stroke is a single pen-up segment.
HelloCurve buildHelloCurve(const GreetingPath &greeting)
{
    HelloCurve curve;
    const QVector<QVector<QPointF>> strokes = PathFlattener(QString::fromLatin1(greeting.d)).strokes();
    const int strokeCount = std::max<int>(1, strokes.size());

    std::vector<std::vector<double>> lengths(strokes.size());
    double totalLen = 0.0;
    for (int s = 0; s < strokes.size(); ++s) {
        const QVector<QPointF> &poly = strokes[s];
        lengths[s].assign(poly.size(), 0.0);
        for (int i = 1; i < poly.size(); ++i) {
            const QPointF d = poly[i] - poly[i - 1];
            lengths[s][i] = lengths[s][i - 1] + std::hypot(d.x(), d.y());
        }
        totalLen += lengths[s].back();
    }

    const int drawSegs = kSegCount - (strokeCount - 1);
    std::vector<int> segsPerStroke(strokes.size(), 2);
    int assigned = 0;
    for (int s = 0; s < strokes.size(); ++s) {
        segsPerStroke[s] = std::max(2, int(std::round(drawSegs * lengths[s].back() / std::max(totalLen, 1e-9))));
        assigned += segsPerStroke[s];
    }
    if (!strokes.isEmpty())
        segsPerStroke.back() += drawSegs - assigned;

    std::array<int, kSegCount + 1> strokeOf {};
    int v = 0;
    for (int s = 0; s < strokes.size() && v <= kSegCount; ++s) {
        const QVector<QPointF> &poly = strokes[s];
        const std::vector<double> &len = lengths[s];
        const int n = segsPerStroke[s];
        int seg = 1;
        for (int k = 0; k <= n && v <= kSegCount; ++k, ++v) {
            const double target = (double(k) / n) * len.back();
            while (seg < poly.size() - 1 && len[seg] < target)
                ++seg;
            const double span = std::max(len[seg] - len[seg - 1], 1e-9);
            const double f = std::clamp((target - len[seg - 1]) / span, 0.0, 1.0);
            const QPointF pt = poly[seg - 1] + (poly[seg] - poly[seg - 1]) * f;
            curve.normPts[v * 2 + 0] = (pt.x() + greeting.tx) / kHelloVbW;
            curve.normPts[v * 2 + 1] = (pt.y() + greeting.ty) / kHelloVbH;
            strokeOf[v] = s;
        }
        if (v - 1 < kSegCount && s + 1 < strokes.size())
            curve.penUp[v - 1] = true;
    }
    for (; v <= kSegCount; ++v) {
        curve.normPts[v * 2 + 0] = curve.normPts[(v - 1) * 2 + 0];
        curve.normPts[v * 2 + 1] = curve.normPts[(v - 1) * 2 + 1];
        strokeOf[v] = strokeOf[v - 1];
    }
    const auto &n = curve.normPts;

    std::array<double, kSegCount> rawTurn {};
    for (int i = 1; i < kSegCount; ++i) {
        if (curve.penUp[i - 1] || curve.penUp[i])
            continue;
        const double ax = (n[i * 2] - n[(i - 1) * 2]) * kHelloVbW;
        const double ay = (n[i * 2 + 1] - n[(i - 1) * 2 + 1]) * kHelloVbH;
        const double bx = (n[(i + 1) * 2] - n[i * 2]) * kHelloVbW;
        const double by = (n[(i + 1) * 2 + 1] - n[i * 2 + 1]) * kHelloVbH;
        double la = std::hypot(ax, ay);
        double lb = std::hypot(bx, by);
        if (la == 0) la = 1;
        if (lb == 0) lb = 1;
        rawTurn[i] = std::acos(std::clamp((ax * bx + ay * by) / (la * lb), -1.0, 1.0));
    }

    constexpr int smoothR = 12;
    for (int i = 0; i < kSegCount; ++i) {
        double sum = 0, wSum = 0;
        for (int k = -smoothR; k <= smoothR; ++k) {
            const int idx = std::clamp(i + k, 0, kSegCount - 1);
            const double w = 1.0 - std::abs(k) / double(smoothR + 1);
            sum += rawTurn[idx] * w;
            wSum += w;
        }
        const double avgTurn = sum / wSum;
        curve.cumTime[i + 1] = curve.cumTime[i]
            + (curve.penUp[i] ? kPenLiftWeight : 1.0 + std::min(1.4, avgTurn * 9.5));
    }
    const double totalTimeWeight = curve.cumTime[kSegCount] != 0 ? curve.cumTime[kSegCount] : 1.0;
    for (double &t : curve.cumTime)
        t /= totalTimeWeight;

    const CubicBezier easeScribble(0.35, 0.04, 0.62, 1.0);
    for (int i = 0; i <= kSegCount; ++i) {
        const double targetP = curve.cumTime[i];
        double lo = 0, hi = 1;
        for (int iter = 0; iter < 18; ++iter) {
            const double mid = 0.5 * (lo + hi);
            if (easeScribble(mid) < targetP) lo = mid;
            else hi = mid;
        }
        curve.vertexBirthSec[i] = 0.5 * (lo + hi) * kScribbleDur;
    }

    std::array<double, kSegCount + 1> tanX {}, tanY {};
    for (int i = 0; i <= kSegCount; ++i) {
        const int i0 = (i > 0 && strokeOf[i - 1] == strokeOf[i]) ? i - 1 : i;
        const int i1 = (i < kSegCount && strokeOf[i + 1] == strokeOf[i]) ? i + 1 : i;
        const double dx = (n[i1 * 2] - n[i0 * 2]) * kHelloVbW;
        const double dy = (n[i1 * 2 + 1] - n[i0 * 2 + 1]) * kHelloVbH;
        double len = std::hypot(dx, dy);
        if (len == 0) len = 1;
        tanX[i] = dx / len;
        tanY[i] = dy / len;
    }

    std::array<double, kSegCount + 1> rawBx {}, rawBy {};
    for (int i = 0; i <= kSegCount; ++i) {
        int iPrev = i;
        int iNext = i;
        while (iPrev > std::max(0, i - 4) && strokeOf[iPrev - 1] == strokeOf[i]) --iPrev;
        while (iNext < std::min(kSegCount, i + 4) && strokeOf[iNext + 1] == strokeOf[i]) ++iNext;
        rawBx[i] = (tanX[iPrev] - tanX[iNext]) * 2.2;
        rawBy[i] = (tanY[iPrev] - tanY[iNext]) * 2.2 - 0.52;
    }

    constexpr int bounceSmoothR = 14;
    for (int i = 0; i <= kSegCount; ++i) {
        double sx = 0, sy = 0, ws = 0;
        for (int k = -bounceSmoothR; k <= bounceSmoothR; ++k) {
            const int idx = std::clamp(i + k, 0, kSegCount);
            const double w = 1.0 - std::abs(k) / double(bounceSmoothR + 1);
            sx += rawBx[idx] * w;
            sy += rawBy[idx] * w;
            ws += w;
        }
        sx /= ws;
        sy /= ws;
        const double len = std::hypot(sx, sy);
        const double gain = len > 1e-4 ? len / (len + 0.28) : 0.0;
        curve.bounceDirX[i] = len > 1e-4 ? (sx / len) * gain : 0.0;
        curve.bounceDirY[i] = len > 1e-4 ? (sy / len) * gain : -0.4;
    }
    return curve;
}

void put16(QImage &img, int x, int y, double t, int blue = 0)
{
    const int v = qRound(std::clamp(t, 0.0, 1.0) * 65535.0);
    reinterpret_cast<QRgb *>(img.scanLine(y))[x] = qRgb(v >> 8, v & 0xff, blue);
}

double encodePos(double v) { return (v - kPosMin) / kPosSpan; }

void writeCurveRows(QImage &img, int rowBase, const HelloCurve &curve)
{
    for (int i = 0; i <= kSegCount; ++i) {
        put16(img, i, rowBase + 0, encodePos(curve.normPts[i * 2 + 0]), i < kSegCount && curve.penUp[i] ? 255 : 0);
        put16(img, i, rowBase + 1, encodePos(curve.normPts[i * 2 + 1]));
        put16(img, i, rowBase + 2, (curve.bounceDirX[i] + 1.0) * 0.5);
        put16(img, i, rowBase + 3, (curve.bounceDirY[i] + 1.0) * 0.5);
        put16(img, i, rowBase + 4, curve.vertexBirthSec[i] / kScribbleDur);
        put16(img, i, rowBase + 5, curve.cumTime[i]);
    }
    for (int c = 0; c < kChunkCount; ++c) {
        double minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9;
        for (int i = c * kChunkSize; i <= (c + 1) * kChunkSize; ++i) {
            minX = std::min(minX, curve.normPts[i * 2]);
            maxX = std::max(maxX, curve.normPts[i * 2]);
            minY = std::min(minY, curve.normPts[i * 2 + 1]);
            maxY = std::max(maxY, curve.normPts[i * 2 + 1]);
        }
        put16(img, c * 4 + 0, rowBase + 6, encodePos(minX));
        put16(img, c * 4 + 1, rowBase + 6, encodePos(minY));
        put16(img, c * 4 + 2, rowBase + 6, encodePos(maxX));
        put16(img, c * 4 + 3, rowBase + 6, encodePos(maxY));
    }
}

// One block of kCurveRows rows per greeting, stacked in kGreetings order.
QImage buildCurveImage()
{
    QImage img(kSegCount + 1, kCurveRows * int(kGreetings.size()), QImage::Format_RGB32);
    img.fill(Qt::black);
    for (size_t w = 0; w < kGreetings.size(); ++w)
        writeCurveRows(img, int(w) * kCurveRows, buildHelloCurve(kGreetings[w]));
    return img;
}

// Felzenszwalb & Huttenlocher squared distance transform, as in hello-screen.js.
void edt1d(const float *f, int n, int *v, float *z, float *d)
{
    int k = 0;
    v[0] = 0;
    z[0] = -1e20f;
    z[1] = 1e20f;
    for (int q = 1; q < n; ++q) {
        float s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k]);
        while (s <= z[k]) {
            --k;
            s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k]);
        }
        ++k;
        v[k] = q;
        z[k] = s;
        z[k + 1] = 1e20f;
    }
    k = 0;
    for (int q = 0; q < n; ++q) {
        while (z[k + 1] < q) ++k;
        const float dx = float(q - v[k]);
        d[q] = dx * dx + f[v[k]];
    }
}

std::vector<float> edt2d(const std::vector<quint8> &mask, int w, int h)
{
    constexpr float INF = 1e12f;
    std::vector<float> grid(size_t(w) * h);
    for (size_t i = 0; i < grid.size(); ++i)
        grid[i] = mask[i] ? 0.0f : INF;
    const int maxDim = std::max(w, h);
    std::vector<float> f(maxDim), d(maxDim), z(maxDim + 1);
    std::vector<int> v(maxDim);
    for (int x = 0; x < w; ++x) {
        for (int y = 0; y < h; ++y) f[y] = grid[size_t(y) * w + x];
        edt1d(f.data(), h, v.data(), z.data(), d.data());
        for (int y = 0; y < h; ++y) grid[size_t(y) * w + x] = d[y];
    }
    for (int y = 0; y < h; ++y) {
        float *row = grid.data() + size_t(y) * w;
        for (int x = 0; x < w; ++x) f[x] = row[x];
        edt1d(f.data(), w, v.data(), z.data(), d.data());
        for (int x = 0; x < w; ++x) row[x] = std::sqrt(d[x]);
    }
    return grid;
}

// Port of buildIconSdfTexture() in hello-screen.js.
QImage buildIconSdfImage()
{
    const int size = kSdfSize;
    QImage coverage(size, size, QImage::Format_ARGB32_Premultiplied);
    coverage.fill(Qt::transparent);
    QSvgRenderer svg(QStringLiteral(":/icon.icon/Assets/icon.svg"));
    if (svg.isValid()) {
        const QSizeF natural = svg.viewBoxF().size();
        const double aspect = natural.height() > 0 ? natural.width() / natural.height() : 24.0 / 30.0;
        const double drawH = size * 0.72;
        const double drawW = drawH * aspect;
        const double ox = (size - drawW) * 0.5;
        const double oy = (size - drawH) * 0.5 + size * 0.03;
        QPainter painter(&coverage);
        painter.setRenderHint(QPainter::Antialiasing);
        painter.setRenderHint(QPainter::SmoothPixmapTransform);
        svg.render(&painter, QRectF(ox, oy, drawW, drawH));
    }

    const int n = size * size;
    std::vector<quint8> inside(n), outside(n);
    std::vector<float> alpha(n);
    for (int y = 0; y < size; ++y) {
        const QRgb *row = reinterpret_cast<const QRgb *>(coverage.constScanLine(y));
        for (int x = 0; x < size; ++x) {
            const int a = qAlpha(row[x]);
            const int i = y * size + x;
            alpha[i] = a / 255.0f;
            inside[i] = a >= 128 ? 1 : 0;
            outside[i] = a < 128 ? 1 : 0;
        }
    }
    const std::vector<float> distToInside = edt2d(inside, size, size);
    const std::vector<float> distToOutside = edt2d(outside, size, size);
    std::vector<float> sd(n);
    for (int i = 0; i < n; ++i) {
        float dist = inside[i] ? -distToOutside[i] : distToInside[i];
        if (alpha[i] > 0.0f && alpha[i] < 1.0f) dist = 0.5f - alpha[i];
        sd[i] = dist;
    }
    auto sampleSd = [&](int x, int y) {
        return sd[size_t(std::clamp(y, 0, size - 1)) * size + std::clamp(x, 0, size - 1)];
    };

    QImage img(size, size, QImage::Format_RGB32);
    for (int y = 0; y < size; ++y) {
        for (int x = 0; x < size; ++x) {
            const float gx = (sampleSd(x + 1, y - 1) + 2 * sampleSd(x + 1, y) + sampleSd(x + 1, y + 1))
                           - (sampleSd(x - 1, y - 1) + 2 * sampleSd(x - 1, y) + sampleSd(x - 1, y + 1));
            const float gy = (sampleSd(x - 1, y + 1) + 2 * sampleSd(x, y + 1) + sampleSd(x + 1, y + 1))
                           - (sampleSd(x - 1, y - 1) + 2 * sampleSd(x, y - 1) + sampleSd(x + 1, y - 1));
            double turn = std::atan2(double(gy), double(gx)) / (2.0 * M_PI);
            if (turn < 0) turn += 1.0;
            const int angle = int(std::lround(turn * 256.0)) & 0xff;
            put16(img, x, y, (sd[size_t(y) * size + x] + kSdfRange) / (2.0 * kSdfRange), angle);
        }
    }
    return img;
}

} // namespace

HelloImageProvider::HelloImageProvider()
    : QQuickImageProvider(QQmlImageProviderBase::Image)
{
}

QImage HelloImageProvider::requestImage(const QString &id, QSize *size, const QSize &)
{
    QImage image;
    if (id == QLatin1String("curve")) {
        static const QImage curve = buildCurveImage();
        image = curve;
    } else if (id == QLatin1String("icon-sdf")) {
        static const QImage sdf = buildIconSdfImage();
        image = sdf;
    }
    if (size)
        *size = image.size();
    return image;
}

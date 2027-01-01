.pragma library

// Whether words are sung around this time, or show a moment before they are: lines have to
// rise into place first. Gaps of up to five seconds count as sung.
function sungAt(lines, position) {
    const lead = 1.3
    let end = -Infinity
    let next = Infinity
    for (let i = 0; i < lines.length; ++i) {
        const line = lines[i]
        if (line.isCredit || !(line.text || "").trim().length)
            continue
        if (line.time > position + lead) {
            next = line.time
            break
        }
        end = Math.max(end, line.end > line.time ? line.end : line.time + 5)
    }
    return position <= end + 1.2 || next - end <= 5
}

"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.PlainLrcParser = void 0;
class PlainLrcParser {
    static parseStamp(minStr, secStr) {
        const min = parseInt(minStr, 10);
        const sec = parseFloat(secStr);
        return Math.round((min * 60 + sec) * 1000);
    }
    static parse(lrcText, providerId = 'lrclib', providerRef) {
        if (!lrcText || typeof lrcText !== 'string')
            return null;
        const rawLines = lrcText.split(/\r?\n/);
        const lineEntries = [];
        for (const rawLine of rawLines) {
            const trimmed = rawLine.trim();
            if (!trimmed)
                continue;
            // Extract all timestamps
            const lineStampRegex = /\[(\d{1,2}):(\d{2}(?:\.\d{1,3})?)\]/g;
            const timestamps = [];
            let lastIndex = 0;
            let match;
            while ((match = lineStampRegex.exec(trimmed)) !== null) {
                timestamps.push(PlainLrcParser.parseStamp(match[1], match[2]));
                lastIndex = lineStampRegex.lastIndex;
            }
            if (timestamps.length === 0)
                continue;
            const content = trimmed.substring(lastIndex).trim();
            if (!content)
                continue;
            for (const ts of timestamps) {
                lineEntries.push({
                    startMs: ts,
                    text: content
                });
            }
        }
        if (lineEntries.length === 0)
            return null;
        lineEntries.sort((a, b) => a.startMs - b.startMs);
        const lines = [];
        for (let i = 0; i < lineEntries.length; i++) {
            const entry = lineEntries[i];
            const nextStartMs = (i < lineEntries.length - 1)
                ? lineEntries[i + 1].startMs
                : entry.startMs + 4000;
            const endMs = Math.max(entry.startMs + 500, nextStartMs);
            lines.push({
                startMs: entry.startMs,
                endMs,
                text: entry.text
            });
        }
        return {
            syncLevel: 'line',
            instrumental: false,
            aiGenerated: false,
            aiSynced: false,
            providerId,
            providerRef,
            lines
        };
    }
}
exports.PlainLrcParser = PlainLrcParser;

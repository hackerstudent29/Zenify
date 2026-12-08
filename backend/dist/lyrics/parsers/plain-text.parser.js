"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.PlainTextParser = void 0;
class PlainTextParser {
    /**
     * Scrubs unwanted junk like credits, video links, and website ads.
     */
    static clean(text) {
        if (!text)
            return '';
        const lines = text.split(/\r?\n/);
        const cleanedLines = [];
        const garbageKeywordRegex = /\b(submit corrections|paroles de la chanson|writer\(s\)|all rights reserved|subscribe|official video|stream now|lyrics for .* by)\b/i;
        for (let rawLine of lines) {
            let line = rawLine.trim();
            if (!line)
                continue;
            // Drop HTML comment lines or tags
            if (line.includes('<!--') || line.includes('-->') || (line.startsWith('<') && line.endsWith('>')) || line.includes('<script')) {
                continue;
            }
            // Remove trailing Embed digits
            line = line.replace(/\d*Embed$/i, '').trim();
            line = line.replace(/\*{5,}.*?\*{5,}/g, '').trim();
            if (!line)
                continue;
            const lower = line.toLowerCase();
            if (lower.startsWith('http://') || lower.startsWith('https://'))
                continue;
            if (lower.startsWith('follow us') || lower.startsWith('subscribe'))
                continue;
            if (garbageKeywordRegex.test(lower))
                continue;
            cleanedLines.push(line);
        }
        return cleanedLines.join('\n').trim();
    }
    static parse(plainText, providerId = 'lyrics.ovh', providerRef) {
        if (!plainText || typeof plainText !== 'string')
            return null;
        const cleaned = PlainTextParser.clean(plainText);
        const rawLines = cleaned.split(/\r?\n/).map(l => l.trim()).filter(Boolean);
        if (rawLines.length === 0)
            return null;
        // For plain lyrics, assign a sequential 3-second placeholder per line for display structure
        const lines = rawLines.map((text, idx) => ({
            startMs: idx * 3000,
            endMs: (idx + 1) * 3000,
            text
        }));
        return {
            syncLevel: 'plain',
            instrumental: false,
            aiGenerated: false,
            aiSynced: false,
            providerId,
            providerRef,
            lines
        };
    }
}
exports.PlainTextParser = PlainTextParser;

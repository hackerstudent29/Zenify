"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || (function () {
    var ownKeys = function(o) {
        ownKeys = Object.getOwnPropertyNames || function (o) {
            var ar = [];
            for (var k in o) if (Object.prototype.hasOwnProperty.call(o, k)) ar[ar.length] = k;
            return ar;
        };
        return ownKeys(o);
    };
    return function (mod) {
        if (mod && mod.__esModule) return mod;
        var result = {};
        if (mod != null) for (var k = ownKeys(mod), i = 0; i < k.length; i++) if (k[i] !== "default") __createBinding(result, mod, k[i]);
        __setModuleDefault(result, mod);
        return result;
    };
})();
Object.defineProperty(exports, "__esModule", { value: true });
exports.JioSaavnLyricsProvider = void 0;
const plain_text_parser_1 = require("../parsers/plain-text.parser");
const matching_guard_1 = require("../matching-guard");
class JioSaavnLyricsProvider {
    id = 'jiosaavn';
    tier = 'P';
    supports(track) {
        return Boolean(track && (track.providerId || track.title));
    }
    async fetch(query, _signal) {
        try {
            const { CleanCdnAudioService } = await Promise.resolve().then(() => __importStar(require('../../services/clean-cdn-audio.service.js')));
            let text = null;
            let refId = undefined;
            if (query.providerId) {
                const cleanId = String(query.providerId).replace(/^saavn-/, '').trim();
                text = await CleanCdnAudioService.getLyrics(cleanId);
                refId = cleanId;
                if (text && query.language && matching_guard_1.MatchingGuard.isLyricsLanguageMismatch(text, query.language)) {
                    text = null;
                }
            }
            if (!text) {
                text = await CleanCdnAudioService.resolveLyrics(query.title, query.artist, query.language, query.album);
            }
            if (text && query.language && matching_guard_1.MatchingGuard.isLyricsLanguageMismatch(text, query.language)) {
                return null;
            }
            if (text && text.trim().length > 20) {
                const doc = plain_text_parser_1.PlainTextParser.parse(text, this.id, refId);
                if (doc) {
                    doc.language = query.language;
                    return doc;
                }
            }
        }
        catch { }
        return null;
    }
}
exports.JioSaavnLyricsProvider = JioSaavnLyricsProvider;

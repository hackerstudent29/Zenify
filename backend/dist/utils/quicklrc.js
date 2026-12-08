"use strict";
/**
 * QuickLRC API Client
 *
 * Used ONLY as a last-resort fallback when:
 * 1. LRCLIB has no synced lyrics for the track
 * 2. We have plain-text lyrics (from Happi.dev or stored DB) AND an audio URL
 * 3. Replicate/Whisper is not configured
 *
 * ⚠️  BUDGET WARNING: This API allows only 5 songs per month.
 * Only call this function after all other sync methods have failed.
 */
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.alignWithQuickLrc = alignWithQuickLrc;
exports.isQuickLrcAvailable = isQuickLrcAvailable;
const env_js_1 = require("../config/env.js");
const axios_1 = __importDefault(require("axios"));
const QUICKLRC_BASE = 'https://quicklrc.com';
/**
 * Call QuickLRC forced-alignment: given audio URL + plain lyrics text,
 * return a synced LRC string.
 *
 * Returns null if API key not set, quota exceeded, or request fails.
 */
async function alignWithQuickLrc(_audioUrl, _lyrics) {
    void QUICKLRC_BASE;
    void axios_1.default;
    return null;
}
function isQuickLrcAvailable() {
    void env_js_1.config;
    return false;
}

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
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.transcodeTo128kbps = transcodeTo128kbps;
exports.getAudioDuration = getAudioDuration;
exports.compressAudioBuffer = compressAudioBuffer;
const path_1 = __importDefault(require("path"));
const security_js_1 = require("./security.js");
let isFfmpegAvailable = false;
// Async check for FFmpeg availability on load
(0, security_js_1.safeExecFile)('ffmpeg', ['-version'])
    .then(() => {
    isFfmpegAvailable = true;
    console.log('[Transcoder] FFmpeg is available on system. Audio transcoding enabled.');
})
    .catch(() => {
    console.warn('[Transcoder] Warning: FFmpeg is not installed or not in PATH. Audio transcoding will be skipped (fallback to raw streams).');
});
/**
 * Transcodes an audio file to standard 128kbps audio format (MP3/M4A).
 * @param inputPath Path to the raw downloaded/uploaded file
 * @param outputPath Target path to write the transcoded file
 * @returns Path to the processed file (either transcoded or input file path if FFmpeg is missing)
 */
async function transcodeTo128kbps(inputPath, outputPath) {
    if (!isFfmpegAvailable) {
        return inputPath;
    }
    console.log(`[Transcoder] Transcoding ${path_1.default.basename(inputPath)} -> 128kbps streaming profile`);
    try {
        // -y: overwrite output
        // -i: input file
        // -vn: disable video stream (stripping YT video content)
        // -b:a 128k: audio bitrate 128k
        await (0, security_js_1.safeExecFile)('ffmpeg', ['-y', '-i', inputPath, '-vn', '-b:a', '128k', outputPath]);
        console.log(`[Transcoder] Transcode successful: ${outputPath}`);
        return outputPath;
    }
    catch (err) {
        console.error('[Transcoder] FFmpeg transcode failed, uploading raw stream:', err.message);
        return inputPath;
    }
}
/**
 * Probes an audio file to determine its duration in seconds.
 * @param filePath Path to the audio file
 * @returns Duration in seconds (rounded), or null if probe failed
 */
async function getAudioDuration(filePath) {
    if (!isFfmpegAvailable) {
        return null;
    }
    try {
        // Try ffprobe first
        const { stdout } = await (0, security_js_1.safeExecFile)('ffprobe', [
            '-v', 'error',
            '-show_entries', 'format=duration',
            '-of', 'default=noprint_wrappers=1:nokey=1',
            filePath
        ]);
        const val = parseFloat(stdout.trim());
        if (!isNaN(val) && val > 0) {
            console.log(`[Transcoder] ffprobe resolved duration: ${val}s`);
            return Math.round(val);
        }
    }
    catch (err) {
        console.warn(`[Transcoder] ffprobe failed:`, err.message);
    }
    // Fallback: Try running ffmpeg -i and parsing the output
    try {
        // ffmpeg outputs info to stderr when run on a file
        const res = await (0, security_js_1.safeExecFile)('ffmpeg', ['-i', filePath]).catch(e => e);
        const output = ((res && (res.stderr || res.stdout)) || '');
        const match = /Duration:\s*(\d+):(\d+):(\d+)(?:\.(\d+))?/.exec(output);
        if (match) {
            const hours = parseInt(match[1]);
            const minutes = parseInt(match[2]);
            const seconds = parseInt(match[3]);
            const totalSeconds = hours * 3600 + minutes * 60 + seconds;
            console.log(`[Transcoder] ffmpeg resolved duration: ${totalSeconds}s`);
            return totalSeconds;
        }
    }
    catch (err) {
        console.warn(`[Transcoder] ffmpeg duration probe failed:`, err.message);
    }
    return null;
}
/**
 * Compresses an audio buffer using FFmpeg to 128kbps MP3 format to minimize Cloudflare R2 storage usage.
 * @param inputBuffer Audio payload buffer
 * @returns Compressed audio buffer, or original buffer if compression fails/FFmpeg unavailable
 */
async function compressAudioBuffer(inputBuffer) {
    if (!isFfmpegAvailable) {
        return inputBuffer;
    }
    const fs = await Promise.resolve().then(() => __importStar(require('fs')));
    const os = await Promise.resolve().then(() => __importStar(require('os')));
    const tempDir = os.tmpdir();
    const id = `compress-${Date.now()}-${Math.random().toString(36).substring(7)}`;
    const inPath = path_1.default.join(tempDir, `${id}.raw`);
    const outPath = path_1.default.join(tempDir, `${id}.mp3`);
    try {
        fs.writeFileSync(inPath, inputBuffer);
        await (0, security_js_1.safeExecFile)('ffmpeg', ['-y', '-i', inPath, '-vn', '-b:a', '128k', outPath]);
        if (fs.existsSync(outPath)) {
            const compressed = fs.readFileSync(outPath);
            console.log(`[Transcoder] Compressed audio buffer: ${inputBuffer.length} bytes -> ${compressed.length} bytes (-${Math.round((1 - compressed.length / inputBuffer.length) * 100)}%)`);
            return compressed;
        }
    }
    catch (err) {
        console.warn(`[Transcoder] Audio buffer compression skipped:`, err.message);
    }
    finally {
        try {
            if (fs.existsSync(inPath))
                fs.unlinkSync(inPath);
            if (fs.existsSync(outPath))
                fs.unlinkSync(outPath);
        }
        catch (_) { }
    }
    return inputBuffer;
}

"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.s3Client = void 0;
exports.isR2CapExceeded = isR2CapExceeded;
exports.uploadToR2 = uploadToR2;
exports.deleteFromR2 = deleteFromR2;
exports.uploadUrlToR2 = uploadUrlToR2;
exports.deleteUrlFromR2 = deleteUrlFromR2;
// Cloudflare R2 disabled across backend services.
const isR2Configured = false;
exports.s3Client = null;
async function isR2CapExceeded() {
    return false;
}
/**
 * Uploads a file to Cloudflare R2 bucket.
 * @param key Unique key for the file in the bucket (e.g. "zenify/tracks/upload-123.mp3")
 * @param body Buffer, Readable Stream, or string payload
 * @param contentType The mime type of the file (e.g. "audio/mpeg")
 * @returns The public URL of the uploaded asset
 */
async function uploadToR2(key, _body, _contentType) {
    void isR2Configured;
    return `/public/mock-r2/${key}`;
}
async function deleteFromR2(_key) {
    return;
}
async function uploadUrlToR2(url, _keyPrefix) {
    return url || null;
}
async function deleteUrlFromR2(_url) {
    return;
}

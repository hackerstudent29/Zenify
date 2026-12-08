"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.Vibrant = exports.SharpImage = void 0;
const axios_1 = __importDefault(require("axios"));
const sharp_1 = __importDefault(require("sharp"));
const core_1 = require("@vibrant/core");
Object.defineProperty(exports, "Vibrant", { enumerable: true, get: function () { return core_1.Vibrant; } });
const generator_default_1 = require("@vibrant/generator-default");
const image_1 = require("@vibrant/image");
const quantizer_mmcq_1 = require("@vibrant/quantizer-mmcq");
const HTTP_URL_REGEX = /^https?:\/\/.*/i;
const MAX_IMAGE_BYTES = 15 * 1024 * 1024;
const MAX_INPUT_PIXELS = 4096 * 4096;
const DECODE_MAX_DIMENSION = 512;
/**
 * Sharp-backed Vibrant Image implementation.
 * Decodes JPEG/PNG/WebP/GIF/AVIF/SVG safely via libvips without vulnerable Jimp/file-type dependencies.
 */
class SharpImage extends image_1.ImageBase {
    _imageData;
    _getData() {
        if (!this._imageData) {
            throw new Error('Image not loaded');
        }
        return this._imageData;
    }
    async _decodeBuffer(input) {
        const { data, info } = await (0, sharp_1.default)(input, { limitInputPixels: MAX_INPUT_PIXELS })
            .resize({
            width: DECODE_MAX_DIMENSION,
            height: DECODE_MAX_DIMENSION,
            fit: 'inside',
            withoutEnlargement: true,
        })
            .ensureAlpha()
            .raw()
            .toBuffer({ resolveWithObject: true });
        this._imageData = {
            data,
            width: info.width,
            height: info.height,
        };
        return this;
    }
    async load(image) {
        if (Buffer.isBuffer(image)) {
            return this._decodeBuffer(image);
        }
        if (typeof image === 'string') {
            if (HTTP_URL_REGEX.test(image)) {
                const res = await axios_1.default.get(image, {
                    responseType: 'arraybuffer',
                    timeout: 10000,
                    maxContentLength: MAX_IMAGE_BYTES,
                });
                return this._decodeBuffer(Buffer.from(res.data));
            }
            return this._decodeBuffer(image);
        }
        throw new Error('Cannot load HTMLImageElement in Node environment');
    }
    clear() {
        this._imageData = undefined;
    }
    update(imageData) {
        this._imageData = imageData;
    }
    getWidth() {
        return this._getData().width;
    }
    getHeight() {
        return this._getData().height;
    }
    resize(targetWidth, targetHeight, _ratio) {
        const src = this._getData();
        const dstW = Math.max(1, Math.round(targetWidth));
        const dstH = Math.max(1, Math.round(targetHeight));
        if (dstW === src.width && dstH === src.height)
            return;
        const out = Buffer.allocUnsafe(dstW * dstH * 4);
        const srcData = src.data;
        const xScale = src.width / dstW;
        const yScale = src.height / dstH;
        for (let y = 0; y < dstH; y++) {
            const sy = Math.min(src.height - 1, Math.floor(y * yScale));
            const srcRowOffset = sy * src.width;
            const dstRowOffset = y * dstW;
            for (let x = 0; x < dstW; x++) {
                const sx = Math.min(src.width - 1, Math.floor(x * xScale));
                const sIdx = (srcRowOffset + sx) * 4;
                const dIdx = (dstRowOffset + x) * 4;
                out[dIdx] = srcData[sIdx];
                out[dIdx + 1] = srcData[sIdx + 1];
                out[dIdx + 2] = srcData[sIdx + 2];
                out[dIdx + 3] = srcData[sIdx + 3];
            }
        }
        this._imageData = {
            data: out,
            width: dstW,
            height: dstH,
        };
    }
    getPixelCount() {
        const data = this._getData();
        return data.width * data.height;
    }
    getImageData() {
        return this._getData();
    }
    remove() {
        this._imageData = undefined;
    }
}
exports.SharpImage = SharpImage;
const pipeline = new core_1.BasicPipeline()
    .filter.register('default', (r, g, b, a) => a >= 125 && !(r > 250 && g > 250 && b > 250))
    .quantizer.register('mmcq', quantizer_mmcq_1.MMCQ)
    .generator.register('default', generator_default_1.DefaultGenerator);
core_1.Vibrant.DefaultOpts.ImageClass = SharpImage;
core_1.Vibrant.DefaultOpts.quantizer = 'mmcq';
core_1.Vibrant.DefaultOpts.generators = ['default'];
core_1.Vibrant.DefaultOpts.filters = ['default'];
core_1.Vibrant.use(pipeline);

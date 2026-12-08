"use strict";
/**
 * AI utility wrapper — external Vercel AI / LLM calls are disabled.
 */
Object.defineProperty(exports, "__esModule", { value: true });
exports.FAST_MODEL = exports.DEFAULT_MODEL = void 0;
exports.askAI = askAI;
exports.askAIChat = askAIChat;
exports.extractObject = extractObject;
exports.extractObjectChat = extractObjectChat;
exports.DEFAULT_MODEL = 'openai/gpt-4o';
exports.FAST_MODEL = 'openai/gpt-4o-mini';
async function askAI(_prompt, _model = exports.DEFAULT_MODEL) {
    throw new Error('AI Gateway is disabled');
}
async function askAIChat(_messages, _model = exports.DEFAULT_MODEL) {
    throw new Error('AI Gateway is disabled');
}
async function extractObject(_prompt, _schema, _model = exports.DEFAULT_MODEL) {
    throw new Error('AI Gateway is disabled');
}
async function extractObjectChat(_messages, _schema, _model = exports.DEFAULT_MODEL) {
    throw new Error('AI Gateway is disabled');
}

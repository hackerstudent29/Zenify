"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.JsonStore = void 0;
const promises_1 = require("node:fs/promises");
const node_path_1 = require("node:path");
/**
 * Small durable store: one JSON file, serialized updates, atomic replace
 * (write temp then rename) and crash/corruption recovery (a bad file is moved
 * aside, never crashes the server). Fine for gifts/invites/profiles; swap for
 * a database if volume grows.
 */
class JsonStore {
    file;
    initial;
    state;
    chain = Promise.resolve();
    constructor(file, initial) {
        this.file = file;
        this.initial = initial;
    }
    async init() {
        await (0, promises_1.mkdir)((0, node_path_1.dirname)(this.file), { recursive: true });
        try {
            this.state = JSON.parse(await (0, promises_1.readFile)(this.file, 'utf8'));
        }
        catch (e) {
            if (e.code !== 'ENOENT') {
                try {
                    await (0, promises_1.rename)(this.file, `${this.file}.corrupt-${Date.now()}`);
                }
                catch {
                    /* ignore */
                }
            }
            this.state = this.initial();
        }
        return this;
    }
    /** Current snapshot. Treat as read-only. */
    read() {
        return this.state;
    }
    /** Apply [fn] atomically. If it throws, the state is left untouched. */
    update(fn) {
        const run = async () => {
            const draft = structuredClone(this.state);
            const out = fn(draft);
            const tmp = `${this.file}.tmp`;
            await (0, promises_1.writeFile)(tmp, JSON.stringify(draft), { mode: 0o600 });
            await (0, promises_1.rename)(tmp, this.file);
            this.state = draft;
            return out;
        };
        const p = this.chain.then(run, run);
        this.chain = p.catch(() => undefined);
        return p;
    }
}
exports.JsonStore = JsonStore;

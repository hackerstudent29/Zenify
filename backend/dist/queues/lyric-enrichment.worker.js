"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.LyricEnrichmentWorker = exports.ElasticLyricWorker = void 0;
const lyric_enrichment_service_js_1 = require("../services/lyric-enrichment.service.js");
/**
 * ELASTIC AUTO-SCALING CONCURRENT LYRIC WORKER POOL
 * Dynamically scales concurrency from 1 to 128+ concurrent worker threads
 * based in real time on incoming listening requests and batch load.
 *
 * Concurrency Scale Table:
 * - 1 active request   -> 1 worker
 * - 2 active requests  -> 2 workers
 * - 5 active requests  -> 5 workers
 * - 10 active requests -> 10 workers
 * - 20 active requests -> 20 workers
 * - 50 active requests -> 50 workers
 * - 100+ requests      -> 100+ workers
 *
 * Automatically scales down to 0 idle workers when queue drains.
 * Provides in-flight single-flight deduplication so multiple users listening
 * to the same track simultaneously share the single active resolution promise.
 */
class ElasticLyricWorker {
    static POLL_INTERVAL_MS = 30 * 60 * 1000; // 30 minutes background sweep (on-demand enrichment handles active playback)
    static MAX_ALLOWED_CONCURRENCY = 128; // Dynamic scaling ceiling
    static SWEEP_DISCOVERY_BATCH = 15; // Batch discovery size for sweeps
    static queue = [];
    static activeWorkers = 0;
    static inFlightJobs = new Map();
    static sweepIntervalTimer = null;
    static isSweepRunning = false;
    // Real-time runtime metrics
    static totalProcessed = 0;
    static totalSucceeded = 0;
    static totalAdjusted = 0;
    static peakConcurrency = 0;
    /**
     * Enqueue a track for elastic asynchronous lyrics enrichment & onset alignment.
     * Deduplicates in-flight requests for the same track.
     */
    static async enqueue(trackId, options = {}) {
        return { success: false, trackId, status: 'skipped', reason: 'On-demand native lyrics resolver; background AI worker retired' };
    }
    static scaleWorkers() {
        const demand = this.queue.length + this.activeWorkers;
        const targetConcurrency = Math.min(this.MAX_ALLOWED_CONCURRENCY, Math.max(1, demand));
        if (targetConcurrency > this.peakConcurrency) {
            this.peakConcurrency = targetConcurrency;
        }
        // Spawn new concurrent worker threads as long as we haven't reached target concurrency
        while (this.activeWorkers < targetConcurrency && this.queue.length > 0) {
            this.spawnWorker();
        }
    }
    /**
     * Spawns an individual asynchronous worker thread that consumes jobs from the priority queue.
     * When the queue is drained, the thread gracefully terminates and decrements activeWorkers.
     */
    static spawnWorker() {
        this.activeWorkers++;
        const currentActive = this.activeWorkers;
        console.log(`[ElasticLyricWorker] Scaled UP concurrency -> ${currentActive} active workers (Queue depth: ${this.queue.length})`);
        (async () => {
            try {
                while (this.queue.length > 0) {
                    const job = this.queue.shift();
                    if (!job)
                        break;
                    await this.executeJob(job);
                }
            }
            finally {
                this.activeWorkers--;
                console.log(`[ElasticLyricWorker] Worker thread finished. Scaled DOWN concurrency -> ${this.activeWorkers} active workers (Queue depth: ${this.queue.length})`);
            }
        })();
    }
    /**
     * Executes an individual job with tracking and promise resolution.
     */
    static async executeJob(job) {
        try {
            const result = await lyric_enrichment_service_js_1.LyricEnrichmentService.processTrack(job.trackId, {
                force: job.force,
                userInitiated: job.userInitiated
            });
            this.totalProcessed++;
            if (result.success) {
                this.totalSucceeded++;
            }
            if (result.source?.toLowerCase().includes('onset_aligned') || result.enrichmentType === 'aligned_plain') {
                this.totalAdjusted++;
            }
            job.resolve(result);
        }
        catch (err) {
            console.error(`[ElasticLyricWorker] Job execution error for track "${job.trackId}":`, err.message);
            this.totalProcessed++;
            job.reject(err);
        }
        finally {
            this.inFlightJobs.delete(job.trackId);
        }
    }
    /**
     * Start the 24/7 background database sweeper with elastic concurrency.
     */
    static start() { }
    /**
     * Stop the worker interval gracefully
     */
    static stop() {
        if (this.sweepIntervalTimer) {
            clearInterval(this.sweepIntervalTimer);
            this.sweepIntervalTimer = null;
            console.log('[ElasticLyricWorker] Worker stopped.');
        }
    }
    /**
     * Discover eligible tracks needing lyrics from DB and feed them to the elastic pool.
     * Automatically scales concurrency to match the discovered batch size.
     */
    static async runSweep() { return { scanned: 0, queued: 0, activeWorkers: 0 }; }
    /**
     * Returns real-time metrics of the elastic worker pool.
     */
    static getMetrics() {
        return {
            activeWorkers: this.activeWorkers,
            queueDepth: this.queue.length,
            currentConcurrency: this.activeWorkers,
            peakConcurrency: this.peakConcurrency,
            maxAllowedConcurrency: this.MAX_ALLOWED_CONCURRENCY,
            inFlightCount: this.inFlightJobs.size,
            totalProcessed: this.totalProcessed,
            totalSucceeded: this.totalSucceeded,
            totalAdjusted: this.totalAdjusted
        };
    }
}
exports.ElasticLyricWorker = ElasticLyricWorker;
// Backward-compatible alias for existing imports
exports.LyricEnrichmentWorker = ElasticLyricWorker;

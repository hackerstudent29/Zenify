// AI romanization is retired. Provider transliterations and browser rule-based transliteration are used instead.
export interface RomanizationJobData {trackId:string;force?:boolean}
export async function runRomanizationTask(_data:RomanizationJobData) {}
export async function enqueueRomanization(_data:RomanizationJobData):Promise<void> {}
export async function runRomanizationSweep(){return {scanned:0,enqueued:0};}

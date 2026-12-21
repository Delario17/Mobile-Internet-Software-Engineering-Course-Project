export interface DecodePcmResult {
  sampleRateHz: number;
  channelCount: number;
  frameCount: number;
  byteLength: number;
}

export interface RenderWavAtom {
  kind: 'AUDIO' | 'SILENCE';
  pcmPath?: string;
  inputSampleRateHz?: number;
  sourceStartFrame?: number;
  sourceEndFrame?: number;
  outputFrameCount: number;
  gainDb: number;
  fadeInFrames: number;
  fadeOutFrames: number;
}

export interface RenderWavRequest {
  outputPath: string;
  sampleRateHz: number;
  channelCount: number;
  atoms: Array<RenderWavAtom>;
}

export interface RenderWavResult {
  frameCount: number;
  byteLength: number;
}

export function decodeToPcm(inputPath: string, outputPath: string,
  sampleRateHz: number, channelCount: number): Promise<DecodePcmResult>;

export function renderWav(request: RenderWavRequest): Promise<RenderWavResult>;

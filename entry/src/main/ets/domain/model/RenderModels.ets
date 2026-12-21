import { AssetId, FrameRange, ProjectId, RevisionId, SegmentId } from './CoreTypes';

export type RenderMode = 'PREVIEW' | 'EXPORT';
export type RenderAtomKind = 'AUDIO' | 'SILENCE';

export interface OutputAudioFormat {
  sampleRateHz: number;
  channelCount: number;
  sampleFormat: string;
}

export interface RenderAtom {
  atomId: string;
  kind: RenderAtomKind;
  assetId?: AssetId;
  assetFrameRange?: FrameRange;
  ownerSegmentId?: SegmentId;
  outputStartFrame: number;
  outputFrameCount: number;
  gainDb: number;
  fadeInFrames: number;
  fadeOutFrames: number;
}

export interface RenderManifest {
  projectId: ProjectId;
  editRevisionId: RevisionId;
  sourceContentHash: string;
  compilerVersion: number;
  dspProfileVersion: number;
  sampleRateHz: number;
  channelCount: number;
  sampleFormat: string;
  atoms: Array<RenderAtom>;
  totalOutputFrames: number;
  manifestHash: string;
}

export interface OutputSegmentRange {
  segmentId: SegmentId;
  startFrame: number;
  endFrame: number;
}

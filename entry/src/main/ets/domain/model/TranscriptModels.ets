import { ArtifactId, SegmentId, SourceRangeAnchor } from './CoreTypes';

export type TimestampCapability = 'WORD' | 'PHRASE' | 'NONE';
export type SegmentBoundaryOrigin = 'ASR' | 'USER' | 'MANUAL' | 'INSERTED';

export interface WordToken {
  tokenId: string;
  text: string;
  sourceRange: SourceRangeAnchor;
}

export interface RecognitionArtifact {
  artifactId: ArtifactId;
  provider: string;
  modelId: string;
  modelVersion: string;
  modelPackageHash?: string;
  locale: string;
  sourceContentHash: string;
  timestampCapability: TimestampCapability;
  tokens: Array<WordToken>;
  fullText: string;
  rawResultRelativePath: string;
  createdAtMs: number;
}

export interface TranscriptSegment {
  segmentId: SegmentId;
  order: number;
  tokenIds: Array<string>;
  displayText: string;
  sourceRange: SourceRangeAnchor;
  boundaryOrigin: SegmentBoundaryOrigin;
  textRevision: number;
  textUndoStack?: Array<string>;
  rangeRevision: number;
}

export interface SegmentationProfile {
  version: string;
  pauseThresholdUs: number;
  minimumSegmentDurationUs: number;
  maximumSegmentDurationUs: number;
}

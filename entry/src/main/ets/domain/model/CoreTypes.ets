export type ProjectId = string;
export type AssetId = string;
export type ArtifactId = string;
export type SegmentId = string;
export type TakeId = string;
export type RevisionId = string;
export type OperationId = string;

export interface TimeRangeUs {
  startUs: number;
  endUs: number;
}

export interface FrameRange {
  startFrame: number;
  endFrame: number;
}

export interface SourceBoundaryAnchor {
  timeUs: number;
  nativeFrame: number;
}

export interface SourceRangeAnchor {
  start: SourceBoundaryAnchor;
  end: SourceBoundaryAnchor;
}

export interface CancellationToken {
  readonly cancelled: boolean;
  throwIfCancelled(): void;
}

export interface OperationProgress {
  operationId: OperationId;
  stage: string;
  completedUnits: number;
  totalUnits?: number;
  messageKey: string;
}

export interface IdFactory {
  nextId(): string;
}

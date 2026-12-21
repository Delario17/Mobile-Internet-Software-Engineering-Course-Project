import { AppError, AppResult } from '../../common';
import {
  CancellationToken,
  FrameRange,
  OperationId,
  OperationProgress,
  ProjectId,
  RevisionId
} from '../../domain/model/CoreTypes';
import { AudioAsset } from '../../domain/model/ProjectModels';
import { ProjectEditRevision } from '../../domain/model/EditModels';
import { OutputAudioFormat, RenderManifest } from '../../domain/model/RenderModels';
import { StagingReservation } from './PersistencePorts';

export type CapturePurpose = 'SOURCE' | 'REPLACEMENT';

export interface CaptureRequest {
  operationId: OperationId;
  projectId: ProjectId;
  purpose: CapturePurpose;
  staging: StagingReservation;
  sampleRateHz: number;
  channelCount: number;
}

export interface CaptureSession {
  sessionId: string;
  operationId: OperationId;
  startedAtMs: number;
}

export interface CapturedDraft {
  operationId: OperationId;
  sessionId: string;
  stagedRelativePath: string;
  validFrameCount: number;
  decodable: boolean;
  interrupted: boolean;
}

export interface AudioCapturePort {
  prepare(request: CaptureRequest): Promise<AppResult<CaptureSession>>;
  pause(sessionId: string): Promise<AppResult<void>>;
  resume(sessionId: string): Promise<AppResult<void>>;
  flush(sessionId: string): Promise<AppResult<number>>;
  stop(sessionId: string): Promise<AppResult<CapturedDraft>>;
  cancel(sessionId: string): Promise<AppResult<void>>;
}

export interface ImportAudioRequest {
  operationId: OperationId;
  projectId: ProjectId;
  staging: StagingReservation;
}

export interface ImportedAudioDraft {
  operationId: OperationId;
  stagedRelativePath: string;
  originalDisplayName?: string;
  byteLength: number;
}

export interface AudioImportPort {
  selectAndCopy(request: ImportAudioRequest): Promise<AppResult<ImportedAudioDraft>>;
}

export interface AudioProbeResult {
  durationUs: number;
  nativeFrameCount: number;
  sampleRateHz: number;
  channelCount: number;
  codec: string;
  container: string;
  byteLength: number;
  hasAudioTrack: boolean;
  decodable: boolean;
}

export interface AudioProbePort {
  probe(projectId: ProjectId,
    privateRelativePath: string): Promise<AppResult<AudioProbeResult>>;
}

export interface PcmInputDescriptor {
  projectId: ProjectId;
  assetId: string;
  privateRelativePath: string;
  sourceContentHash: string;
  sampleRateHz: number;
  channelCount: number;
  sampleFormat: string;
}

export interface SourceRangePreviewRequest {
  kind: 'SOURCE_RANGE';
  projectId: ProjectId;
  assetId: string;
  range: FrameRange;
}

export interface OutputPreviewRequest {
  kind: 'OUTPUT';
  revisionId: RevisionId;
  segmentId?: string;
  includePrevious?: boolean;
  includeNext?: boolean;
}

export interface AuditionPreviewRequest {
  kind: 'AUDITION';
  revisionId: RevisionId;
  segmentId: string;
  candidateKind: 'SOURCE' | 'TAKE';
  takeId?: string;
  includePrevious: boolean;
  includeNext: boolean;
}

export type PreviewRequest = SourceRangePreviewRequest | OutputPreviewRequest |
  AuditionPreviewRequest;

export interface PlaybackSession {
  sessionId: string;
  revisionId?: RevisionId;
  currentPositionFrame(): number;
  play(): Promise<AppResult<void>>;
  pause(): Promise<AppResult<void>>;
  seek(positionFrame: number): Promise<AppResult<void>>;
  stop(): Promise<AppResult<void>>;
  onProgress(observer: (positionFrame: number) => void): void;
  onEnded(observer: () => void): void;
  onError(observer: (error: AppError) => void): void;
}

export interface PreviewPort {
  open(request: PreviewRequest,
    manifest?: RenderManifest): Promise<AppResult<PlaybackSession>>;
}

export interface RenderExportRequest {
  operationId: OperationId;
  projectId: ProjectId;
  manifest: RenderManifest;
  format: OutputAudioFormat;
  staging: StagingReservation;
}

export interface RenderedAudio {
  stagedRelativePath: string;
  outputFrameCount: number;
  outputContentHash: string;
  byteLength: number;
}

export interface AudioRenderPort {
  export(request: RenderExportRequest,
    observer: (progress: OperationProgress) => void,
    cancellation: CancellationToken): Promise<AppResult<RenderedAudio>>;
}

export interface RenderManifestCompilerPort {
  compile(projectId: ProjectId, revision: ProjectEditRevision,
    mode: 'PREVIEW' | 'EXPORT',
    format?: OutputAudioFormat): Promise<AppResult<RenderManifest>>;
}

export interface PublishAudioRequest {
  operationId: OperationId;
  projectId: ProjectId;
  stagedRelativePath: string;
  suggestedFileName: string;
  extension: string;
}

export interface PublishedAudio {
  targetUri: string;
}

export interface AudioExportPublicationPort {
  publish(request: PublishAudioRequest): Promise<AppResult<PublishedAudio>>;
}

export interface AssetCatalogPort {
  getAsset(projectId: ProjectId, assetId: string): Promise<AppResult<AudioAsset>>;
  saveAsset(projectId: ProjectId, asset: AudioAsset): Promise<AppResult<AudioAsset>>;
}

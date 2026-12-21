import { AppResult } from '../../common';
import {
  CancellationToken,
  FrameRange,
  OperationId,
  ProjectId,
  RevisionId,
  SegmentId,
  SourceRangeAnchor,
  TakeId
} from '../../domain/model/CoreTypes';
import { AudioAsset, AudioProject, ProjectInputMode } from '../../domain/model/ProjectModels';
import {
  CommitReceipt,
  ProjectEditRevision,
  ReplacementTake
} from '../../domain/model/EditModels';
import { TranscriptSegment } from '../../domain/model/TranscriptModels';
import { OutputAudioFormat } from '../../domain/model/RenderModels';
import { PlaybackSession, PreviewRequest } from '../port/MediaPorts';
import { ExportRecord, OperationCheckpoint } from '../port/PersistencePorts';
import { ProjectSummary } from '../port/PersistencePorts';

export interface UseCase<I, O> {
  execute(input: I, cancellation?: CancellationToken): Promise<AppResult<O>>;
}

export interface CreateProjectInput {
  name: string;
  localizedDefaultName: string;
  inputMode: ProjectInputMode;
  outline?: string;
  glossary: Array<string>;
}

export interface CreateProjectOutput {
  project: AudioProject;
}

export interface ListProjectsInput {
}

export interface ListProjectsOutput {
  projects: Array<ProjectSummary>;
}

export interface ImportSourceAudioInput {
  projectId: ProjectId;
  expectedHeadRevisionId?: RevisionId;
}

export interface ImportSourceAudioOutput {
  project: AudioProject;
  sourceAsset: AudioAsset;
  revision: ProjectEditRevision;
}

export interface RecognizeSourceInput {
  projectId: ProjectId;
  expectedHeadRevisionId: RevisionId;
  sourceAssetId: string;
  locale: 'zh-CN';
  glossary: Array<string>;
  onProgress?: (stage: string, completedUnits: number, totalUnits?: number) => void;
}

export interface RecognizeSourceOutput {
  operationId: OperationId;
  committedRevisionId: RevisionId;
  segmentCount: number;
  receipt: CommitReceipt;
}

export interface UpdateTextCommand {
  kind: 'UPDATE_TEXT';
  segmentId: SegmentId;
  displayText: string;
}

export interface UndoTextCommand {
  kind: 'UNDO_TEXT';
  segmentId: SegmentId;
}

export type TranscriptEditCommand = UpdateTextCommand | UndoTextCommand;

export interface EditTranscriptInput {
  operationId: OperationId;
  projectId: ProjectId;
  expectedHeadRevisionId: RevisionId;
  command: TranscriptEditCommand;
}

export interface RevisionMutationOutput {
  revision: ProjectEditRevision;
  receipt: CommitReceipt;
}

export interface CreateManualSegmentInput {
  operationId: OperationId;
  projectId: ProjectId;
  expectedHeadRevisionId: RevisionId;
  sourceRange: SourceRangeAnchor;
  displayText: string;
}

export interface RecordReplacementTakeInput {
  projectId: ProjectId;
  expectedHeadRevisionId: RevisionId;
  targetSegmentId: SegmentId;
  expectedRangeRevision: number;
  sampleRateHz: number;
  channelCount: number;
}

export interface StopReplacementTakeOutput {
  take: ReplacementTake;
  rawAsset: AudioAsset;
  revision: ProjectEditRevision;
  receipt: CommitReceipt;
}

export type InsertSegmentPlacement = 'BEFORE' | 'AFTER';

export interface RecordInsertedSegmentInput {
  projectId: ProjectId;
  expectedHeadRevisionId: RevisionId;
  anchorSegmentId: SegmentId;
  expectedRangeRevision: number;
  placement: InsertSegmentPlacement;
  sampleRateHz: number;
  channelCount: number;
}

export interface StopInsertedSegmentOutput {
  segment: TranscriptSegment;
  take: ReplacementTake;
  rawAsset: AudioAsset;
  revision: ProjectEditRevision;
  receipt: CommitReceipt;
}

export interface SelectTakeInput {
  operationId: OperationId;
  projectId: ProjectId;
  expectedHeadRevisionId: RevisionId;
  segmentId: SegmentId;
  selectionKind: 'SOURCE' | 'TAKE';
  takeId?: TakeId;
}

export interface DeleteReplacementTakeInput {
  operationId: OperationId;
  projectId: ProjectId;
  expectedHeadRevisionId: RevisionId;
  takeId: TakeId;
}

export interface DeleteSegmentInput {
  operationId: OperationId;
  projectId: ProjectId;
  expectedHeadRevisionId: RevisionId;
  segmentId: SegmentId;
}

export interface SetSentenceGapInput {
  operationId: OperationId;
  projectId: ProjectId;
  expectedHeadRevisionId: RevisionId;
  leftSegmentId: SegmentId;
  rightSegmentId: SegmentId;
  tenths: number;
}

export interface PreviewTimelineInput {
  projectId: ProjectId;
  request: PreviewRequest;
}

export interface PreviewTimelineOutput {
  session: PlaybackSession;
}

export interface GetTimelineProjectionInput {
  projectId: ProjectId;
  revision: ProjectEditRevision;
}

export interface TimelineSegmentProjection {
  segmentId: SegmentId;
  startUs: number;
  endUs: number;
  durationUs: number;
}

export interface GetTimelineProjectionOutput {
  sampleRateHz: number;
  totalDurationUs: number;
  segments: Array<TimelineSegmentProjection>;
}

export interface ExportTimelineInput {
  projectId: ProjectId;
  revisionId: RevisionId;
  format: OutputAudioFormat;
  suggestedFileName: string;
  extension: string;
  onProgress: (completedUnits: number, totalUnits?: number) => void;
}

export interface ExportTimelineOutput {
  record: ExportRecord;
}

export interface RecoverProjectInput {
  projectId: ProjectId;
}

export interface RecoveryIssue {
  code: string;
  recoverable: boolean;
  relatedOperationId?: OperationId;
}

export interface RecoverProjectOutput {
  project: AudioProject;
  sourceAsset?: AudioAsset;
  revision?: ProjectEditRevision;
  checkpoints: Array<OperationCheckpoint>;
  issues: Array<RecoveryIssue>;
}

export interface CaptureSourceAudioInput {
  projectId: ProjectId;
  expectedHeadRevisionId?: RevisionId;
  sampleRateHz: number;
  channelCount: number;
}

export interface StartCaptureOutput {
  operationId: OperationId;
  sessionId: string;
}

export interface StopCaptureInput {
  projectId: ProjectId;
  operationId: OperationId;
  sessionId: string;
  expectedHeadRevisionId?: RevisionId;
}

export interface CaptureSessionInput {
  projectId: ProjectId;
  operationId: OperationId;
  sessionId: string;
}

export interface StopCaptureOutput {
  project: AudioProject;
  sourceAsset: AudioAsset;
  revision: ProjectEditRevision;
}

export interface ContextPreviewRange {
  previous?: FrameRange;
  current: FrameRange;
  next?: FrameRange;
}

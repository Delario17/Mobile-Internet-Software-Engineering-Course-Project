import {
  AssetId,
  FrameRange,
  OperationId,
  ProjectId,
  RevisionId,
  SegmentId,
  SourceRangeAnchor,
  TakeId
} from './CoreTypes';
import { TranscriptSegment } from './TranscriptModels';

export type ReplacementTakeState = 'RECORDING_DRAFT' | 'READY' |
  'QUALITY_WARNING' | 'UNAVAILABLE';
export type SegmentSelectionKind = 'SOURCE' | 'TAKE';
export type TransitionMode = 'PRESERVE_SOURCE' | 'FIXED_SILENCE';

export interface ReplacementTake {
  takeId: TakeId;
  targetSegmentId: SegmentId;
  targetRangeRevision: number;
  rawAssetId: AssetId;
  contentRange: FrameRange;
  state: ReplacementTakeState;
  speechLevelDb?: number;
  peakDbfs?: number;
  qualityCodes: Array<string>;
  createdAtMs: number;
}

export interface SegmentEditDecision {
  segmentId: SegmentId;
  targetRangeRevision: number;
  selectionKind: SegmentSelectionKind;
  selectedTakeId?: TakeId;
  gainDb: number;
  fadeInUs: number;
  fadeOutUs: number;
}

export interface TransitionDecision {
  transitionId: string;
  leftSegmentId?: SegmentId;
  rightSegmentId?: SegmentId;
  leftRangeRevision?: number;
  rightRangeRevision?: number;
  sourceGapRange: SourceRangeAnchor;
  mode: TransitionMode;
  fixedSilenceUs: number;
}

export interface DspProfile {
  version: number;
  defaultFadeInUs: number;
  defaultFadeOutUs: number;
  maxFadeRatio: number;
  loudnessAlgorithmVersion: number;
  minimumGainDb: number;
  maximumGainDb: number;
}

export interface ProjectEditRevision {
  schemaVersion: number;
  revisionId: RevisionId;
  parentRevisionId?: RevisionId;
  sequence: number;
  projectId: ProjectId;
  sourceAssetId: AssetId;
  recognitionArtifactId?: string;
  recognitionArtifactHash?: string;
  segments: Array<TranscriptSegment>;
  takes: Array<ReplacementTake>;
  segmentDecisions: Array<SegmentEditDecision>;
  transitionDecisions: Array<TransitionDecision>;
  dspProfileVersion: number;
  dspProfileSnapshot: DspProfile;
  createdAtMs: number;
  stateHash: string;
}

export type CommandKind = 'CREATE_PROJECT' | 'ACQUIRE_SOURCE' | 'IMPORT_SOURCE' |
  'RECORD_SOURCE' | 'RECOGNIZE_SOURCE' | 'UPDATE_SEGMENT_TEXT' | 'UNDO_SEGMENT_TEXT' |
  'CREATE_MANUAL_SEGMENT' | 'SELECT_TAKE' | 'RECORD_REPLACEMENT_TAKE' |
  'ADD_REPLACEMENT_TAKE' | 'DELETE_REPLACEMENT_TAKE' | 'DELETE_SEGMENT' |
  'INSERT_RECORDED_SEGMENT' | 'SET_SENTENCE_GAP' | 'EXPORT_TIMELINE' | 'RECOVER_PROJECT';

export interface CommitReceipt {
  operationId: OperationId;
  commandKind: CommandKind;
  projectId: ProjectId;
  beforeRevisionId?: RevisionId;
  committedRevisionId: RevisionId;
  affectedIds: Array<string>;
  committedAtMs: number;
}


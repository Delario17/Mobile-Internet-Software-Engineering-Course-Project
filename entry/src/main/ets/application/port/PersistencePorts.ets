import { AppResult } from '../../common';
import {
  AssetId,
  OperationId,
  ProjectId,
  RevisionId
} from '../../domain/model/CoreTypes';
import { AudioAsset, AudioProject } from '../../domain/model/ProjectModels';
import { CommitReceipt, ProjectEditRevision } from '../../domain/model/EditModels';

export interface ProjectSummary {
  projectId: ProjectId;
  name: string;
  phase: string;
  updatedAtMs: number;
  sourceAssetId?: AssetId;
  headRevisionId?: RevisionId;
}

export interface ProjectRepository {
  create(project: AudioProject): Promise<AppResult<AudioProject>>;
  get(projectId: ProjectId): Promise<AppResult<AudioProject>>;
  list(): Promise<AppResult<Array<ProjectSummary>>>;
  save(project: AudioProject): Promise<AppResult<AudioProject>>;
  delete(projectId: ProjectId): Promise<AppResult<void>>;
}

export interface RevisionCommitRequest {
  projectId: ProjectId;
  expectedHeadRevisionId?: RevisionId;
  candidate: ProjectEditRevision;
  receipt: CommitReceipt;
}

export interface RevisionCommitResult {
  revision: ProjectEditRevision;
  receipt: CommitReceipt;
}

export interface RevisionStore {
  readHead(projectId: ProjectId): Promise<AppResult<ProjectEditRevision>>;
  readRevision(projectId: ProjectId,
    revisionId: RevisionId): Promise<AppResult<ProjectEditRevision>>;
  listRevisionIds(projectId: ProjectId): Promise<AppResult<Array<RevisionId>>>;
  commit(request: RevisionCommitRequest): Promise<AppResult<RevisionCommitResult>>;
  readReceipt(projectId: ProjectId,
    operationId: OperationId): Promise<AppResult<CommitReceipt>>;
}

export type CheckpointOperation = 'ACQUIRE_SOURCE' | 'RECOGNIZE' |
  'RECORD_TAKE' | 'RENDER' | 'EXPORT';
export type CheckpointPhase = 'STARTED' | 'RUNNING' | 'CANCELLING' |
  'STAGED' | 'COMMITTED' | 'FAILED';

export interface OperationCheckpoint {
  operationId: OperationId;
  projectId: ProjectId;
  operation: CheckpointOperation;
  phase: CheckpointPhase;
  startedRevisionId?: RevisionId;
  expectedHeadRevisionId?: RevisionId;
  sourceContentHash?: string;
  stagedAssetRelativePath?: string;
  processedFrame?: number;
  updatedAtMs: number;
  checkpointHash: string;
}

export interface OperationCheckpointStore {
  save(checkpoint: OperationCheckpoint): Promise<AppResult<OperationCheckpoint>>;
  get(projectId: ProjectId,
    operationId: OperationId): Promise<AppResult<OperationCheckpoint>>;
  listRecoverable(projectId?: ProjectId): Promise<AppResult<Array<OperationCheckpoint>>>;
  markPhase(projectId: ProjectId, operationId: OperationId,
    phase: CheckpointPhase, updatedAtMs: number): Promise<AppResult<OperationCheckpoint>>;
  delete(projectId: ProjectId, operationId: OperationId): Promise<AppResult<void>>;
}

export interface StagingReservation {
  projectId: ProjectId;
  operationId: OperationId;
  privateRelativePath: string;
}

export interface SealAssetRequest {
  projectId: ProjectId;
  operationId: OperationId;
  asset: AudioAsset;
  stagedRelativePath: string;
}

export interface ProjectFileStore {
  initializeProject(projectId: ProjectId): Promise<AppResult<void>>;
  reserveStaging(projectId: ProjectId, operationId: OperationId,
    suffix: string): Promise<AppResult<StagingReservation>>;
  sealAsset(request: SealAssetRequest): Promise<AppResult<AudioAsset>>;
  assetExists(projectId: ProjectId, asset: AudioAsset): Promise<AppResult<boolean>>;
  writePrivateText(projectId: ProjectId, privateRelativePath: string,
    content: string): Promise<AppResult<void>>;
  readPrivateText(projectId: ProjectId,
    privateRelativePath: string): Promise<AppResult<string>>;
  moveToTrash(projectId: ProjectId,
    privateRelativePath: string): Promise<AppResult<void>>;
  deleteProjectTree(projectId: ProjectId): Promise<AppResult<void>>;
}

export interface ExportRecord {
  exportId: string;
  operationId: OperationId;
  projectId: ProjectId;
  revisionId: RevisionId;
  manifestHash: string;
  status: 'STAGED' | 'PUBLISHED' | 'FAILED' | 'CANCELLED';
  targetUri?: string;
  stagedRelativePath?: string;
  outputContentHash?: string;
  failureCode?: string;
  createdAtMs: number;
  completedAtMs?: number;
}

export interface ExportRecordStore {
  append(record: ExportRecord): Promise<AppResult<ExportRecord>>;
  findByOperation(projectId: ProjectId,
    operationId: OperationId): Promise<AppResult<ExportRecord>>;
  list(projectId: ProjectId): Promise<AppResult<Array<ExportRecord>>>;
}

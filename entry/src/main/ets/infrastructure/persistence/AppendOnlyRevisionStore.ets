import { AppResult, ResultFactory } from '../../common';
import { OperationId, ProjectId, RevisionId } from '../../domain/model/CoreTypes';
import { CommitReceipt, ProjectEditRevision } from '../../domain/model/EditModels';
import { applicationFailure } from '../../application/ApplicationError';
import {
  RevisionCommitRequest,
  RevisionCommitResult,
  RevisionStore
} from '../../application/port/PersistencePorts';
import { JsonCodec, PrivateFileSystem, ProjectPathResolver } from './PersistenceSupport';

export interface RevisionCommitGuard {
  validate(projectId: ProjectId,
    revision: ProjectEditRevision): Promise<AppResult<void>>;
}

export class AppendOnlyRevisionStore implements RevisionStore {
  private readonly activeCommits: Set<string> = new Set<string>();
  private readonly fs: PrivateFileSystem;
  private readonly paths: ProjectPathResolver;
  private readonly revisionCodec: JsonCodec<ProjectEditRevision>;
  private readonly receiptCodec: JsonCodec<CommitReceipt>;
  private readonly guard: RevisionCommitGuard;

  constructor(fs: PrivateFileSystem, paths: ProjectPathResolver,
    revisionCodec: JsonCodec<ProjectEditRevision>,
    receiptCodec: JsonCodec<CommitReceipt>, guard: RevisionCommitGuard) {
    this.fs = fs;
    this.paths = paths;
    this.revisionCodec = revisionCodec;
    this.receiptCodec = receiptCodec;
    this.guard = guard;
  }

  async readHead(projectId: ProjectId): Promise<AppResult<ProjectEditRevision>> {
    const head = this.fs.readText(this.paths.projectRoot(projectId) + '/HEAD');
    if (!head.ok) {
      return ResultFactory.failure<ProjectEditRevision>(head.error);
    }
    return this.readRevision(projectId, head.value.trim());
  }

  async readRevision(projectId: ProjectId,
    revisionId: RevisionId): Promise<AppResult<ProjectEditRevision>> {
    const text = this.fs.readText(this.revisionPath(projectId, revisionId));
    if (!text.ok) {
      return ResultFactory.failure<ProjectEditRevision>(text.error);
    }
    return this.revisionCodec.decode(text.value);
  }

  async listRevisionIds(projectId: ProjectId): Promise<AppResult<Array<RevisionId>>> {
    const listed = this.fs.list(this.paths.projectRoot(projectId) + '/revisions');
    if (!listed.ok) {
      return ResultFactory.failure<Array<RevisionId>>(listed.error);
    }
    const ids: Array<RevisionId> = [];
    for (let index: number = 0; index < listed.value.length; index++) {
      const name: string = listed.value[index];
      if (name.startsWith('revision-') && name.endsWith('.json')) {
        ids.push(name.substring(9, name.length - 5));
      }
    }
    return ResultFactory.success<Array<RevisionId>>(ids);
  }

  async commit(request: RevisionCommitRequest): Promise<AppResult<RevisionCommitResult>> {
    if (this.activeCommits.has(request.projectId)) {
      return applicationFailure<RevisionCommitResult>('REVISION_CONFLICT',
        'commitRevision', 'error_revision_conflict', true, 'RETRY',
        request.receipt.operationId);
    }
    this.activeCommits.add(request.projectId);
    try {
      const currentHeadPath: string = this.paths.projectRoot(request.projectId) + '/HEAD';
      const actualHeadResult = this.readHeadId(currentHeadPath);
      if (!actualHeadResult.ok) {
        return ResultFactory.failure<RevisionCommitResult>(actualHeadResult.error);
      }
      const actualHead: string | undefined = actualHeadResult.value;
      if (actualHead !== request.expectedHeadRevisionId) {
        return applicationFailure<RevisionCommitResult>('REVISION_CONFLICT',
          'commitRevision', 'error_revision_conflict', true, 'RETRY',
          request.receipt.operationId);
      }
      const valid = await this.guard.validate(request.projectId, request.candidate);
      if (!valid.ok) {
        return ResultFactory.failure<RevisionCommitResult>(valid.error);
      }
      const encoded = this.revisionCodec.encode(request.candidate);
      if (!encoded.ok) {
        return ResultFactory.failure<RevisionCommitResult>(encoded.error);
      }
      const written = this.fs.writeTextAtomically(this.revisionPath(request.projectId,
        request.candidate.revisionId), encoded.value);
      if (!written.ok) {
        return ResultFactory.failure<RevisionCommitResult>(written.error);
      }
      const recheckedResult = this.readHeadId(currentHeadPath);
      if (!recheckedResult.ok) {
        return ResultFactory.failure<RevisionCommitResult>(recheckedResult.error);
      }
      const rechecked: string | undefined = recheckedResult.value;
      if (rechecked !== request.expectedHeadRevisionId) {
        return applicationFailure<RevisionCommitResult>('REVISION_CONFLICT',
          'commitRevision', 'error_revision_conflict', true, 'RETRY',
          request.receipt.operationId);
      }
      const headWritten = this.fs.writeTextAtomically(currentHeadPath,
        request.candidate.revisionId);
      if (!headWritten.ok) {
        return ResultFactory.failure<RevisionCommitResult>(headWritten.error);
      }
      const receiptEncoded = this.receiptCodec.encode(request.receipt);
      if (!receiptEncoded.ok) {
        return ResultFactory.failure<RevisionCommitResult>(receiptEncoded.error);
      }
      const receiptWritten = this.fs.writeTextAtomically(this.receiptPath(request.projectId,
        request.receipt.operationId), receiptEncoded.value);
      if (!receiptWritten.ok) {
        return ResultFactory.failure<RevisionCommitResult>(receiptWritten.error);
      }
      return ResultFactory.success<RevisionCommitResult>({
        revision: request.candidate,
        receipt: request.receipt
      });
    } finally {
      this.activeCommits.delete(request.projectId);
    }
  }

  async readReceipt(projectId: ProjectId,
    operationId: OperationId): Promise<AppResult<CommitReceipt>> {
    const text = this.fs.readText(this.receiptPath(projectId, operationId));
    if (!text.ok) {
      return ResultFactory.failure<CommitReceipt>(text.error);
    }
    return this.receiptCodec.decode(text.value);
  }

  private revisionPath(projectId: ProjectId, revisionId: RevisionId): string {
    return this.paths.projectRoot(projectId) + '/revisions/revision-' + revisionId + '.json';
  }

  private receiptPath(projectId: ProjectId, operationId: OperationId): string {
    return this.paths.projectRoot(projectId) + '/receipts/' + operationId + '.json';
  }

  private readHeadId(path: string): AppResult<string | undefined> {
    if (!this.fs.exists(path)) {
      return ResultFactory.success<string | undefined>(undefined);
    }
    const head = this.fs.readText(path);
    if (!head.ok) {
      return ResultFactory.failure<string | undefined>(head.error);
    }
    return ResultFactory.success<string | undefined>(head.value.trim());
  }
}

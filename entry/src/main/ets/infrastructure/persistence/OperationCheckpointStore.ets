import { AppResult, ResultFactory } from '../../common';
import { OperationId, ProjectId } from '../../domain/model/CoreTypes';
import {
  CheckpointPhase,
  OperationCheckpoint,
  OperationCheckpointStore as OperationCheckpointStorePort
} from '../../application/port/PersistencePorts';
import { ContentHashPort } from '../../application/port/RuntimePorts';
import { JsonCodec, PrivateFileSystem, ProjectPathResolver } from './PersistenceSupport';

export class FileOperationCheckpointStore implements OperationCheckpointStorePort {
  private readonly fs: PrivateFileSystem;
  private readonly paths: ProjectPathResolver;
  private readonly codec: JsonCodec<OperationCheckpoint>;
  private readonly hashes: ContentHashPort;

  constructor(fs: PrivateFileSystem, paths: ProjectPathResolver,
    codec: JsonCodec<OperationCheckpoint>, hashes: ContentHashPort) {
    this.fs = fs;
    this.paths = paths;
    this.codec = codec;
    this.hashes = hashes;
  }

  async save(checkpoint: OperationCheckpoint): Promise<AppResult<OperationCheckpoint>> {
    const hashInput: OperationCheckpoint = {
      operationId: checkpoint.operationId,
      projectId: checkpoint.projectId,
      operation: checkpoint.operation,
      phase: checkpoint.phase,
      startedRevisionId: checkpoint.startedRevisionId,
      expectedHeadRevisionId: checkpoint.expectedHeadRevisionId,
      sourceContentHash: checkpoint.sourceContentHash,
      stagedAssetRelativePath: checkpoint.stagedAssetRelativePath,
      processedFrame: checkpoint.processedFrame,
      updatedAtMs: checkpoint.updatedAtMs,
      checkpointHash: ''
    };
    const hashText = this.codec.encode(hashInput);
    if (!hashText.ok) {
      return ResultFactory.failure<OperationCheckpoint>(hashText.error);
    }
    const checksum = await this.hashes.hashText(hashText.value, 'hashOperationCheckpoint');
    if (!checksum.ok) {
      return ResultFactory.failure<OperationCheckpoint>(checksum.error);
    }
    const persisted: OperationCheckpoint = {
      operationId: checkpoint.operationId,
      projectId: checkpoint.projectId,
      operation: checkpoint.operation,
      phase: checkpoint.phase,
      startedRevisionId: checkpoint.startedRevisionId,
      expectedHeadRevisionId: checkpoint.expectedHeadRevisionId,
      sourceContentHash: checkpoint.sourceContentHash,
      stagedAssetRelativePath: checkpoint.stagedAssetRelativePath,
      processedFrame: checkpoint.processedFrame,
      updatedAtMs: checkpoint.updatedAtMs,
      checkpointHash: checksum.value
    };
    const encoded = this.codec.encode(persisted);
    if (!encoded.ok) {
      return ResultFactory.failure<OperationCheckpoint>(encoded.error);
    }
    const written = this.fs.writeTextAtomically(this.path(checkpoint.projectId,
      checkpoint.operationId), encoded.value);
    if (!written.ok) {
      return ResultFactory.failure<OperationCheckpoint>(written.error);
    }
    return ResultFactory.success<OperationCheckpoint>(persisted);
  }

  async get(projectId: ProjectId,
    operationId: OperationId): Promise<AppResult<OperationCheckpoint>> {
    const text = this.fs.readText(this.path(projectId, operationId));
    if (!text.ok) {
      return ResultFactory.failure<OperationCheckpoint>(text.error);
    }
    return this.codec.decode(text.value);
  }

  async listRecoverable(projectId?: ProjectId): Promise<AppResult<Array<OperationCheckpoint>>> {
    if (projectId === undefined) {
      return ResultFactory.success<Array<OperationCheckpoint>>([]);
    }
    const listed = this.fs.list(this.paths.projectRoot(projectId) + '/checkpoints');
    if (!listed.ok) {
      return ResultFactory.failure<Array<OperationCheckpoint>>(listed.error);
    }
    const checkpoints: Array<OperationCheckpoint> = [];
    for (let index: number = 0; index < listed.value.length; index++) {
      const name: string = listed.value[index];
      if (name.endsWith('.json')) {
        const loaded = await this.get(projectId, name.substring(0, name.length - 5));
        if (loaded.ok && loaded.value.phase !== 'COMMITTED' && loaded.value.phase !== 'FAILED') {
          checkpoints.push(loaded.value);
        }
      }
    }
    return ResultFactory.success<Array<OperationCheckpoint>>(checkpoints);
  }

  async markPhase(projectId: ProjectId, operationId: OperationId,
    phase: CheckpointPhase, updatedAtMs: number): Promise<AppResult<OperationCheckpoint>> {
    const current = await this.get(projectId, operationId);
    if (!current.ok) {
      return current;
    }
    const updated: OperationCheckpoint = {
      operationId: current.value.operationId,
      projectId: current.value.projectId,
      operation: current.value.operation,
      phase: phase,
      startedRevisionId: current.value.startedRevisionId,
      expectedHeadRevisionId: current.value.expectedHeadRevisionId,
      sourceContentHash: current.value.sourceContentHash,
      stagedAssetRelativePath: current.value.stagedAssetRelativePath,
      processedFrame: current.value.processedFrame,
      updatedAtMs: updatedAtMs,
      checkpointHash: current.value.checkpointHash
    };
    return this.save(updated);
  }

  async delete(projectId: ProjectId,
    operationId: OperationId): Promise<AppResult<void>> {
    return this.fs.deleteTree(this.path(projectId, operationId));
  }

  private path(projectId: ProjectId, operationId: OperationId): string {
    return this.paths.projectRoot(projectId) + '/checkpoints/' + operationId + '.json';
  }
}

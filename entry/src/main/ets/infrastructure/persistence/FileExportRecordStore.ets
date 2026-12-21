import { AppResult, ResultFactory } from '../../common';
import { OperationId, ProjectId } from '../../domain/model/CoreTypes';
import {
  ExportRecord,
  ExportRecordStore
} from '../../application/port/PersistencePorts';
import { JsonCodec, PrivateFileSystem, ProjectPathResolver } from './PersistenceSupport';

export class FileExportRecordStore implements ExportRecordStore {
  private readonly fs: PrivateFileSystem;
  private readonly paths: ProjectPathResolver;
  private readonly codec: JsonCodec<ExportRecord>;

  constructor(fs: PrivateFileSystem, paths: ProjectPathResolver,
    codec: JsonCodec<ExportRecord>) {
    this.fs = fs;
    this.paths = paths;
    this.codec = codec;
  }

  async append(record: ExportRecord): Promise<AppResult<ExportRecord>> {
    const encoded = this.codec.encode(record);
    if (!encoded.ok) {
      return ResultFactory.failure<ExportRecord>(encoded.error);
    }
    const path: string = this.path(record.projectId, record.operationId,
      record.status, record.completedAtMs === undefined ? record.createdAtMs : record.completedAtMs);
    const written = this.fs.writeTextAtomically(path, encoded.value);
    return written.ok ? ResultFactory.success<ExportRecord>(record) :
      ResultFactory.failure<ExportRecord>(written.error);
  }

  async findByOperation(projectId: ProjectId,
    operationId: OperationId): Promise<AppResult<ExportRecord>> {
    const all = await this.list(projectId);
    if (!all.ok) {
      return ResultFactory.failure<ExportRecord>(all.error);
    }
    for (let index: number = all.value.length - 1; index >= 0; index--) {
      if (all.value[index].operationId === operationId) {
        return ResultFactory.success<ExportRecord>(all.value[index]);
      }
    }
    return ResultFactory.failure<ExportRecord>({
      code: 'EXPORT_RECORD_NOT_FOUND', operation: 'findExportRecord',
      userMessageKey: 'error_export_record_not_found', recoverable: true,
      recommendedAction: 'RETRY'
    });
  }

  async list(projectId: ProjectId): Promise<AppResult<Array<ExportRecord>>> {
    const directory: string = this.paths.projectRoot(projectId) + '/exports';
    const names = this.fs.list(directory);
    if (!names.ok) {
      return ResultFactory.failure<Array<ExportRecord>>(names.error);
    }
    const records: Array<ExportRecord> = [];
    for (let index: number = 0; index < names.value.length; index++) {
      if (!names.value[index].endsWith('.json')) {
        continue;
      }
      const text = this.fs.readText(directory + '/' + names.value[index]);
      if (text.ok) {
        const decoded = this.codec.decode(text.value);
        if (decoded.ok) {
          records.push(decoded.value);
        }
      }
    }
    records.sort((left: ExportRecord, right: ExportRecord): number =>
      left.createdAtMs - right.createdAtMs);
    return ResultFactory.success<Array<ExportRecord>>(records);
  }

  private path(projectId: ProjectId, operationId: OperationId,
    status: string, timestamp: number): string {
    return this.paths.projectRoot(projectId) + '/exports/' + operationId + '-' +
      timestamp.toString() + '-' + status + '.json';
  }
}

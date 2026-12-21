import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { AppResult, ResultFactory } from '../../../common';
import { ProjectId } from '../../../domain/model/CoreTypes';
import { applicationFailure } from '../../../application/ApplicationError';
import { CopiedExternalAudio, ExternalFileTransferPort } from './ExternalFileTransferPort';
import { ProjectPathResolver } from '../../persistence/PersistenceSupport';

export class HarmonyUriFileTransferAdapter implements ExternalFileTransferPort {
  private readonly paths: ProjectPathResolver;

  constructor(paths: ProjectPathResolver) {
    this.paths = paths;
  }

  async copyExternalUriToPrivateFile(uri: string, projectId: ProjectId,
    destinationRelativePath: string): Promise<AppResult<CopiedExternalAudio>> {
    const destinationPath = this.paths.privatePath(projectId, destinationRelativePath);
    if (!destinationPath.ok) {
      return ResultFactory.failure<CopiedExternalAudio>(destinationPath.error);
    }
    let source: fileIo.File | undefined = undefined;
    let destination: fileIo.File | undefined = undefined;
    try {
      source = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      destination = fileIo.openSync(destinationPath.value,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      fileIo.copyFileSync(source.fd, destination.fd);
      fileIo.fsyncSync(destination.fd);
      const stat = fileIo.statSync(destinationPath.value);
      return ResultFactory.success<CopiedExternalAudio>({ byteLength: stat.size });
    } catch (reason) {
      return this.failure<CopiedExternalAudio>('copyImportedAudio', 'RESELECT', reason);
    } finally {
      if (source !== undefined) {
        fileIo.closeSync(source);
      }
      if (destination !== undefined) {
        fileIo.closeSync(destination);
      }
    }
  }

  async copyPrivateFileToExternalUri(projectId: ProjectId,
    sourceRelativePath: string, targetUri: string): Promise<AppResult<void>> {
    const sourcePath = this.paths.privatePath(projectId, sourceRelativePath);
    if (!sourcePath.ok) {
      return ResultFactory.failure<void>(sourcePath.error);
    }
    let source: fileIo.File | undefined = undefined;
    let destination: fileIo.File | undefined = undefined;
    try {
      source = fileIo.openSync(sourcePath.value, fileIo.OpenMode.READ_ONLY);
      destination = fileIo.openSync(targetUri,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      fileIo.copyFileSync(source.fd, destination.fd);
      fileIo.fsyncSync(destination.fd);
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      return this.failure<void>('publishExportedAudio', 'RETRY', reason);
    } finally {
      if (source !== undefined) {
        fileIo.closeSync(source);
      }
      if (destination !== undefined) {
        fileIo.closeSync(destination);
      }
    }
  }

  private failure<T>(operation: string, action: 'RESELECT' | 'RETRY',
    reason: Object): AppResult<T> {
    const error = reason as BusinessError;
    return applicationFailure<T>('EXTERNAL_FILE_COPY_FAILED', operation,
      'error_external_file_copy_failed', true, action, undefined,
      error.code.toString());
  }
}

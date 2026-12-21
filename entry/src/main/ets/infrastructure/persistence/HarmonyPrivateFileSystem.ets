import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppResult, ResultFactory } from '../../common';
import { applicationFailure } from '../../application/ApplicationError';
import { PrivateFileSystem } from './PersistenceSupport';

export class HarmonyPrivateFileSystem implements PrivateFileSystem {
  ensureDirectory(path: string): AppResult<void> {
    try {
      if (!fileIo.accessSync(path)) {
        fileIo.mkdirSync(path, true);
      }
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      return this.failure<void>('ensureDirectory', reason);
    }
  }

  exists(path: string): boolean {
    try {
      return fileIo.accessSync(path);
    } catch (reason) {
      return false;
    }
  }

  readText(path: string): AppResult<string> {
    try {
      const stat = fileIo.statSync(path);
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const buffer = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, buffer);
      fileIo.closeSync(file);
      const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
      return ResultFactory.success<string>(decoder.decodeToString(new Uint8Array(buffer)));
    } catch (reason) {
      return this.failure<string>('readPrivateText', reason);
    }
  }

  writeTextAtomically(path: string, content: string): AppResult<void> {
    const temporary: string = path + '.tmp';
    try {
      const file = fileIo.openSync(temporary, fileIo.OpenMode.CREATE |
        fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, content);
      fileIo.fsyncSync(file.fd);
      fileIo.closeSync(file);
      fileIo.renameSync(temporary, path);
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      return this.failure<void>('writePrivateText', reason);
    }
  }

  list(path: string): AppResult<Array<string>> {
    try {
      if (!this.exists(path)) {
        return ResultFactory.success<Array<string>>([]);
      }
      return ResultFactory.success<Array<string>>(fileIo.listFileSync(path));
    } catch (reason) {
      return this.failure<Array<string>>('listPrivateDirectory', reason);
    }
  }

  move(sourcePath: string, destinationPath: string): AppResult<void> {
    try {
      fileIo.renameSync(sourcePath, destinationPath);
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      return this.failure<void>('movePrivateFile', reason);
    }
  }

  deleteTree(path: string): AppResult<void> {
    try {
      if (this.exists(path)) {
        const stat = fileIo.statSync(path);
        if (stat.isDirectory()) {
          const children: Array<string> = fileIo.listFileSync(path);
          for (let index: number = 0; index < children.length; index++) {
            const deleted = this.deleteTree(path + '/' + children[index]);
            if (!deleted.ok) {
              return deleted;
            }
          }
          fileIo.rmdirSync(path);
        } else {
          fileIo.unlinkSync(path);
        }
      }
      return ResultFactory.success<void>(undefined);
    } catch (reason) {
      return this.failure<void>('deletePrivateTree', reason);
    }
  }

  private failure<T>(operation: string, reason: Object): AppResult<T> {
    const error = reason as BusinessError;
    return applicationFailure<T>('PERSISTENCE_IO_FAILED', operation,
      'error_persistence_io_failed', true, 'RETRY', undefined,
      error.code.toString());
  }
}

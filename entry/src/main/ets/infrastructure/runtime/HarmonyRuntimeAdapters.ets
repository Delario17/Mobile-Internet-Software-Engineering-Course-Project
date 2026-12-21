import { BusinessError } from '@kit.BasicServicesKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppResult, ResultFactory } from '../../common';
import { applicationFailure } from '../../application/ApplicationError';
import { ContentHashPort, IdGeneratorPort } from '../../application/port/RuntimePorts';
import { ProjectPathResolver } from '../persistence/PersistenceSupport';

export class HarmonyUuidGenerator implements IdGeneratorPort {
  nextProjectId(): string { return this.next('project'); }
  nextAssetId(): string { return this.next('asset'); }
  nextArtifactId(): string { return this.next('artifact'); }
  nextOperationId(): string { return this.next('operation'); }
  nextRevisionId(): string { return this.next('revision'); }
  nextTakeId(): string { return this.next('take'); }
  nextExportId(): string { return this.next('export'); }

  private next(prefix: string): string {
    return prefix + '-' + util.generateRandomUUID(true);
  }
}

export class HarmonySha256HashAdapter implements ContentHashPort {
  private readonly paths: ProjectPathResolver;

  constructor(paths: ProjectPathResolver) {
    this.paths = paths;
  }

  async hashText(content: string, operation: string): Promise<AppResult<string>> {
    try {
      const bytes: Uint8Array = new util.TextEncoder().encodeInto(content);
      return ResultFactory.success<string>(await this.digest(bytes));
    } catch (reason) {
      return this.failure<string>(operation, reason);
    }
  }

  async hashPrivateFile(projectId: string, privateRelativePath: string,
    operation: string): Promise<AppResult<string>> {
    const resolved = this.paths.privatePath(projectId, privateRelativePath);
    if (!resolved.ok) {
      return ResultFactory.failure<string>(resolved.error);
    }
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(resolved.value, fileIo.OpenMode.READ_ONLY);
      const md = cryptoFramework.createMd('SHA256');
      const buffer: ArrayBuffer = new ArrayBuffer(64 * 1024);
      while (true) {
        const count: number = fileIo.readSync(file.fd, buffer);
        if (count <= 0) {
          break;
        }
        await md.update({ data: new Uint8Array(buffer, 0, count) });
      }
      const output = await md.digest();
      return ResultFactory.success<string>(this.toHex(output.data));
    } catch (reason) {
      return this.failure<string>(operation, reason);
    } finally {
      if (file !== undefined) {
        fileIo.closeSync(file);
      }
    }
  }

  private async digest(bytes: Uint8Array): Promise<string> {
    const md = cryptoFramework.createMd('SHA256');
    await md.update({ data: bytes });
    const output = await md.digest();
    return this.toHex(output.data);
  }

  private toHex(bytes: Uint8Array): string {
    let value: string = '';
    for (let index: number = 0; index < bytes.length; index++) {
      value += bytes[index].toString(16).padStart(2, '0');
    }
    return value;
  }

  private failure<T>(operation: string, reason: Object): AppResult<T> {
    const error = reason as BusinessError;
    return applicationFailure<T>('CONTENT_HASH_FAILED', operation,
      'error_content_hash_failed', true, 'RETRY', undefined,
      error.code.toString());
  }
}

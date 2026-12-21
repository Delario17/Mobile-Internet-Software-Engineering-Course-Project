import { AppResult, ResultFactory } from '../../common';
import { applicationFailure } from '../../application/ApplicationError';

export interface PrivateFileSystem {
  ensureDirectory(path: string): AppResult<void>;
  exists(path: string): boolean;
  readText(path: string): AppResult<string>;
  writeTextAtomically(path: string, content: string): AppResult<void>;
  list(path: string): AppResult<Array<string>>;
  move(sourcePath: string, destinationPath: string): AppResult<void>;
  deleteTree(path: string): AppResult<void>;
}

export interface JsonCodec<T> {
  encode(value: T): AppResult<string>;
  decode(text: string): AppResult<T>;
}

export class ArkJsonCodec<T> implements JsonCodec<T> {
  private readonly subject: string;

  constructor(subject: string) {
    this.subject = subject;
  }

  encode(value: T): AppResult<string> {
    try {
      return ResultFactory.success<string>(JSON.stringify(value));
    } catch (reason) {
      return applicationFailure<string>('PERSISTENCE_SERIALIZE_FAILED',
        'encode' + this.subject, 'error_persistence_serialize_failed', false, 'NONE');
    }
  }

  decode(text: string): AppResult<T> {
    try {
      const value: T = JSON.parse(text) as T;
      return ResultFactory.success<T>(value);
    } catch (reason) {
      return applicationFailure<T>('PERSISTENCE_DATA_CORRUPTED',
        'decode' + this.subject, 'error_persistence_data_corrupted', true, 'RETRY');
    }
  }
}

export class ProjectPathResolver {
  private readonly filesRoot: string;

  constructor(filesRoot: string) {
    this.filesRoot = filesRoot;
  }

  projectsRoot(): string {
    return this.filesRoot + '/projects';
  }

  projectRoot(projectId: string): string {
    return this.projectsRoot() + '/' + this.safeId(projectId);
  }

  privatePath(projectId: string, relativePath: string): AppResult<string> {
    if (!this.isSafeRelativePath(relativePath)) {
      return applicationFailure<string>('PRIVATE_PATH_INVALID', 'resolvePrivatePath',
        'error_private_path_invalid', false, 'NONE');
    }
    return ResultFactory.success<string>(this.projectRoot(projectId) + '/' + relativePath);
  }

  private safeId(identifier: string): string {
    if (!/^[A-Za-z0-9_-]+$/.test(identifier)) {
      throw new Error('Unsafe identifier');
    }
    return identifier;
  }

  private isSafeRelativePath(path: string): boolean {
    return path.length > 0 && !path.startsWith('/') &&
      path.indexOf('..') < 0 && path.indexOf('\\') < 0 && path.indexOf('://') < 0;
  }
}

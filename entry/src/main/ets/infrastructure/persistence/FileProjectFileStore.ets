import { AppResult, ResultFactory } from '../../common';
import { AudioAsset } from '../../domain/model/ProjectModels';
import {
  ProjectFileStore,
  SealAssetRequest,
  StagingReservation
} from '../../application/port/PersistencePorts';
import { PrivateFileSystem, ProjectPathResolver } from './PersistenceSupport';

export class FileProjectFileStore implements ProjectFileStore {
  private readonly fs: PrivateFileSystem;
  private readonly paths: ProjectPathResolver;

  constructor(fs: PrivateFileSystem, paths: ProjectPathResolver) {
    this.fs = fs;
    this.paths = paths;
  }

  async initializeProject(projectId: string): Promise<AppResult<void>> {
    const directories: Array<string> = [this.paths.projectsRoot(),
      this.paths.projectRoot(projectId), this.paths.projectRoot(projectId) + '/source',
      this.paths.projectRoot(projectId) + '/transcript',
      this.paths.projectRoot(projectId) + '/takes',
      this.paths.projectRoot(projectId) + '/asset-catalog',
      this.paths.projectRoot(projectId) + '/revisions',
      this.paths.projectRoot(projectId) + '/receipts',
      this.paths.projectRoot(projectId) + '/checkpoints',
      this.paths.projectRoot(projectId) + '/staging',
      this.paths.projectRoot(projectId) + '/trash',
      this.paths.projectRoot(projectId) + '/cache',
      this.paths.projectRoot(projectId) + '/exports'];
    for (let index: number = 0; index < directories.length; index++) {
      const created = this.fs.ensureDirectory(directories[index]);
      if (!created.ok) {
        return created;
      }
    }
    return ResultFactory.success<void>(undefined);
  }

  async reserveStaging(projectId: string, operationId: string,
    suffix: string): Promise<AppResult<StagingReservation>> {
    return ResultFactory.success<StagingReservation>({
      projectId: projectId,
      operationId: operationId,
      privateRelativePath: 'staging/' + operationId + suffix
    });
  }

  async sealAsset(request: SealAssetRequest): Promise<AppResult<AudioAsset>> {
    const source = this.paths.privatePath(request.projectId, request.stagedRelativePath);
    if (!source.ok) {
      return ResultFactory.failure<AudioAsset>(source.error);
    }
    const destination = this.paths.privatePath(request.projectId,
      request.asset.privateRelativePath);
    if (!destination.ok) {
      return ResultFactory.failure<AudioAsset>(destination.error);
    }
    const moved = this.fs.move(source.value, destination.value);
    if (!moved.ok) {
      return ResultFactory.failure<AudioAsset>(moved.error);
    }
    return ResultFactory.success<AudioAsset>(request.asset);
  }

  async assetExists(projectId: string, asset: AudioAsset): Promise<AppResult<boolean>> {
    const path = this.paths.privatePath(projectId, asset.privateRelativePath);
    return path.ok ? ResultFactory.success<boolean>(this.fs.exists(path.value)) :
      ResultFactory.failure<boolean>(path.error);
  }

  async writePrivateText(projectId: string, privateRelativePath: string,
    content: string): Promise<AppResult<void>> {
    const path = this.paths.privatePath(projectId, privateRelativePath);
    return path.ok ? this.fs.writeTextAtomically(path.value, content) :
      ResultFactory.failure<void>(path.error);
  }

  async readPrivateText(projectId: string,
    privateRelativePath: string): Promise<AppResult<string>> {
    const path = this.paths.privatePath(projectId, privateRelativePath);
    return path.ok ? this.fs.readText(path.value) : ResultFactory.failure<string>(path.error);
  }

  async moveToTrash(projectId: string,
    privateRelativePath: string): Promise<AppResult<void>> {
    const source = this.paths.privatePath(projectId, privateRelativePath);
    if (!source.ok) {
      return ResultFactory.failure<void>(source.error);
    }
    const leaf: string = privateRelativePath.replace(/\//g, '_');
    const destination = this.paths.privatePath(projectId, 'trash/' + leaf);
    return destination.ok ? this.fs.move(source.value, destination.value) :
      ResultFactory.failure<void>(destination.error);
  }

  async deleteProjectTree(projectId: string): Promise<AppResult<void>> {
    return this.fs.deleteTree(this.paths.projectRoot(projectId));
  }
}

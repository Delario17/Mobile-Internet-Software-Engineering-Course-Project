import { AppResult, ResultFactory } from '../../common';
import { ProjectId } from '../../domain/model/CoreTypes';
import { AudioProject } from '../../domain/model/ProjectModels';
import { applicationFailure } from '../../application/ApplicationError';
import { ProjectRepository, ProjectSummary } from '../../application/port/PersistencePorts';
import { JsonCodec, PrivateFileSystem, ProjectPathResolver } from './PersistenceSupport';

export class FileProjectRepository implements ProjectRepository {
  private readonly fs: PrivateFileSystem;
  private readonly paths: ProjectPathResolver;
  private readonly codec: JsonCodec<AudioProject>;

  constructor(fs: PrivateFileSystem, paths: ProjectPathResolver,
    codec: JsonCodec<AudioProject>) {
    this.fs = fs;
    this.paths = paths;
    this.codec = codec;
  }

  async create(project: AudioProject): Promise<AppResult<AudioProject>> {
    const initialized = this.initializeLayout(project.projectId);
    if (!initialized.ok) {
      return ResultFactory.failure<AudioProject>(initialized.error);
    }
    if (this.fs.exists(this.projectFile(project.projectId))) {
      return applicationFailure<AudioProject>('PROJECT_ALREADY_EXISTS', 'createProject',
        'error_project_already_exists', false, 'NONE');
    }
    return this.write(project);
  }

  async get(projectId: ProjectId): Promise<AppResult<AudioProject>> {
    const text = this.fs.readText(this.projectFile(projectId));
    if (!text.ok) {
      return ResultFactory.failure<AudioProject>(text.error);
    }
    return this.codec.decode(text.value);
  }

  async list(): Promise<AppResult<Array<ProjectSummary>>> {
    const entries = this.fs.list(this.paths.projectsRoot());
    if (!entries.ok) {
      return ResultFactory.failure<Array<ProjectSummary>>(entries.error);
    }
    const projects: Array<ProjectSummary> = [];
    for (let index: number = 0; index < entries.value.length; index++) {
      const loaded = await this.get(entries.value[index]);
      if (loaded.ok) {
        projects.push({
          projectId: loaded.value.projectId,
          name: loaded.value.name,
          phase: loaded.value.phase,
          updatedAtMs: loaded.value.updatedAtMs,
          sourceAssetId: loaded.value.sourceAssetId,
          headRevisionId: loaded.value.headRevisionId
        });
      }
    }
    projects.sort((left: ProjectSummary, right: ProjectSummary): number =>
      right.updatedAtMs - left.updatedAtMs);
    return ResultFactory.success<Array<ProjectSummary>>(projects);
  }

  async save(project: AudioProject): Promise<AppResult<AudioProject>> {
    if (!this.fs.exists(this.projectFile(project.projectId))) {
      return applicationFailure<AudioProject>('PROJECT_NOT_FOUND', 'saveProject',
        'error_project_not_found', true, 'RETURN_TO_EDITOR');
    }
    return this.write(project);
  }

  async delete(projectId: ProjectId): Promise<AppResult<void>> {
    return this.fs.deleteTree(this.paths.projectRoot(projectId));
  }

  private write(project: AudioProject): AppResult<AudioProject> {
    const encoded = this.codec.encode(project);
    if (!encoded.ok) {
      return ResultFactory.failure<AudioProject>(encoded.error);
    }
    const written = this.fs.writeTextAtomically(this.projectFile(project.projectId),
      encoded.value);
    if (!written.ok) {
      return ResultFactory.failure<AudioProject>(written.error);
    }
    return ResultFactory.success<AudioProject>(project);
  }

  private initializeLayout(projectId: ProjectId): AppResult<void> {
    const directories: Array<string> = [
      this.paths.projectsRoot(), this.paths.projectRoot(projectId),
      this.paths.projectRoot(projectId) + '/source',
      this.paths.projectRoot(projectId) + '/transcript',
      this.paths.projectRoot(projectId) + '/takes',
      this.paths.projectRoot(projectId) + '/asset-catalog',
      this.paths.projectRoot(projectId) + '/revisions',
      this.paths.projectRoot(projectId) + '/receipts',
      this.paths.projectRoot(projectId) + '/checkpoints',
      this.paths.projectRoot(projectId) + '/staging',
      this.paths.projectRoot(projectId) + '/trash',
      this.paths.projectRoot(projectId) + '/cache',
      this.paths.projectRoot(projectId) + '/exports'
    ];
    for (let index: number = 0; index < directories.length; index++) {
      const created = this.fs.ensureDirectory(directories[index]);
      if (!created.ok) {
        return created;
      }
    }
    return ResultFactory.success<void>(undefined);
  }

  private projectFile(projectId: ProjectId): string {
    return this.paths.projectRoot(projectId) + '/project.json';
  }
}

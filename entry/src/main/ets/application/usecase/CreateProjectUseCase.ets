import { AppResult, ResultFactory } from '../../common';
import { AudioProject } from '../../domain/model/ProjectModels';
import {
  CreateProjectInput,
  CreateProjectOutput,
  UseCase
} from '../dto/UseCaseContracts';
import { ProjectFileStore, ProjectRepository } from '../port/PersistencePorts';
import { ClockPort, IdGeneratorPort } from '../port/RuntimePorts';
import { applicationFailure } from '../ApplicationError';

const PROJECT_SCHEMA_VERSION: number = 1;

export class CreateProjectUseCase implements UseCase<CreateProjectInput, CreateProjectOutput> {
  private readonly projects: ProjectRepository;
  private readonly files: ProjectFileStore;
  private readonly ids: IdGeneratorPort;
  private readonly clock: ClockPort;

  constructor(projects: ProjectRepository, files: ProjectFileStore,
    ids: IdGeneratorPort, clock: ClockPort) {
    this.projects = projects;
    this.files = files;
    this.ids = ids;
    this.clock = clock;
  }

  async execute(input: CreateProjectInput): Promise<AppResult<CreateProjectOutput>> {
    const operation: string = 'createProject';
    const name: string = input.name.trim().length > 0 ?
      input.name.trim() : input.localizedDefaultName.trim();
    if (name.length === 0) {
      return applicationFailure<CreateProjectOutput>('PROJECT_NAME_REQUIRED', operation,
        'error_project_name_required', true, 'RETURN_TO_EDITOR');
    }

    const projectId: string = this.ids.nextProjectId();
    const initialized = await this.files.initializeProject(projectId);
    if (!initialized.ok) {
      return ResultFactory.failure<CreateProjectOutput>(initialized.error);
    }

    const glossary: Array<string> = [];
    for (let index: number = 0; index < input.glossary.length; index++) {
      const term: string = input.glossary[index].trim();
      if (term.length > 0 && glossary.indexOf(term) < 0) {
        glossary.push(term);
      }
    }
    const nowMs: number = this.clock.nowMs();
    const project: AudioProject = {
      projectId: projectId,
      name: name,
      inputMode: input.inputMode,
      outline: input.outline?.trim(),
      glossary: glossary,
      phase: 'NEW',
      schemaVersion: PROJECT_SCHEMA_VERSION,
      createdAtMs: nowMs,
      updatedAtMs: nowMs
    };
    const created = await this.projects.create(project);
    if (!created.ok) {
      await this.files.deleteProjectTree(projectId);
      return ResultFactory.failure<CreateProjectOutput>(created.error);
    }
    return ResultFactory.success<CreateProjectOutput>({ project: created.value });
  }
}

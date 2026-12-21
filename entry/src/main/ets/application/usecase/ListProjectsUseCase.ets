import { AppResult, ResultFactory } from '../../common';
import {
  ListProjectsInput,
  ListProjectsOutput,
  UseCase
} from '../dto/UseCaseContracts';
import { ProjectRepository } from '../port/PersistencePorts';

export class ListProjectsUseCase implements UseCase<ListProjectsInput, ListProjectsOutput> {
  private readonly projects: ProjectRepository;

  constructor(projects: ProjectRepository) {
    this.projects = projects;
  }

  async execute(input: ListProjectsInput): Promise<AppResult<ListProjectsOutput>> {
    const listed = await this.projects.list();
    if (!listed.ok) {
      return ResultFactory.failure<ListProjectsOutput>(listed.error);
    }
    return ResultFactory.success<ListProjectsOutput>({ projects: listed.value });
  }
}

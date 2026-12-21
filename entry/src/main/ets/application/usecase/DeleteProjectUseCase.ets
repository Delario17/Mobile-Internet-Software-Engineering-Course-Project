import { AppResult, ResultFactory } from '../../common';
import { ProjectRepository } from '../port/PersistencePorts';

export interface DeleteProjectInput {
  projectId: string;
}

export interface DeleteProjectOutput {
  projectId: string;
}

export class DeleteProjectUseCase {
  private readonly projects: ProjectRepository;

  constructor(projects: ProjectRepository) {
    this.projects = projects;
  }

  async execute(input: DeleteProjectInput): Promise<AppResult<DeleteProjectOutput>> {
    const deleted = await this.projects.delete(input.projectId);
    if (!deleted.ok) {
      return ResultFactory.failure<DeleteProjectOutput>(deleted.error);
    }
    return ResultFactory.success<DeleteProjectOutput>({ projectId: input.projectId });
  }
}

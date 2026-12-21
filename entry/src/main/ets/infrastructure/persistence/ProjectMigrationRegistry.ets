import { AppResult, ResultFactory } from '../../common';
import { applicationFailure } from '../../application/ApplicationError';

export interface ProjectMigration {
  fromVersion: number;
  toVersion: number;
  migrate(serializedProject: string): AppResult<string>;
}

export class ProjectMigrationRegistry {
  private readonly migrations: Array<ProjectMigration> = [];

  register(migration: ProjectMigration): void {
    this.migrations.push(migration);
  }

  migrate(serializedProject: string, fromVersion: number,
    targetVersion: number): AppResult<string> {
    let currentVersion: number = fromVersion;
    let current: string = serializedProject;
    while (currentVersion < targetVersion) {
      let selected: ProjectMigration | undefined = undefined;
      for (let index: number = 0; index < this.migrations.length; index++) {
        if (this.migrations[index].fromVersion === currentVersion) {
          selected = this.migrations[index];
          break;
        }
      }
      if (selected === undefined) {
        return applicationFailure<string>('PROJECT_MIGRATION_MISSING',
          'migrateProject', 'error_project_migration_missing', false, 'NONE');
      }
      const migrated = selected.migrate(current);
      if (!migrated.ok) {
        return migrated;
      }
      current = migrated.value;
      currentVersion = selected.toVersion;
    }
    return ResultFactory.success<string>(current);
  }
}

import { AppResult } from '../../common';
import { OperationId } from '../../domain/model/CoreTypes';

export interface ClockPort {
  nowMs(): number;
}

export interface IdGeneratorPort {
  nextProjectId(): string;
  nextAssetId(): string;
  nextArtifactId(): string;
  nextOperationId(): OperationId;
  nextRevisionId(): string;
  nextTakeId(): string;
  nextExportId(): string;
}

export interface ContentHashPort {
  hashText(content: string, operation: string): Promise<AppResult<string>>;
  hashPrivateFile(projectId: string, privateRelativePath: string,
    operation: string): Promise<AppResult<string>>;
}

export type MicrophonePermissionState = 'GRANTED' | 'DENIED' | 'PERMANENTLY_DENIED';

export interface MicrophonePermissionPort {
  request(): Promise<AppResult<MicrophonePermissionState>>;
}

export class SystemClock implements ClockPort {
  nowMs(): number {
    return Date.now();
  }
}

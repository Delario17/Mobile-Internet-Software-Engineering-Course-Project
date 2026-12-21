import { AppResult } from '../../../common';
import { ProjectId } from '../../../domain/model/CoreTypes';

export interface CopiedExternalAudio {
  byteLength: number;
  originalDisplayName?: string;
}

export interface ExternalFileTransferPort {
  copyExternalUriToPrivateFile(uri: string, projectId: ProjectId,
    destinationRelativePath: string): Promise<AppResult<CopiedExternalAudio>>;
  copyPrivateFileToExternalUri(projectId: ProjectId, sourceRelativePath: string,
    targetUri: string): Promise<AppResult<void>>;
}

import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { AppResult, ResultFactory } from '../../../common';
import { applicationFailure } from '../../../application/ApplicationError';
import {
  AudioImportPort,
  ImportedAudioDraft,
  ImportAudioRequest
} from '../../../application/port/MediaPorts';
import { ExternalFileTransferPort } from './ExternalFileTransferPort';

export class HarmonyAudioPickerAdapter implements AudioImportPort {
  private readonly context: common.UIAbilityContext;
  private readonly transfer: ExternalFileTransferPort;

  constructor(context: common.UIAbilityContext, transfer: ExternalFileTransferPort) {
    this.context = context;
    this.transfer = transfer;
  }

  async selectAndCopy(request: ImportAudioRequest): Promise<AppResult<ImportedAudioDraft>> {
    const selected = await this.selectOne(request.operationId);
    if (!selected.ok) {
      return ResultFactory.failure<ImportedAudioDraft>(selected.error);
    }
    const copied = await this.transfer.copyExternalUriToPrivateFile(selected.value,
      request.projectId, request.staging.privateRelativePath);
    if (!copied.ok) {
      return ResultFactory.failure<ImportedAudioDraft>(copied.error);
    }
    return ResultFactory.success<ImportedAudioDraft>({
      operationId: request.operationId,
      stagedRelativePath: request.staging.privateRelativePath,
      originalDisplayName: copied.value.originalDisplayName,
      byteLength: copied.value.byteLength
    });
  }

  private selectOne(operationId: string): Promise<AppResult<string>> {
    return new Promise<AppResult<string>>((resolve): void => {
      try {
        const options = new picker.AudioSelectOptions();
        options.maxSelectNumber = 1;
        const audioPicker = new picker.AudioViewPicker(this.context);
        audioPicker.select(options, (error: BusinessError,
          uris: Array<string>): void => {
          if (error) {
            resolve(applicationFailure<string>('AUDIO_PICKER_FAILED',
              'selectAudio', 'error_audio_picker_failed', true, 'RESELECT',
              operationId, error.code.toString()));
            return;
          }
          if (uris.length !== 1 || uris[0].length === 0) {
            resolve(applicationFailure<string>('OPERATION_CANCELLED',
              'selectAudio', 'error_operation_cancelled', true, 'RESELECT',
              operationId));
            return;
          }
          resolve(ResultFactory.success<string>(uris[0]));
        });
      } catch (reason) {
        const error = reason as BusinessError;
        resolve(applicationFailure<string>('AUDIO_PICKER_FAILED',
          'selectAudio', 'error_audio_picker_failed', true, 'RESELECT',
          operationId, error.code.toString()));
      }
    });
  }
}

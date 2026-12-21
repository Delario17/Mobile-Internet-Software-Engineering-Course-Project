import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { AppResult, ResultFactory } from '../../../common';
import { applicationFailure } from '../../../application/ApplicationError';
import {
  AudioExportPublicationPort,
  PublishedAudio,
  PublishAudioRequest
} from '../../../application/port/MediaPorts';
import { ExternalFileTransferPort } from './ExternalFileTransferPort';

export class HarmonyDocumentExportAdapter implements AudioExportPublicationPort {
  private readonly context: common.UIAbilityContext;
  private readonly transfer: ExternalFileTransferPort;

  constructor(context: common.UIAbilityContext, transfer: ExternalFileTransferPort) {
    this.context = context;
    this.transfer = transfer;
  }

  async publish(request: PublishAudioRequest): Promise<AppResult<PublishedAudio>> {
    const uri = await this.chooseTarget(request);
    if (!uri.ok) {
      return ResultFactory.failure<PublishedAudio>(uri.error);
    }
    const copied = await this.transfer.copyPrivateFileToExternalUri(request.projectId,
      request.stagedRelativePath, uri.value);
    if (!copied.ok) {
      return ResultFactory.failure<PublishedAudio>(copied.error);
    }
    return ResultFactory.success<PublishedAudio>({ targetUri: uri.value });
  }

  private async chooseTarget(request: PublishAudioRequest): Promise<AppResult<string>> {
    try {
      const options = new picker.DocumentSaveOptions();
      options.newFileNames = [request.suggestedFileName + '.' + request.extension];
      options.fileSuffixChoices = [request.extension];
      const documentPicker = new picker.DocumentViewPicker(this.context);
      const uris: Array<string> = await documentPicker.save(options);
      if (uris.length !== 1 || uris[0].length === 0) {
        return applicationFailure<string>('OPERATION_CANCELLED',
          'chooseExportTarget', 'error_operation_cancelled', true, 'RETRY',
          request.operationId);
      }
      return ResultFactory.success<string>(uris[0]);
    } catch (reason) {
      const error = reason as BusinessError;
      return applicationFailure<string>('EXPORT_PUBLISH_FAILED',
        'chooseExportTarget', 'error_export_publish_failed', true, 'RETRY',
        request.operationId, error.code.toString());
    }
  }
}

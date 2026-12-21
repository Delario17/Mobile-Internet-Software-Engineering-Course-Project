import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppResult, ResultFactory } from '../../../common';
import { applicationFailure } from '../../../application/ApplicationError';
import {
  MicrophonePermissionPort,
  MicrophonePermissionState
} from '../../../application/port/RuntimePorts';

export class HarmonyPermissionAdapter implements MicrophonePermissionPort {
  private readonly context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  async request(): Promise<AppResult<MicrophonePermissionState>> {
    try {
      const manager = abilityAccessCtrl.createAtManager();
      const result = await manager.requestPermissionsFromUser(this.context,
        ['ohos.permission.MICROPHONE']);
      if (result.authResults.length === 1 &&
        result.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
        return ResultFactory.success<MicrophonePermissionState>('GRANTED');
      }
      return ResultFactory.success<MicrophonePermissionState>('DENIED');
    } catch (reason) {
      const error = reason as BusinessError;
      return applicationFailure<MicrophonePermissionState>('MICROPHONE_PERMISSION_DENIED',
        'requestMicrophonePermission', 'error_microphone_permission_denied', true,
        'OPEN_SETTINGS', undefined, error.code.toString());
    }
  }
}

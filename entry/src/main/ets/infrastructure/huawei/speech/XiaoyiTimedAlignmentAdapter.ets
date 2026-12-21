import { AppResult } from '../../../common';
import { CancellationToken } from '../../../domain/model/CoreTypes';
import { applicationFailure } from '../../../application/ApplicationError';
import {
  RecognitionObserver,
  RecognitionRequest,
  RecognitionResult,
  TimedAlignmentPort,
  TranscriptDraft
} from '../../../application/port/RecognitionPorts';

export class XiaoyiTimedAlignmentAdapter implements TimedAlignmentPort {
  async align(request: RecognitionRequest, transcript: TranscriptDraft,
    observer: RecognitionObserver,
    cancellation: CancellationToken): Promise<AppResult<RecognitionResult>> {
    // TODO(HUAWEI_API): 接入华为官方小艺端侧语音时间对齐能力。
    // 需要的能力：输入本地 PCM 或音频文件、普通话语言、可选专业词和全文转写，
    // 在设备端返回词级、短语级或可用于分句的起止时间戳与置信度或等价不确定性。
    // 预期输入：request.pcmInput、transcript.fullText、request.glossary、会话 ID。
    // 预期输出：有序 WordToken、原生音频范围、置信信息、模型标识、进度、取消和错误状态。
    // 运行约束：HarmonyOS SDK 6.0.0（API 20）、完全离线、最长 20 分钟输入。
    // 接入前确认：官方包名、方法签名、开放申请、权限、支持设备、模型获取与分发、
    // 输入格式、时间戳粒度、并发限制、生命周期、错误码、取消机制和应用市场许可。
    // 官方文档：确认公开可分发接口后在此填写链接。
    if (cancellation.cancelled) {
      return applicationFailure<RecognitionResult>('OPERATION_CANCELLED',
        'xiaoyiTimedAlignment', 'error_operation_cancelled', true, 'RETRY',
        request.operationId);
    }
    return applicationFailure<RecognitionResult>('TIMED_ALIGNMENT_NOT_AVAILABLE',
      'xiaoyiTimedAlignment', 'error_timed_alignment_not_available', true,
      'RETURN_TO_EDITOR', request.operationId);
  }
}

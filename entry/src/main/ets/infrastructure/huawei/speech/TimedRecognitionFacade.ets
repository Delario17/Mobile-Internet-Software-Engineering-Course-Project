import { AppResult, ResultFactory } from '../../../common';
import { CancellationToken } from '../../../domain/model/CoreTypes';
import { applicationFailure } from '../../../application/ApplicationError';
import {
  PlainTranscriptPort,
  RecognitionObserver,
  RecognitionRequest,
  RecognitionResult,
  SpeechRecognitionPort,
  TimedAlignmentPort
} from '../../../application/port/RecognitionPorts';

export class TimedRecognitionFacade implements SpeechRecognitionPort {
  private readonly transcript: PlainTranscriptPort;
  private readonly alignment: TimedAlignmentPort;

  constructor(transcript: PlainTranscriptPort, alignment: TimedAlignmentPort) {
    this.transcript = transcript;
    this.alignment = alignment;
  }

  async recognize(request: RecognitionRequest, observer: RecognitionObserver,
    cancellation: CancellationToken): Promise<AppResult<RecognitionResult>> {
    const draft = await this.transcript.transcribe(request, observer, cancellation);
    if (!draft.ok) {
      return ResultFactory.failure<RecognitionResult>(draft.error);
    }
    observer.onTranscriptDraft?.(draft.value);
    const aligned = await this.alignment.align(request, draft.value, observer, cancellation);
    if (!aligned.ok) {
      return ResultFactory.failure<RecognitionResult>(aligned.error);
    }
    if (aligned.value.timestampCapability === 'NONE' || aligned.value.tokens.length === 0) {
      return applicationFailure<RecognitionResult>('TIMED_ALIGNMENT_NOT_AVAILABLE',
        'timedRecognition', 'error_timed_alignment_not_available', true,
        'RETURN_TO_EDITOR', request.operationId);
    }
    if (aligned.value.fullText.trim().length === 0) {
      return applicationFailure<RecognitionResult>('NO_SPEECH_DETECTED',
        'timedRecognition', 'error_no_speech_detected', true,
        'RETURN_TO_EDITOR', request.operationId);
    }
    return aligned;
  }
}

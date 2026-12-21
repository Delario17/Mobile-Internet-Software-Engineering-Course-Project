import { speechRecognizer } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppResult, ResultFactory } from '../../../common';
import { applicationFailure } from '../../../application/ApplicationError';
import {
  PlainTranscriptPort,
  RecognitionObserver,
  RecognitionRequest,
  RecognitionResult,
  SpeechRecognitionPort,
  TranscriptDraft
} from '../../../application/port/RecognitionPorts';
import { CancellationToken, OperationProgress, SourceRangeAnchor } from '../../../domain/model/CoreTypes';
import { WordToken } from '../../../domain/model/TranscriptModels';
import {
  NativePcmNormalizer,
  NormalizedPcmAsset,
  PcmFrameChunk
} from '../audio/NativePcmNormalizer';

const SAMPLE_RATE: number = 16000;
const ANALYSIS_FRAMES: number = 320;
const WRITE_FRAMES: number = 320;
const WRITE_INTERVAL_MS: number = 20;
const MIN_SPEECH_WINDOWS: number = 15;
const SILENCE_WINDOWS: number = 20;
const PADDING_WINDOWS: number = 8;
const MAX_SEGMENT_FRAMES: number = 880000;
const START_TIMEOUT_MS: number = 10000;
const COMPLETION_TIMEOUT_MS: number = 30000;

interface EnergyWindow {
  startFrame: number;
  frameCount: number;
  amplitude: number;
}

interface PcmSegment {
  startFrame: number;
  endFrame: number;
}

interface SessionState {
  started: boolean;
  completed: boolean;
  finalTexts: Array<string>;
  latestText: string;
  errorCode?: number;
}

/** Offline API 20 recognition with phrase ranges derived from local PCM VAD. */
export class CoreSpeechTranscriptAdapter implements SpeechRecognitionPort,
  PlainTranscriptPort {
  private readonly normalizer: NativePcmNormalizer;

  constructor(normalizer: NativePcmNormalizer) {
    this.normalizer = normalizer;
  }

  async transcribe(request: RecognitionRequest, observer: RecognitionObserver,
    cancellation: CancellationToken): Promise<AppResult<TranscriptDraft>> {
    const recognized = await this.recognize(request, observer, cancellation);
    if (!recognized.ok) {
      return ResultFactory.failure<TranscriptDraft>(recognized.error);
    }
    return ResultFactory.success<TranscriptDraft>({
      provider: recognized.value.provider,
      modelId: recognized.value.modelId,
      modelVersion: recognized.value.modelVersion,
      fullText: recognized.value.fullText
    });
  }

  async recognize(request: RecognitionRequest, observer: RecognitionObserver,
    cancellation: CancellationToken): Promise<AppResult<RecognitionResult>> {
    if (cancellation.cancelled) {
      return this.cancelled<RecognitionResult>(request);
    }
    if (request.locale !== 'zh-CN') {
      return applicationFailure<RecognitionResult>('CORE_SPEECH_LOCALE_UNSUPPORTED',
        'coreSpeechRecognize', 'error_core_speech_locale_unsupported', false,
        'RETURN_TO_EDITOR', request.operationId);
    }
    observer.onProgress(this.progress(request, 'NORMALIZE_AUDIO', 0, 1,
      'recognition_normalizing_audio'));
    const normalized = await this.normalizer.normalize(request.projectId,
      request.sourceAsset, SAMPLE_RATE, 1);
    if (!normalized.ok) {
      return ResultFactory.failure<RecognitionResult>(normalized.error);
    }
    observer.onProgress(this.progress(request, 'NORMALIZE_AUDIO', 1, 1,
      'recognition_audio_normalized'));
    const segmented = this.detectSegments(normalized.value, request, observer,
      cancellation);
    if (!segmented.ok) {
      return ResultFactory.failure<RecognitionResult>(segmented.error);
    }
    if (segmented.value.length === 0) {
      return this.noSpeech<RecognitionResult>(request);
    }
    let engine: speechRecognizer.SpeechRecognitionEngine | undefined = undefined;
    let activeSessionId: string | undefined = undefined;
    try {
      engine = await speechRecognizer.createEngine(this.engineParams(request));
      const tokens: Array<WordToken> = [];
      for (let index: number = 0; index < segmented.value.length; index++) {
        if (cancellation.cancelled) {
          return this.cancelled<RecognitionResult>(request);
        }
        const segment: PcmSegment = segmented.value[index];
        activeSessionId = this.sessionId(request.operationId, index);
        const text = await this.recognizeSegment(engine, activeSessionId,
          normalized.value, segment, request, observer, cancellation, index,
          segmented.value.length);
        activeSessionId = undefined;
        if (!text.ok) {
          return ResultFactory.failure<RecognitionResult>(text.error);
        }
        const phrase: string = text.value.trim();
        if (phrase.length > 0) {
          tokens.push({
            tokenId: request.operationId + '-phrase-' + index.toString(),
            text: phrase,
            sourceRange: this.sourceRange(segment, normalized.value,
              request.sourceAsset.nativeFrameCount, request.sourceAsset.durationUs)
          });
        }
      }
      if (tokens.length === 0) {
        return this.noSpeech<RecognitionResult>(request);
      }
      const fullText: string = this.joinText(tokens);
      const result: RecognitionResult = {
        provider: 'Huawei Core Speech Kit',
        modelId: 'speechRecognizer-offline-zh-CN',
        modelVersion: 'system-managed',
        timestampCapability: 'PHRASE',
        tokens: tokens,
        fullText: fullText
      };
      observer.onTranscriptDraft?.({
        provider: result.provider,
        modelId: result.modelId,
        modelVersion: result.modelVersion,
        fullText: fullText
      });
      observer.onProgress(this.progress(request, 'RECOGNIZE', tokens.length,
        tokens.length, 'recognition_completed'));
      return ResultFactory.success<RecognitionResult>(result);
    } catch (reason) {
      if (engine !== undefined && activeSessionId !== undefined) {
        this.cancelSession(engine, activeSessionId);
      }
      return this.failure<RecognitionResult>(request, reason);
    } finally {
      if (engine !== undefined) {
        engine.shutdown();
      }
    }
  }

  private async recognizeSegment(engine: speechRecognizer.SpeechRecognitionEngine,
    sessionId: string, pcm: NormalizedPcmAsset, segment: PcmSegment,
    request: RecognitionRequest, observer: RecognitionObserver,
    cancellation: CancellationToken, segmentIndex: number,
    segmentCount: number): Promise<AppResult<string>> {
    const state: SessionState = {
      started: false,
      completed: false,
      finalTexts: [],
      latestText: ''
    };
    const listener: speechRecognizer.RecognitionListener = {
      onStart: (id: string, message: string): void => {
        if (id === sessionId) {
          state.started = true;
        }
      },
      onEvent: (id: string, code: number, message: string): void => {},
      onResult: (id: string, result: speechRecognizer.SpeechRecognitionResult): void => {
        if (id !== sessionId) {
          return;
        }
        const text: string = result.result.trim();
        if (text.length > 0) {
          state.latestText = text;
          if (result.isFinal && (state.finalTexts.length === 0 ||
            state.finalTexts[state.finalTexts.length - 1] !== text)) {
            state.finalTexts.push(text);
          }
        }
      },
      onComplete: (id: string, message: string): void => {
        if (id === sessionId) {
          state.completed = true;
        }
      },
      onError: (id: string, code: number, message: string): void => {
        if (id === sessionId) {
          state.errorCode = code;
          state.completed = true;
        }
      }
    };
    try {
      engine.setListener(listener);
      engine.startListening({
        sessionId: sessionId,
        audioInfo: {
          audioType: 'pcm', sampleRate: SAMPLE_RATE, soundChannel: 1, sampleBit: 16,
          extraParams: { 'online': 1 }
        },
        extraParams: { 'online': 1 }
      });
      const started = await this.waitForStart(state, engine, sessionId,
        cancellation, request);
      if (!started.ok) {
        return ResultFactory.failure<string>(started.error);
      }
      let cursor: number = segment.startFrame;
      while (cursor < segment.endFrame) {
        if (cancellation.cancelled) {
          this.cancelSession(engine, sessionId);
          return this.cancelled<string>(request);
        }
        if (state.errorCode !== undefined) {
          return this.sessionFailure<string>(request, state.errorCode);
        }
        const frameCount: number = Math.min(WRITE_FRAMES, segment.endFrame - cursor);
        const read = this.normalizer.readFrames(pcm, cursor, frameCount);
        if (!read.ok) {
          this.cancelSession(engine, sessionId);
          return ResultFactory.failure<string>(read.error);
        }
        engine.writeAudio(sessionId, this.writeBlock(read.value));
        cursor += read.value.frameCount;
        const segmentFrames: number = Math.max(1, segment.endFrame - segment.startFrame);
        const segmentProgress: number = Math.min(1000,
          Math.round((cursor - segment.startFrame) * 1000 / segmentFrames));
        observer.onProgress(this.progress(request, 'RECOGNIZE',
          segmentIndex * 1000 + segmentProgress, segmentCount * 1000,
          'recognition_processing_audio'));
        await this.delay(WRITE_INTERVAL_MS);
      }
      engine.finish(sessionId);
      const completed = await this.waitForCompletion(state, engine, sessionId,
        cancellation, request);
      if (!completed.ok) {
        return ResultFactory.failure<string>(completed.error);
      }
      if (state.errorCode !== undefined) {
        return this.sessionFailure<string>(request, state.errorCode);
      }
      return ResultFactory.success<string>(state.finalTexts.length > 0 ?
        state.finalTexts.join('') : state.latestText);
    } catch (reason) {
      this.cancelSession(engine, sessionId);
      return this.failure<string>(request, reason);
    }
  }

  private detectSegments(pcm: NormalizedPcmAsset, request: RecognitionRequest,
    observer: RecognitionObserver,
    cancellation: CancellationToken): AppResult<Array<PcmSegment>> {
    const windows: Array<EnergyWindow> = [];
    let cursor: number = 0;
    while (cursor < pcm.frameCount) {
      if (cancellation.cancelled) {
        return this.cancelled<Array<PcmSegment>>(request);
      }
      const read = this.normalizer.readFrames(pcm, cursor,
        Math.min(ANALYSIS_FRAMES, pcm.frameCount - cursor));
      if (!read.ok) {
        return ResultFactory.failure<Array<PcmSegment>>(read.error);
      }
      windows.push({ startFrame: cursor, frameCount: read.value.frameCount,
        amplitude: this.averageAmplitude(read.value.data) });
      cursor += read.value.frameCount;
      if (windows.length % 100 === 0 || cursor === pcm.frameCount) {
        observer.onProgress(this.progress(request, 'DETECT_SPEECH', cursor,
          pcm.frameCount, 'recognition_detecting_speech'));
      }
    }
    if (windows.length === 0) {
      return ResultFactory.success<Array<PcmSegment>>([]);
    }
    const levels: Array<number> = windows.map((window: EnergyWindow): number =>
      window.amplitude);
    levels.sort((left: number, right: number): number => left - right);
    const noiseThreshold: number = levels[Math.floor((levels.length - 1) * 0.2)] * 3;
    const peakThreshold: number = levels[levels.length - 1] * 0.35;
    const threshold: number = Math.max(180, Math.min(noiseThreshold, peakThreshold));
    const raw: Array<PcmSegment> = [];
    let activeStart: number = -1;
    let lastActive: number = -1;
    for (let index: number = 0; index < windows.length; index++) {
      if (windows[index].amplitude >= threshold) {
        if (activeStart < 0) {
          activeStart = index;
        }
        lastActive = index;
      }
      if (activeStart >= 0 && lastActive >= 0 && index - lastActive >= SILENCE_WINDOWS) {
        this.appendRange(raw, windows, activeStart, lastActive, pcm.frameCount);
        activeStart = -1;
        lastActive = -1;
      }
    }
    if (activeStart >= 0 && lastActive >= 0) {
      this.appendRange(raw, windows, activeStart, lastActive, pcm.frameCount);
    }
    return ResultFactory.success<Array<PcmSegment>>(this.splitLongRanges(raw));
  }

  private appendRange(output: Array<PcmSegment>, windows: Array<EnergyWindow>,
    activeStart: number, lastActive: number, totalFrames: number): void {
    if (lastActive - activeStart + 1 < MIN_SPEECH_WINDOWS) {
      return;
    }
    const startIndex: number = Math.max(0, activeStart - PADDING_WINDOWS);
    const endIndex: number = Math.min(windows.length - 1, lastActive + PADDING_WINDOWS);
    output.push({
      startFrame: windows[startIndex].startFrame,
      endFrame: Math.min(totalFrames,
        windows[endIndex].startFrame + windows[endIndex].frameCount)
    });
  }

  private splitLongRanges(input: Array<PcmSegment>): Array<PcmSegment> {
    const output: Array<PcmSegment> = [];
    for (let index: number = 0; index < input.length; index++) {
      let cursor: number = input[index].startFrame;
      while (cursor < input[index].endFrame) {
        const endFrame: number = Math.min(input[index].endFrame,
          cursor + MAX_SEGMENT_FRAMES);
        output.push({ startFrame: cursor, endFrame: endFrame });
        cursor = endFrame;
      }
    }
    return output;
  }

  private averageAmplitude(buffer: ArrayBuffer): number {
    const view: DataView = new DataView(buffer);
    const samples: number = Math.floor(buffer.byteLength / 2);
    if (samples === 0) {
      return 0;
    }
    let total: number = 0;
    for (let index: number = 0; index < samples; index++) {
      total += Math.abs(view.getInt16(index * 2, true));
    }
    return total / samples;
  }

  private writeBlock(chunk: PcmFrameChunk): Uint8Array {
    const block: Uint8Array = new Uint8Array(WRITE_FRAMES * 2);
    block.set(new Uint8Array(chunk.data));
    return block;
  }

  private sourceRange(segment: PcmSegment, pcm: NormalizedPcmAsset,
    sourceFrameCount: number, sourceDurationUs: number): SourceRangeAnchor {
    const startNativeFrame: number = Math.min(sourceFrameCount,
      Math.floor(segment.startFrame * pcm.sourceSampleRateHz / SAMPLE_RATE));
    const endNativeFrame: number = Math.min(sourceFrameCount,
      Math.floor(segment.endFrame * pcm.sourceSampleRateHz / SAMPLE_RATE));
    return {
      start: {
        timeUs: Math.min(sourceDurationUs,
          Math.floor(segment.startFrame * 1000000 / SAMPLE_RATE)),
        nativeFrame: startNativeFrame
      },
      end: {
        timeUs: Math.min(sourceDurationUs,
          Math.floor(segment.endFrame * 1000000 / SAMPLE_RATE)),
        nativeFrame: endNativeFrame
      }
    };
  }

  private engineParams(request: RecognitionRequest): speechRecognizer.CreateEngineParams {
    const hotwords: Array<string> = [];
    for (let index: number = 0; index < request.glossary.length && hotwords.length < 200;
      index++) {
      const word: string = request.glossary[index].trim();
      if (word.length >= 2 && word.length <= 20) {
        hotwords.push(word);
      }
    }
    const extra: Record<string, Object> = {
      'locate': 'CN',
      'recognizerMode': 'short'
    };
    if (hotwords.length > 0) {
      extra['sysGeneralLexicon'] = hotwords;
    }
    return { language: 'zh-CN', online: 1, extraParams: extra };
  }

  private async waitForCompletion(state: SessionState,
    engine: speechRecognizer.SpeechRecognitionEngine, sessionId: string,
    cancellation: CancellationToken,
    request: RecognitionRequest): Promise<AppResult<void>> {
    let elapsed: number = 0;
    while (!state.completed && elapsed < COMPLETION_TIMEOUT_MS) {
      if (cancellation.cancelled) {
        this.cancelSession(engine, sessionId);
        return this.cancelled<void>(request);
      }
      await this.delay(WRITE_INTERVAL_MS);
      elapsed += WRITE_INTERVAL_MS;
    }
    if (!state.completed) {
      this.cancelSession(engine, sessionId);
      return applicationFailure<void>('CORE_SPEECH_TIMEOUT',
        'coreSpeechRecognizeSegment', 'error_core_speech_timeout', true,
        'RETRY', request.operationId);
    }
    return ResultFactory.success<void>(undefined);
  }

  private async waitForStart(state: SessionState,
    engine: speechRecognizer.SpeechRecognitionEngine, sessionId: string,
    cancellation: CancellationToken,
    request: RecognitionRequest): Promise<AppResult<void>> {
    let elapsed: number = 0;
    while (!state.started && state.errorCode === undefined && elapsed < START_TIMEOUT_MS) {
      if (cancellation.cancelled) {
        this.cancelSession(engine, sessionId);
        return this.cancelled<void>(request);
      }
      await this.delay(WRITE_INTERVAL_MS);
      elapsed += WRITE_INTERVAL_MS;
    }
    if (state.errorCode !== undefined) {
      return this.sessionFailure<void>(request, state.errorCode);
    }
    if (!state.started) {
      this.cancelSession(engine, sessionId);
      return applicationFailure<void>('CORE_SPEECH_START_TIMEOUT',
        'coreSpeechStartSession', 'error_core_speech_start_timeout', true,
        'RETRY', request.operationId);
    }
    return ResultFactory.success<void>(undefined);
  }

  private delay(milliseconds: number): Promise<void> {
    return new Promise<void>((resolve: () => void): void => {
      setTimeout(resolve, milliseconds);
    });
  }

  private sessionId(operationId: string, index: number): string {
    return operationId.replace(/[^A-Za-z0-9_-]/g, '_') + '-segment-' + index.toString();
  }

  private joinText(tokens: Array<WordToken>): string {
    let text: string = '';
    for (let index: number = 0; index < tokens.length; index++) {
      if (text.length > 0 && !this.endsWithPunctuation(text)) {
        text += '。';
      }
      text += tokens[index].text;
    }
    return text;
  }

  private endsWithPunctuation(text: string): boolean {
    const last: string = text.charAt(text.length - 1);
    return last === '。' || last === '！' || last === '？' || last === '；' ||
      last === '，' || last === '.' || last === '!' || last === '?';
  }

  private cancelSession(engine: speechRecognizer.SpeechRecognitionEngine,
    sessionId: string): void {
    try {
      engine.cancel(sessionId);
    } catch (reason) {
    }
  }

  private progress(request: RecognitionRequest, stage: string, completedUnits: number,
    totalUnits: number, messageKey: string): OperationProgress {
    return { operationId: request.operationId, stage: stage,
      completedUnits: completedUnits, totalUnits: totalUnits, messageKey: messageKey };
  }

  private cancelled<T>(request: RecognitionRequest): AppResult<T> {
    return applicationFailure<T>('OPERATION_CANCELLED', 'coreSpeechRecognize',
      'error_operation_cancelled', true, 'RETRY', request.operationId);
  }

  private noSpeech<T>(request: RecognitionRequest): AppResult<T> {
    return applicationFailure<T>('NO_SPEECH_DETECTED', 'coreSpeechRecognize',
      'error_no_speech_detected', true, 'RETURN_TO_EDITOR', request.operationId);
  }

  private sessionFailure<T>(request: RecognitionRequest, code: number): AppResult<T> {
    return applicationFailure<T>('CORE_SPEECH_SESSION_FAILED',
      'coreSpeechRecognizeSegment', 'error_core_speech_failed', true,
      'RETRY', request.operationId, code.toString());
  }

  private failure<T>(request: RecognitionRequest, reason: Object): AppResult<T> {
    const error: BusinessError = reason as BusinessError;
    return applicationFailure<T>('CORE_SPEECH_FAILED', 'coreSpeechRecognize',
      'error_core_speech_failed', true, 'RETRY', request.operationId,
      error.code === undefined ? 'core_speech_error' : error.code.toString());
  }
}

import { AppResult, ResultFactory } from '../../common/result/AppResult';
import { NumberValidation } from '../../common/validation/NumberValidation';
import { DomainErrors } from '../error/DomainError';
import { IdFactory, SourceBoundaryAnchor, SourceRangeAnchor } from '../model/CoreTypes';
import { TransitionDecision } from '../model/EditModels';
import { AudioAsset } from '../model/ProjectModels';
import {
  RecognitionArtifact,
  SegmentationProfile,
  TranscriptSegment,
  WordToken
} from '../model/TranscriptModels';

interface TokenCandidate {
  startIndex: number;
  endIndexExclusive: number;
}

export interface TranscriptSegmentationResult {
  profileVersion: string;
  segments: Array<TranscriptSegment>;
}

export class TranscriptSegmentService {
  segment(
    artifact: RecognitionArtifact,
    profile: SegmentationProfile,
    idFactory: IdFactory
  ): AppResult<TranscriptSegmentationResult> {
    const operation = 'TranscriptSegmentService.segment';
    if (!this.isProfileValid(profile)) {
      return ResultFactory.failure(DomainErrors.create(
        'SEGMENTATION_PROFILE_INVALID', operation, 'The segmentation profile is invalid.'
      ));
    }
    if (artifact.timestampCapability === 'NONE') {
      return ResultFactory.failure(DomainErrors.create(
        'TIMED_ALIGNMENT_NOT_AVAILABLE', operation,
        'Timed tokens are required to build editable source segments.', true, 'RETURN_TO_EDITOR'
      ));
    }
    const tokenValidation = this.validateTokens(artifact.tokens);
    if (!tokenValidation.ok) {
      return ResultFactory.failure(tokenValidation.error);
    }
    if (artifact.tokens.length === 0) {
      return ResultFactory.success<TranscriptSegmentationResult>({
        profileVersion: profile.version,
        segments: []
      });
    }

    const candidates = this.createCandidates(artifact.tokens, profile);
    this.mergeShortCandidates(candidates, artifact.tokens, profile);
    const segments: Array<TranscriptSegment> = [];
    const segmentIds: Set<string> = new Set<string>();
    for (let index = 0; index < candidates.length; index++) {
      const candidate = candidates[index];
      const provisional = this.createSegment(candidate, index, artifact.tokens, idFactory);
      if (provisional.segmentId.length === 0 || segmentIds.has(provisional.segmentId)) {
        return ResultFactory.failure(DomainErrors.create(
          'INVALID_PROJECT', operation, 'The segment ID factory returned an empty or duplicate ID.'
        ));
      }
      segmentIds.add(provisional.segmentId);
      segments.push(provisional);
    }
    return ResultFactory.success<TranscriptSegmentationResult>({
      profileVersion: profile.version,
      segments: segments
    });
  }

  createDefaultTransitions(
    segments: Array<TranscriptSegment>,
    source: AudioAsset,
    idFactory: IdFactory
  ): AppResult<Array<TransitionDecision>> {
    const operation = 'TranscriptSegmentService.createDefaultTransitions';
    if (segments.length === 0) {
      return ResultFactory.success([]);
    }
    const transitions: Array<TransitionDecision> = [];
    for (let gapIndex = 0; gapIndex <= segments.length; gapIndex++) {
      const left = gapIndex === 0 ? undefined : segments[gapIndex - 1];
      const right = gapIndex === segments.length ? undefined : segments[gapIndex];
      const start: SourceBoundaryAnchor = left === undefined ?
        { timeUs: 0, nativeFrame: 0 } : left.sourceRange.end;
      const end: SourceBoundaryAnchor = right === undefined ?
        { timeUs: source.durationUs, nativeFrame: source.nativeFrameCount } : right.sourceRange.start;
      if (start.nativeFrame > end.nativeFrame) {
        return ResultFactory.failure(DomainErrors.create(
          'SEGMENT_OVERLAP', operation, 'Cannot create a transition for overlapping segments.'
        ));
      }
      transitions.push({
        transitionId: idFactory.nextId(),
        leftSegmentId: left === undefined ? undefined : left.segmentId,
        rightSegmentId: right === undefined ? undefined : right.segmentId,
        leftRangeRevision: left === undefined ? undefined : left.rangeRevision,
        rightRangeRevision: right === undefined ? undefined : right.rangeRevision,
        sourceGapRange: { start: start, end: end },
        mode: 'PRESERVE_SOURCE',
        fixedSilenceUs: 0
      });
    }
    return ResultFactory.success(transitions);
  }

  updateText(segment: TranscriptSegment, displayText: string): AppResult<TranscriptSegment> {
    const normalized = displayText.trim();
    if (normalized.length === 0) {
      return ResultFactory.failure(DomainErrors.create(
        'INVALID_PROJECT', 'TranscriptSegmentService.updateText',
        'A transcript segment cannot have empty display text.'
      ));
    }
    if (normalized === segment.displayText) {
      return ResultFactory.success(this.copySegment(segment));
    }
    const history = this.textUndoStack(segment);
    history.push(segment.displayText);
    return ResultFactory.success(this.withText(segment, normalized,
      segment.textRevision + 1, history));
  }

  undoText(segment: TranscriptSegment): AppResult<TranscriptSegment> {
    const history = this.textUndoStack(segment);
    if (history.length === 0) {
      return ResultFactory.failure(DomainErrors.create(
        'EDIT_HISTORY_EMPTY', 'TranscriptSegmentService.undoText',
        'There is no earlier text version for this segment.', true, 'NONE'
      ));
    }
    const previous = history[history.length - 1];
    history.pop();
    return ResultFactory.success(this.withText(segment, previous,
      segment.textRevision + 1, history));
  }

  private createCandidates(
    tokens: Array<WordToken>,
    profile: SegmentationProfile
  ): Array<TokenCandidate> {
    const output: Array<TokenCandidate> = [];
    let startIndex = 0;
    for (let index = 0; index < tokens.length; index++) {
      const current = tokens[index];
      const durationWithCurrent = current.sourceRange.end.timeUs -
        tokens[startIndex].sourceRange.start.timeUs;
      if (durationWithCurrent > profile.maximumSegmentDurationUs && index > startIndex) {
        output.push({ startIndex: startIndex, endIndexExclusive: index });
        startIndex = index;
      }
      const next = index + 1 < tokens.length ? tokens[index + 1] : undefined;
      const durationUs = current.sourceRange.end.timeUs - tokens[startIndex].sourceRange.start.timeUs;
      const punctuationBoundary = this.endsSentence(current.text);
      const pauseBoundary = next !== undefined &&
        next.sourceRange.start.timeUs - current.sourceRange.end.timeUs >= profile.pauseThresholdUs;
      const maximumBoundary = durationUs >= profile.maximumSegmentDurationUs;
      if (punctuationBoundary || pauseBoundary || maximumBoundary || next === undefined) {
        output.push({ startIndex: startIndex, endIndexExclusive: index + 1 });
        startIndex = index + 1;
      }
    }
    return output;
  }

  private mergeShortCandidates(
    candidates: Array<TokenCandidate>,
    tokens: Array<WordToken>,
    profile: SegmentationProfile
  ): void {
    let index = 0;
    while (index < candidates.length) {
      const candidate = candidates[index];
      const duration = this.candidateDurationUs(candidate, tokens);
      if (duration >= profile.minimumSegmentDurationUs || candidates.length === 1) {
        index++;
        continue;
      }
      if (index + 1 < candidates.length) {
        const next = candidates[index + 1];
        const mergedDuration = tokens[next.endIndexExclusive - 1].sourceRange.end.timeUs -
          tokens[candidate.startIndex].sourceRange.start.timeUs;
        if (mergedDuration <= profile.maximumSegmentDurationUs) {
          next.startIndex = candidate.startIndex;
          candidates.splice(index, 1);
          continue;
        }
      }
      if (index > 0) {
        const previous = candidates[index - 1];
        const mergedDuration = tokens[candidate.endIndexExclusive - 1].sourceRange.end.timeUs -
          tokens[previous.startIndex].sourceRange.start.timeUs;
        if (mergedDuration <= profile.maximumSegmentDurationUs) {
          previous.endIndexExclusive = candidate.endIndexExclusive;
          candidates.splice(index, 1);
          index--;
          continue;
        }
      }
      index++;
    }
  }

  private createSegment(
    candidate: TokenCandidate,
    order: number,
    tokens: Array<WordToken>,
    idFactory: IdFactory
  ): TranscriptSegment {
    const tokenIds: Array<string> = [];
    let displayText = '';
    for (let index = candidate.startIndex; index < candidate.endIndexExclusive; index++) {
      const token = tokens[index];
      tokenIds.push(token.tokenId);
      displayText += token.text;
    }
    const first = tokens[candidate.startIndex];
    const last = tokens[candidate.endIndexExclusive - 1];
    return {
      segmentId: idFactory.nextId(),
      order: order,
      tokenIds: tokenIds,
      displayText: displayText,
      sourceRange: { start: first.sourceRange.start, end: last.sourceRange.end },
      boundaryOrigin: 'ASR',
      textRevision: 0,
      textUndoStack: [],
      rangeRevision: 0
    };
  }

  private validateTokens(tokens: Array<WordToken>): AppResult<boolean> {
    const operation = 'TranscriptSegmentService.validateTokens';
    let previousEnd = -1;
    let previousEndUs = -1;
    const ids: Set<string> = new Set<string>();
    for (let index = 0; index < tokens.length; index++) {
      const token = tokens[index];
      if (token.tokenId.length === 0 || ids.has(token.tokenId) || token.text.length === 0 ||
        !this.isRangeValid(token.sourceRange) ||
        (index > 0 && (token.sourceRange.start.nativeFrame < previousEnd ||
          token.sourceRange.start.timeUs < previousEndUs))) {
        return ResultFactory.failure(DomainErrors.create(
          'TOKEN_SEQUENCE_INVALID', operation, `Token at index ${index} is invalid or out of order.`
        ));
      }
      ids.add(token.tokenId);
      previousEnd = token.sourceRange.end.nativeFrame;
      previousEndUs = token.sourceRange.end.timeUs;
    }
    return ResultFactory.success(true);
  }

  private isProfileValid(profile: SegmentationProfile): boolean {
    return profile.version.length > 0 &&
      NumberValidation.isSafeInteger(profile.pauseThresholdUs) && profile.pauseThresholdUs >= 0 &&
      NumberValidation.isSafeInteger(profile.minimumSegmentDurationUs) &&
      profile.minimumSegmentDurationUs > 0 &&
      NumberValidation.isSafeInteger(profile.maximumSegmentDurationUs) &&
      profile.maximumSegmentDurationUs >= profile.minimumSegmentDurationUs;
  }

  private isRangeValid(range: SourceRangeAnchor): boolean {
    return NumberValidation.isNonNegativeSafeInteger(range.start.nativeFrame) &&
      NumberValidation.isNonNegativeSafeInteger(range.end.nativeFrame) &&
      range.start.nativeFrame < range.end.nativeFrame &&
      NumberValidation.isNonNegativeSafeInteger(range.start.timeUs) &&
      NumberValidation.isNonNegativeSafeInteger(range.end.timeUs) &&
      range.start.timeUs < range.end.timeUs;
  }

  private candidateDurationUs(candidate: TokenCandidate, tokens: Array<WordToken>): number {
    return tokens[candidate.endIndexExclusive - 1].sourceRange.end.timeUs -
      tokens[candidate.startIndex].sourceRange.start.timeUs;
  }

  private endsSentence(text: string): boolean {
    const normalized = text.trim();
    if (normalized.length === 0) {
      return false;
    }
    const last = normalized.charAt(normalized.length - 1);
    return last === '。' || last === '！' || last === '？' || last === '!' || last === '?' ||
      last === '；' || last === ';';
  }

  private textUndoStack(segment: TranscriptSegment): Array<string> {
    return segment.textUndoStack === undefined ? [] : segment.textUndoStack.slice();
  }

  private withText(segment: TranscriptSegment, displayText: string,
    textRevision: number, textUndoStack: Array<string>): TranscriptSegment {
    return {
      segmentId: segment.segmentId,
      order: segment.order,
      tokenIds: segment.tokenIds.slice(),
      displayText: displayText,
      sourceRange: segment.sourceRange,
      boundaryOrigin: segment.boundaryOrigin,
      textRevision: textRevision,
      textUndoStack: textUndoStack,
      rangeRevision: segment.rangeRevision
    };
  }

  private copySegment(segment: TranscriptSegment): TranscriptSegment {
    return this.withText(segment, segment.displayText, segment.textRevision,
      this.textUndoStack(segment));
  }
}

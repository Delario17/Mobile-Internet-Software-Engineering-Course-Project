import { AppResult, ResultFactory } from '../../common/result/AppResult';
import { NumberValidation } from '../../common/validation/NumberValidation';
import { DomainErrors } from '../error/DomainError';
import {
  ProjectEditRevision,
  ReplacementTake,
  SegmentEditDecision,
  TransitionDecision
} from '../model/EditModels';
import { AudioAsset } from '../model/ProjectModels';
import { TranscriptSegment } from '../model/TranscriptModels';

export interface RevisionValidationContext {
  assets: Array<AudioAsset>;
}

export interface RevisionValidationSummary {
  segmentCount: number;
  takeCount: number;
  transitionCount: number;
}

export class RevisionValidator {
  validate(
    revision: ProjectEditRevision,
    context: RevisionValidationContext
  ): AppResult<RevisionValidationSummary> {
    const operation = 'RevisionValidator.validate';
    if (revision.projectId.length === 0 || revision.revisionId.length === 0 ||
      revision.sourceAssetId.length === 0 || revision.stateHash.length === 0) {
      return ResultFactory.failure(DomainErrors.create(
        'INVALID_PROJECT', operation, 'Project, revision, source asset and state hash are required.'
      ));
    }
    if (!NumberValidation.isNonNegativeSafeInteger(revision.sequence) ||
      !NumberValidation.isNonNegativeSafeInteger(revision.createdAtMs)) {
      return ResultFactory.failure(DomainErrors.create(
        'INVALID_SAFE_INTEGER', operation, 'Revision sequence or creation time is invalid.'
      ));
    }

    const source = this.findAsset(context.assets, revision.sourceAssetId);
    if (source === undefined) {
      return ResultFactory.failure(DomainErrors.create(
        'SOURCE_ASSET_MISSING', operation, 'The immutable source asset is not present.'
      ));
    }
    if (source.kind !== 'SOURCE' || !this.isAssetMetadataValid(source)) {
      return ResultFactory.failure(DomainErrors.create(
        'SOURCE_ASSET_INVALID', operation, 'The source asset metadata is invalid or not SOURCE.'
      ));
    }

    const seenAssetIds: Set<string> = new Set<string>();
    for (let assetIndex = 0; assetIndex < context.assets.length; assetIndex++) {
      const asset = context.assets[assetIndex];
      if (seenAssetIds.has(asset.assetId)) {
        return ResultFactory.failure(DomainErrors.create(
          'ASSET_MISSING', operation, `Asset ID ${asset.assetId} is duplicated.`
        ));
      }
      seenAssetIds.add(asset.assetId);
      if (!this.isAssetMetadataValid(asset)) {
        return ResultFactory.failure(DomainErrors.create(
          'ASSET_PATH_INVALID', operation, `Asset ${asset.assetId} has invalid metadata or path.`
        ));
      }
    }

    const profile = revision.dspProfileSnapshot;
    if (revision.dspProfileVersion !== profile.version ||
      !NumberValidation.isNonNegativeSafeInteger(profile.defaultFadeInUs) ||
      !NumberValidation.isNonNegativeSafeInteger(profile.defaultFadeOutUs) ||
      !Number.isFinite(profile.maxFadeRatio) || profile.maxFadeRatio < 0 ||
      profile.maxFadeRatio > 0.5 || !Number.isFinite(profile.minimumGainDb) ||
      !Number.isFinite(profile.maximumGainDb) || profile.minimumGainDb > profile.maximumGainDb) {
      return ResultFactory.failure(DomainErrors.create(
        'DSP_PARAMETER_INVALID', operation, 'The DSP snapshot is inconsistent.'
      ));
    }

    const segmentsResult = this.validateSegments(revision, source);
    if (!segmentsResult.ok) {
      return segmentsResult;
    }
    const decisionsResult = this.validateDecisions(revision, context.assets);
    if (!decisionsResult.ok) {
      return decisionsResult;
    }
    const transitionsResult = this.validateTransitions(revision, source);
    if (!transitionsResult.ok) {
      return transitionsResult;
    }
    return ResultFactory.success<RevisionValidationSummary>({
      segmentCount: revision.segments.length,
      takeCount: revision.takes.length,
      transitionCount: revision.transitionDecisions.length
    });
  }

  private validateSegments(
    revision: ProjectEditRevision,
    source: AudioAsset
  ): AppResult<RevisionValidationSummary> {
    const operation = 'RevisionValidator.validateSegments';
    let previousEndFrame = -1;
    const seenIds: Set<string> = new Set<string>();
    for (let index = 0; index < revision.segments.length; index++) {
      const segment = revision.segments[index];
      if (seenIds.has(segment.segmentId) || segment.order !== index) {
        return ResultFactory.failure(DomainErrors.create(
          'SEGMENT_ORDER_INVALID', operation, 'Segment IDs must be unique and order must be contiguous.'
        ));
      }
      seenIds.add(segment.segmentId);
      const startFrame = segment.sourceRange.start.nativeFrame;
      const endFrame = segment.sourceRange.end.nativeFrame;
      if (!this.isSegmentRangeValid(segment, source.nativeFrameCount)) {
        return ResultFactory.failure(DomainErrors.create(
          'SEGMENT_RANGE_INVALID', operation, `Segment ${segment.segmentId} has an invalid source range.`
        ));
      }
      if (index > 0 && startFrame < previousEndFrame) {
        return ResultFactory.failure(DomainErrors.create(
          'SEGMENT_OVERLAP', operation, `Segment ${segment.segmentId} overlaps its predecessor.`
        ));
      }
      previousEndFrame = endFrame;
      if (segment.boundaryOrigin !== 'MANUAL' && segment.boundaryOrigin !== 'INSERTED' &&
        segment.tokenIds.length === 0) {
        return ResultFactory.failure(DomainErrors.create(
          'TOKEN_SEQUENCE_INVALID', operation, `Segment ${segment.segmentId} has no recognition tokens.`
        ));
      }
    }
    return ResultFactory.success(this.summary(revision));
  }

  private validateDecisions(
    revision: ProjectEditRevision,
    assets: Array<AudioAsset>
  ): AppResult<RevisionValidationSummary> {
    const operation = 'RevisionValidator.validateDecisions';
    for (let segmentIndex = 0; segmentIndex < revision.segments.length; segmentIndex++) {
      const segment = revision.segments[segmentIndex];
      let matchingDecision: SegmentEditDecision | undefined = undefined;
      for (let decisionIndex = 0; decisionIndex < revision.segmentDecisions.length; decisionIndex++) {
        const candidate = revision.segmentDecisions[decisionIndex];
        if (candidate.segmentId === segment.segmentId) {
          if (matchingDecision !== undefined) {
            return ResultFactory.failure(DomainErrors.create(
              'SEGMENT_DECISION_DUPLICATE', operation,
              `Segment ${segment.segmentId} has more than one edit decision.`
            ));
          }
          matchingDecision = candidate;
        }
      }
      if (matchingDecision === undefined) {
        return ResultFactory.failure(DomainErrors.create(
          'SEGMENT_DECISION_MISSING', operation,
          `Segment ${segment.segmentId} has no edit decision.`
        ));
      }
      if (matchingDecision.targetRangeRevision !== segment.rangeRevision ||
        !this.isDspDecisionValid(matchingDecision, revision)) {
        return ResultFactory.failure(DomainErrors.create(
          'DSP_PARAMETER_INVALID', operation,
          `Segment ${segment.segmentId} has stale range binding or invalid DSP values.`
        ));
      }
      if (matchingDecision.selectionKind === 'SOURCE') {
        if (segment.boundaryOrigin === 'INSERTED') {
          return ResultFactory.failure(DomainErrors.create(
            'TAKE_NOT_FOUND', operation, 'An inserted segment must use its recorded take.'
          ));
        }
        if (matchingDecision.selectedTakeId !== undefined) {
          return ResultFactory.failure(DomainErrors.create(
            'TAKE_RANGE_MISMATCH', operation, 'A SOURCE decision cannot reference a take.'
          ));
        }
      } else {
        if (matchingDecision.selectedTakeId === undefined) {
          return ResultFactory.failure(DomainErrors.create(
            'TAKE_NOT_FOUND', operation, 'A TAKE decision requires a selected take.'
          ));
        }
        const take = this.findTake(revision, matchingDecision.selectedTakeId);
        if (take === undefined) {
          return ResultFactory.failure(DomainErrors.create(
            'TAKE_NOT_FOUND', operation, `Take ${matchingDecision.selectedTakeId} does not exist.`
          ));
        }
        if (take.targetSegmentId !== segment.segmentId ||
          take.targetRangeRevision !== segment.rangeRevision) {
          return ResultFactory.failure(DomainErrors.create(
            'TAKE_RANGE_MISMATCH', operation, 'The selected take belongs to an older segment boundary.'
          ));
        }
        if (take.state !== 'READY' && take.state !== 'QUALITY_WARNING') {
          return ResultFactory.failure(DomainErrors.create(
            'TAKE_NOT_USABLE', operation, `Take ${take.takeId} is not usable.`
          ));
        }
        const takeAsset = this.findAsset(assets, take.rawAssetId);
        if (takeAsset === undefined || takeAsset.kind !== 'REPLACEMENT_RAW') {
          return ResultFactory.failure(DomainErrors.create(
            'TAKE_ASSET_MISSING', operation, `Take ${take.takeId} has no immutable raw asset.`
          ));
        }
        if (!this.isFrameRangeInside(
          take.contentRange.startFrame,
          take.contentRange.endFrame,
          takeAsset.nativeFrameCount
        )) {
          return ResultFactory.failure(DomainErrors.create(
            'INVALID_FRAME_RANGE', operation, `Take ${take.takeId} has an invalid content range.`
          ));
        }
      }
    }
    if (revision.segmentDecisions.length !== revision.segments.length) {
      return ResultFactory.failure(DomainErrors.create(
        'SEGMENT_DECISION_DUPLICATE', operation, 'There are decisions for unknown segments.'
      ));
    }
    return ResultFactory.success(this.summary(revision));
  }

  private validateTransitions(
    revision: ProjectEditRevision,
    source: AudioAsset
  ): AppResult<RevisionValidationSummary> {
    const operation = 'RevisionValidator.validateTransitions';
    if (revision.segments.length === 0) {
      if (revision.transitionDecisions.length !== 0) {
        return ResultFactory.failure(DomainErrors.create(
          'TRANSITION_RANGE_INVALID', operation, 'An empty transcript must not contain transitions.'
        ));
      }
      return ResultFactory.success(this.summary(revision));
    }
    if (revision.transitionDecisions.length !== revision.segments.length + 1) {
      return ResultFactory.failure(DomainErrors.create(
        'TRANSITION_MISSING', operation, 'Every leading, internal and trailing gap needs one transition.'
      ));
    }
    const seenIds: Set<string> = new Set<string>();
    for (let gapIndex = 0; gapIndex <= revision.segments.length; gapIndex++) {
      const left = gapIndex === 0 ? undefined : revision.segments[gapIndex - 1];
      const right = gapIndex === revision.segments.length ? undefined : revision.segments[gapIndex];
      const expectedStart = left === undefined ? 0 : left.sourceRange.end.nativeFrame;
      const expectedEnd = right === undefined ? source.nativeFrameCount : right.sourceRange.start.nativeFrame;
      let matching: TransitionDecision | undefined = undefined;
      for (let transitionIndex = 0;
        transitionIndex < revision.transitionDecisions.length;
        transitionIndex++) {
        const candidate = revision.transitionDecisions[transitionIndex];
        const leftMatches = left === undefined ? candidate.leftSegmentId === undefined :
          candidate.leftSegmentId === left.segmentId;
        const rightMatches = right === undefined ? candidate.rightSegmentId === undefined :
          candidate.rightSegmentId === right.segmentId;
        if (leftMatches && rightMatches) {
          if (matching !== undefined) {
            return ResultFactory.failure(DomainErrors.create(
              'TRANSITION_DUPLICATE', operation, 'A source gap has duplicate transitions.'
            ));
          }
          matching = candidate;
        }
      }
      if (matching === undefined) {
        return ResultFactory.failure(DomainErrors.create(
          'TRANSITION_MISSING', operation, `Gap ${gapIndex} has no transition.`
        ));
      }
      if (seenIds.has(matching.transitionId)) {
        return ResultFactory.failure(DomainErrors.create(
          'TRANSITION_DUPLICATE', operation, `Transition ${matching.transitionId} is reused.`
        ));
      }
      seenIds.add(matching.transitionId);
      const expectedStartUs = left === undefined ? 0 : left.sourceRange.end.timeUs;
      const expectedEndUs = right === undefined ? source.durationUs : right.sourceRange.start.timeUs;
      if (matching.sourceGapRange.start.nativeFrame !== expectedStart ||
        matching.sourceGapRange.end.nativeFrame !== expectedEnd ||
        matching.sourceGapRange.start.timeUs !== expectedStartUs ||
        matching.sourceGapRange.end.timeUs !== expectedEndUs ||
        (left !== undefined && matching.leftRangeRevision !== left.rangeRevision) ||
        (right !== undefined && matching.rightRangeRevision !== right.rangeRevision)) {
        return ResultFactory.failure(DomainErrors.create(
          'TRANSITION_RANGE_INVALID', operation, `Transition ${matching.transitionId} is stale.`
        ));
      }
      if (matching.mode === 'PRESERVE_SOURCE') {
        if (matching.fixedSilenceUs !== 0) {
          return ResultFactory.failure(DomainErrors.create(
            'TRANSITION_MODE_INVALID', operation, 'A preserved gap cannot also add fixed silence.'
          ));
        }
      } else if (!NumberValidation.isNonNegativeSafeInteger(matching.fixedSilenceUs)) {
        return ResultFactory.failure(DomainErrors.create(
          'TRANSITION_MODE_INVALID', operation, 'Fixed silence must be a non-negative integer duration.'
        ));
      }
    }
    return ResultFactory.success(this.summary(revision));
  }

  private isSegmentRangeValid(segment: TranscriptSegment, sourceFrameCount: number): boolean {
    const startFrame = segment.sourceRange.start.nativeFrame;
    const endFrame = segment.sourceRange.end.nativeFrame;
    const frameRangeValid = segment.boundaryOrigin === 'INSERTED' ?
      NumberValidation.isNonNegativeSafeInteger(startFrame) && startFrame === endFrame &&
        endFrame <= sourceFrameCount : this.isFrameRangeInside(startFrame, endFrame, sourceFrameCount);
    const timeRangeValid = segment.boundaryOrigin === 'INSERTED' ?
      segment.sourceRange.start.timeUs === segment.sourceRange.end.timeUs :
      segment.sourceRange.start.timeUs < segment.sourceRange.end.timeUs;
    return frameRangeValid &&
      NumberValidation.isNonNegativeSafeInteger(segment.sourceRange.start.timeUs) &&
      NumberValidation.isNonNegativeSafeInteger(segment.sourceRange.end.timeUs) &&
      timeRangeValid &&
      NumberValidation.isNonNegativeSafeInteger(segment.textRevision) &&
      NumberValidation.isNonNegativeSafeInteger(segment.rangeRevision);
  }

  private isFrameRangeInside(startFrame: number, endFrame: number, frameCount: number): boolean {
    return NumberValidation.isNonNegativeSafeInteger(startFrame) &&
      NumberValidation.isNonNegativeSafeInteger(endFrame) &&
      startFrame < endFrame && endFrame <= frameCount;
  }

  private isDspDecisionValid(
    decision: SegmentEditDecision,
    revision: ProjectEditRevision
  ): boolean {
    const profile = revision.dspProfileSnapshot;
    return NumberValidation.isFiniteInRange(
      decision.gainDb, profile.minimumGainDb, profile.maximumGainDb
    ) && NumberValidation.isNonNegativeSafeInteger(decision.fadeInUs) &&
      NumberValidation.isNonNegativeSafeInteger(decision.fadeOutUs);
  }

  private isAssetMetadataValid(asset: AudioAsset): boolean {
    return asset.assetId.length > 0 && asset.contentHash.length > 0 &&
      NumberValidation.isNonNegativeSafeInteger(asset.byteLength) && asset.byteLength > 0 &&
      NumberValidation.isNonNegativeSafeInteger(asset.durationUs) && asset.durationUs > 0 &&
      NumberValidation.isNonNegativeSafeInteger(asset.nativeFrameCount) &&
      asset.nativeFrameCount > 0 && NumberValidation.isSafeInteger(asset.sampleRateHz) &&
      asset.sampleRateHz > 0 && NumberValidation.isSafeInteger(asset.channelCount) &&
      asset.channelCount > 0 && this.isPrivateRelativePath(asset.privateRelativePath);
  }

  private isPrivateRelativePath(path: string): boolean {
    if (path.length === 0 || path.startsWith('/') || path.startsWith('\\') ||
      path.indexOf('\\') >= 0 || path.indexOf(':') >= 0) {
      return false;
    }
    const parts = path.split('/');
    for (let index = 0; index < parts.length; index++) {
      if (parts[index] === '' || parts[index] === '.' || parts[index] === '..') {
        return false;
      }
    }
    return true;
  }

  private findAsset(assets: Array<AudioAsset>, assetId: string): AudioAsset | undefined {
    for (let index = 0; index < assets.length; index++) {
      if (assets[index].assetId === assetId) {
        return assets[index];
      }
    }
    return undefined;
  }

  private findTake(revision: ProjectEditRevision, takeId: string): ReplacementTake | undefined {
    for (let index = 0; index < revision.takes.length; index++) {
      if (revision.takes[index].takeId === takeId) {
        return revision.takes[index];
      }
    }
    return undefined;
  }

  private summary(revision: ProjectEditRevision): RevisionValidationSummary {
    return {
      segmentCount: revision.segments.length,
      takeCount: revision.takes.length,
      transitionCount: revision.transitionDecisions.length
    };
  }
}

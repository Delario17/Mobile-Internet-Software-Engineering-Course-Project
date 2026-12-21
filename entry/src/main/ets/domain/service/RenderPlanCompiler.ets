import { AppResult, ResultFactory } from '../../common/result/AppResult';
import { CanonicalHashProvider, StableHashProvider } from '../../common/hash/StableHash';
import { NumberValidation } from '../../common/validation/NumberValidation';
import { DomainErrors } from '../error/DomainError';
import { FrameRange, SegmentId } from '../model/CoreTypes';
import {
  ProjectEditRevision,
  ReplacementTake,
  SegmentEditDecision,
  TransitionDecision
} from '../model/EditModels';
import { AudioAsset } from '../model/ProjectModels';
import {
  OutputAudioFormat,
  RenderAtom,
  RenderManifest,
  RenderMode
} from '../model/RenderModels';
import { TranscriptSegment } from '../model/TranscriptModels';
import { RevisionValidator } from './RevisionValidator';

interface PendingRenderAtom {
  kind: 'AUDIO' | 'SILENCE';
  assetId?: string;
  assetFrameRange?: FrameRange;
  ownerSegmentId?: SegmentId;
  outputFrameCount: number;
  gainDb: number;
  fadeInFrames: number;
  fadeOutFrames: number;
}

export class RenderPlanCompiler {
  static readonly COMPILER_VERSION: number = 1;

  private readonly validator: RevisionValidator;
  private readonly hashProvider: CanonicalHashProvider;

  constructor(
    validator: RevisionValidator = new RevisionValidator(),
    hashProvider: CanonicalHashProvider = new StableHashProvider()
  ) {
    this.validator = validator;
    this.hashProvider = hashProvider;
  }

  compile(
    revision: ProjectEditRevision,
    assets: Array<AudioAsset>,
    outputFormat: OutputAudioFormat,
    mode: RenderMode
  ): AppResult<RenderManifest> {
    const operation = 'RenderPlanCompiler.compile';
    if (!this.isOutputFormatValid(outputFormat)) {
      return ResultFactory.failure(DomainErrors.create(
        'OUTPUT_FORMAT_INVALID', operation, 'The output PCM format is invalid.'
      ));
    }
    const validation = this.validator.validate(revision, { assets: assets });
    if (!validation.ok) {
      return ResultFactory.failure(validation.error);
    }
    const source = this.findAsset(assets, revision.sourceAssetId);
    if (source === undefined) {
      return ResultFactory.failure(DomainErrors.create(
        'SOURCE_ASSET_MISSING', operation, 'The immutable source asset is missing.'
      ));
    }

    const pending: Array<PendingRenderAtom> = [];
    if (revision.segments.length === 0) {
      return ResultFactory.failure(DomainErrors.create(
        'RENDER_MANIFEST_INVALID', operation, 'The edit timeline has no segments.'
      ));
    } else {
      for (let gapIndex = 0; gapIndex <= revision.segments.length; gapIndex++) {
        const transition = this.transitionAt(revision, gapIndex);
        if (transition === undefined) {
          return ResultFactory.failure(DomainErrors.create(
            'TRANSITION_MISSING', operation, `Transition ${gapIndex} is missing after validation.`
          ));
        }
        const transitionResult = this.appendTransition(
          pending, transition, source, outputFormat.sampleRateHz
        );
        if (!transitionResult.ok) {
          return ResultFactory.failure(transitionResult.error);
        }
        if (gapIndex < revision.segments.length) {
          const segmentResult = this.appendSegment(
            pending,
            revision.segments[gapIndex],
            revision,
            assets,
            source,
            outputFormat.sampleRateHz
          );
          if (!segmentResult.ok) {
            return ResultFactory.failure(segmentResult.error);
          }
        }
      }
    }

    const merged = this.mergeSemanticallyEquivalent(pending);
    const atoms: Array<RenderAtom> = [];
    let outputStartFrame = 0;
    for (let index = 0; index < merged.length; index++) {
      const value = merged[index];
      if (!NumberValidation.isNonNegativeSafeInteger(value.outputFrameCount) ||
        value.outputFrameCount <= 0 ||
        !NumberValidation.isSafeInteger(outputStartFrame + value.outputFrameCount)) {
        return ResultFactory.failure(DomainErrors.create(
          'RENDER_MANIFEST_INVALID', operation, 'A render atom has an invalid output length.'
        ));
      }
      atoms.push({
        atomId: `atom-${index}`,
        kind: value.kind,
        assetId: value.assetId,
        assetFrameRange: value.assetFrameRange,
        ownerSegmentId: value.ownerSegmentId,
        outputStartFrame: outputStartFrame,
        outputFrameCount: value.outputFrameCount,
        gainDb: value.gainDb,
        fadeInFrames: value.fadeInFrames,
        fadeOutFrames: value.fadeOutFrames
      });
      outputStartFrame += value.outputFrameCount;
    }
    const canonical = this.canonicalManifest(
      revision, source.contentHash, outputFormat, atoms, outputStartFrame
    );
    return ResultFactory.success<RenderManifest>({
      projectId: revision.projectId,
      editRevisionId: revision.revisionId,
      sourceContentHash: source.contentHash,
      compilerVersion: RenderPlanCompiler.COMPILER_VERSION,
      dspProfileVersion: revision.dspProfileVersion,
      sampleRateHz: outputFormat.sampleRateHz,
      channelCount: outputFormat.channelCount,
      sampleFormat: outputFormat.sampleFormat,
      atoms: atoms,
      totalOutputFrames: outputStartFrame,
      manifestHash: this.hashProvider.hash(canonical)
    });
  }

  private appendSegment(
    pending: Array<PendingRenderAtom>,
    segment: TranscriptSegment,
    revision: ProjectEditRevision,
    assets: Array<AudioAsset>,
    source: AudioAsset,
    outputRate: number
  ): AppResult<boolean> {
    const operation = 'RenderPlanCompiler.appendSegment';
    const decision = this.decisionFor(revision, segment.segmentId);
    if (decision === undefined) {
      return ResultFactory.failure(DomainErrors.create(
        'SEGMENT_DECISION_MISSING', operation, `Segment ${segment.segmentId} has no decision.`
      ));
    }
    if (decision.selectionKind === 'SOURCE') {
      return this.appendAudio(
        pending,
        source,
        {
          startFrame: segment.sourceRange.start.nativeFrame,
          endFrame: segment.sourceRange.end.nativeFrame
        },
        segment.segmentId,
        decision.gainDb,
        decision.fadeInUs,
        decision.fadeOutUs,
        outputRate,
        revision.dspProfileSnapshot.maxFadeRatio
      );
    }
    if (decision.selectedTakeId === undefined) {
      return ResultFactory.failure(DomainErrors.create(
        'TAKE_NOT_FOUND', operation, 'The TAKE decision has no take ID.'
      ));
    }
    const take = this.findTake(revision, decision.selectedTakeId);
    if (take === undefined) {
      return ResultFactory.failure(DomainErrors.create(
        'TAKE_NOT_FOUND', operation, `Take ${decision.selectedTakeId} is missing.`
      ));
    }
    const asset = this.findAsset(assets, take.rawAssetId);
    if (asset === undefined) {
      return ResultFactory.failure(DomainErrors.create(
        'TAKE_ASSET_MISSING', operation, `Take ${take.takeId} has no raw asset.`
      ));
    }
    return this.appendAudio(
      pending,
      asset,
      take.contentRange,
      segment.segmentId,
      decision.gainDb,
      decision.fadeInUs,
      decision.fadeOutUs,
      outputRate,
      revision.dspProfileSnapshot.maxFadeRatio
    );
  }

  private appendTransition(
    pending: Array<PendingRenderAtom>,
    transition: TransitionDecision,
    source: AudioAsset,
    outputRate: number
  ): AppResult<boolean> {
    if (transition.mode === 'FIXED_SILENCE') {
      const frames = this.durationUsToFrames(transition.fixedSilenceUs, outputRate);
      if (frames === 0) {
        return ResultFactory.success(true);
      }
      if (frames <= 0) {
        return ResultFactory.failure(DomainErrors.create(
          'RENDER_MANIFEST_INVALID', 'RenderPlanCompiler.appendTransition',
          'Fixed silence is shorter than one output frame.'
        ));
      }
      pending.push({
        kind: 'SILENCE',
        outputFrameCount: frames,
        gainDb: 0,
        fadeInFrames: 0,
        fadeOutFrames: 0
      });
      return ResultFactory.success(true);
    }
    const startFrame = transition.sourceGapRange.start.nativeFrame;
    const endFrame = transition.sourceGapRange.end.nativeFrame;
    if (startFrame === endFrame) {
      return ResultFactory.success(true);
    }
    return this.appendAudio(
      pending,
      source,
      { startFrame: startFrame, endFrame: endFrame },
      undefined,
      0,
      0,
      0,
      outputRate
    );
  }

  private appendAudio(
    pending: Array<PendingRenderAtom>,
    asset: AudioAsset,
    frameRange: FrameRange,
    ownerSegmentId: SegmentId | undefined,
    gainDb: number,
    fadeInUs: number,
    fadeOutUs: number,
    outputRate: number,
    maximumFadeRatio: number = 0.5
  ): AppResult<boolean> {
    const outputStart = this.mapFrame(frameRange.startFrame, asset.sampleRateHz, outputRate);
    const outputEnd = this.mapFrame(frameRange.endFrame, asset.sampleRateHz, outputRate);
    const frameCount = outputEnd - outputStart;
    if (frameCount <= 0) {
      return ResultFactory.failure(DomainErrors.create(
        'RENDER_MANIFEST_INVALID', 'RenderPlanCompiler.appendAudio',
        `Asset range ${asset.assetId} maps to no output frames.`
      ));
    }
    const fadeLimit = Math.floor(frameCount * maximumFadeRatio);
    let fadeInFrames = Math.min(this.durationUsToFrames(fadeInUs, outputRate), fadeLimit);
    let fadeOutFrames = Math.min(this.durationUsToFrames(fadeOutUs, outputRate), fadeLimit);
    if (fadeInFrames < 2) {
      fadeInFrames = 0;
    }
    if (fadeOutFrames < 2) {
      fadeOutFrames = 0;
    }
    pending.push({
      kind: 'AUDIO',
      assetId: asset.assetId,
      assetFrameRange: { startFrame: frameRange.startFrame, endFrame: frameRange.endFrame },
      ownerSegmentId: ownerSegmentId,
      outputFrameCount: frameCount,
      gainDb: gainDb,
      fadeInFrames: fadeInFrames,
      fadeOutFrames: fadeOutFrames
    });
    return ResultFactory.success(true);
  }

  private mergeSemanticallyEquivalent(
    input: Array<PendingRenderAtom>
  ): Array<PendingRenderAtom> {
    const output: Array<PendingRenderAtom> = [];
    for (let index = 0; index < input.length; index++) {
      const current = input[index];
      const previous = output.length === 0 ? undefined : output[output.length - 1];
      if (previous !== undefined && this.canMerge(previous, current)) {
        previous.outputFrameCount += current.outputFrameCount;
        if (previous.kind === 'AUDIO' && previous.assetFrameRange !== undefined &&
          current.assetFrameRange !== undefined) {
          previous.assetFrameRange.endFrame = current.assetFrameRange.endFrame;
        }
      } else {
        output.push(this.copyPending(current));
      }
    }
    return output;
  }

  private canMerge(left: PendingRenderAtom, right: PendingRenderAtom): boolean {
    if (left.kind !== right.kind || left.ownerSegmentId !== right.ownerSegmentId ||
      left.gainDb !== right.gainDb || left.fadeInFrames !== 0 || left.fadeOutFrames !== 0 ||
      right.fadeInFrames !== 0 || right.fadeOutFrames !== 0) {
      return false;
    }
    if (left.kind === 'SILENCE') {
      return true;
    }
    return left.assetId === right.assetId && left.assetFrameRange !== undefined &&
      right.assetFrameRange !== undefined &&
      left.assetFrameRange.endFrame === right.assetFrameRange.startFrame;
  }

  private copyPending(value: PendingRenderAtom): PendingRenderAtom {
    return {
      kind: value.kind,
      assetId: value.assetId,
      assetFrameRange: value.assetFrameRange === undefined ? undefined : {
        startFrame: value.assetFrameRange.startFrame,
        endFrame: value.assetFrameRange.endFrame
      },
      ownerSegmentId: value.ownerSegmentId,
      outputFrameCount: value.outputFrameCount,
      gainDb: value.gainDb,
      fadeInFrames: value.fadeInFrames,
      fadeOutFrames: value.fadeOutFrames
    };
  }

  private transitionAt(
    revision: ProjectEditRevision,
    gapIndex: number
  ): TransitionDecision | undefined {
    const left = gapIndex === 0 ? undefined : revision.segments[gapIndex - 1];
    const right = gapIndex === revision.segments.length ? undefined : revision.segments[gapIndex];
    for (let index = 0; index < revision.transitionDecisions.length; index++) {
      const transition = revision.transitionDecisions[index];
      const leftMatches = left === undefined ? transition.leftSegmentId === undefined :
        transition.leftSegmentId === left.segmentId;
      const rightMatches = right === undefined ? transition.rightSegmentId === undefined :
        transition.rightSegmentId === right.segmentId;
      if (leftMatches && rightMatches) {
        return transition;
      }
    }
    return undefined;
  }

  private decisionFor(
    revision: ProjectEditRevision,
    segmentId: string
  ): SegmentEditDecision | undefined {
    for (let index = 0; index < revision.segmentDecisions.length; index++) {
      if (revision.segmentDecisions[index].segmentId === segmentId) {
        return revision.segmentDecisions[index];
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

  private findAsset(assets: Array<AudioAsset>, assetId: string): AudioAsset | undefined {
    for (let index = 0; index < assets.length; index++) {
      if (assets[index].assetId === assetId) {
        return assets[index];
      }
    }
    return undefined;
  }

  private mapFrame(nativeFrame: number, nativeRate: number, outputRate: number): number {
    const numerator = nativeFrame * outputRate;
    if (!NumberValidation.isSafeInteger(numerator)) {
      return -1;
    }
    return Math.floor(numerator / nativeRate);
  }

  private durationUsToFrames(durationUs: number, outputRate: number): number {
    const numerator = durationUs * outputRate;
    if (!NumberValidation.isSafeInteger(numerator)) {
      return -1;
    }
    return Math.floor(numerator / 1000000);
  }

  private isOutputFormatValid(format: OutputAudioFormat): boolean {
    return NumberValidation.isSafeInteger(format.sampleRateHz) && format.sampleRateHz > 0 &&
      NumberValidation.isSafeInteger(format.channelCount) && format.channelCount > 0 &&
      format.sampleFormat.length > 0;
  }

  private canonicalManifest(
    revision: ProjectEditRevision,
    sourceContentHash: string,
    format: OutputAudioFormat,
    atoms: Array<RenderAtom>,
    totalOutputFrames: number
  ): string {
    let output = this.field(revision.projectId) + this.field(revision.revisionId) +
      this.field(sourceContentHash) + this.field(`${RenderPlanCompiler.COMPILER_VERSION}`) +
      this.field(`${revision.dspProfileVersion}`) + this.field(`${format.sampleRateHz}`) +
      this.field(`${format.channelCount}`) + this.field(format.sampleFormat) +
      this.field(`${totalOutputFrames}`);
    for (let index = 0; index < atoms.length; index++) {
      const atom = atoms[index];
      output += this.field(atom.atomId) + this.field(atom.kind) +
        this.field(atom.assetId === undefined ? '' : atom.assetId) +
        this.field(atom.ownerSegmentId === undefined ? '' : atom.ownerSegmentId) +
        this.field(atom.assetFrameRange === undefined ? '' : `${atom.assetFrameRange.startFrame}`) +
        this.field(atom.assetFrameRange === undefined ? '' : `${atom.assetFrameRange.endFrame}`) +
        this.field(`${atom.outputStartFrame}`) + this.field(`${atom.outputFrameCount}`) +
        this.field(`${atom.gainDb}`) + this.field(`${atom.fadeInFrames}`) +
        this.field(`${atom.fadeOutFrames}`);
    }
    return output;
  }

  private field(value: string): string {
    return `${value.length}:${value}`;
  }
}

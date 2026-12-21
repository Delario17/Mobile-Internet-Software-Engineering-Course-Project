import { AssetId, ProjectId, RevisionId } from './CoreTypes';

export type ProjectInputMode = 'CAPTURE' | 'IMPORT';
export type ProjectPhase = 'NEW' | 'ACQUIRING_SOURCE' | 'SOURCE_READY' |
  'RECOGNIZING' | 'EDITABLE' | 'RECOVERY_REQUIRED';
export type AudioAssetKind = 'SOURCE' | 'REPLACEMENT_RAW' | 'DERIVED_CACHE';

export interface AudioProject {
  projectId: ProjectId;
  name: string;
  inputMode: ProjectInputMode;
  outline?: string;
  glossary: Array<string>;
  phase: ProjectPhase;
  headRevisionId?: RevisionId;
  sourceAssetId?: AssetId;
  schemaVersion: number;
  createdAtMs: number;
  updatedAtMs: number;
}

export interface AudioAsset {
  assetId: AssetId;
  kind: AudioAssetKind;
  privateRelativePath: string;
  contentHash: string;
  byteLength: number;
  durationUs: number;
  nativeFrameCount: number;
  sampleRateHz: number;
  channelCount: number;
  codec: string;
  container: string;
  createdAtMs: number;
}

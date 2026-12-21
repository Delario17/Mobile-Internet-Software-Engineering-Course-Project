import { RecognitionUiPhase } from '../state/AudioPatchUiState';

@Component
export struct OperationProgressView {
  @Prop phase: RecognitionUiPhase = RecognitionUiPhase.IDLE;
  @Prop progressPercent: number = 0;

  private phaseStep(): number {
    if (this.phase === RecognitionUiPhase.READING) {
      return 1;
    }
    if (this.phase === RecognitionUiPhase.TRANSCRIBING) {
      return 2;
    }
    if (this.phase === RecognitionUiPhase.ALIGNING) {
      return 3;
    }
    if (this.phase === RecognitionUiPhase.SEGMENTING) {
      return 4;
    }
    if (this.phase === RecognitionUiPhase.SAVING) {
      return 5;
    }
    return 0;
  }

  private progressStep(): number {
    if (this.progressPercent <= 0) {
      return 0;
    }
    if (this.progressPercent < 20) {
      return 1;
    }
    if (this.progressPercent < 40) {
      return 2;
    }
    if (this.progressPercent < 60) {
      return 3;
    }
    if (this.progressPercent < 80) {
      return 4;
    }
    return 5;
  }

  private currentStep(): number {
    return Math.max(this.phaseStep(), this.progressStep());
  }

  @Builder
  StageRow(index: number, label: ResourceStr) {
    Row({ space: 12 }) {
      Text(index.toString())
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(index === this.currentStep() ? $r('app.color.white') :
          index < this.currentStep() ? $r('app.color.primary_text') : $r('app.color.text_tertiary'))
        .textAlign(TextAlign.Center)
        .width(24)
        .height(24)
        .borderRadius(12)
        .backgroundColor(index === this.currentStep() ? $r('app.color.primary') :
          index < this.currentStep() ? $r('app.color.primary_soft') : $r('app.color.surface_muted'))
      Text(label)
        .fontSize(15)
        .fontColor(index <= this.currentStep() ?
          $r('app.color.text_primary') : $r('app.color.text_secondary'))
        .fontWeight(index === this.currentStep() ? FontWeight.Medium : FontWeight.Regular)
        .layoutWeight(1)
    }
    .width('100%')
    .height(42)
  }

  build() {
    Column() {
      this.StageRow(1, $r('app.string.recognition_stage_read'))
      this.StageRow(2, $r('app.string.recognition_stage_text'))
      this.StageRow(3, $r('app.string.recognition_stage_align'))
      this.StageRow(4, $r('app.string.recognition_stage_segment'))
      this.StageRow(5, $r('app.string.recognition_stage_save'))
      if (this.phase === RecognitionUiPhase.CANCELLING) {
        Text($r('app.string.cancelling_operation'))
          .fontSize(13)
          .fontColor($r('app.color.warning'))
          .width('100%')
          .padding({ top: 8 })
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.surface'))
    .borderRadius(16)
    .border({ width: 1, color: $r('app.color.divider') })
  }
}
